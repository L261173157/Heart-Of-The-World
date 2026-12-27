## Actual Player touch channel with immutable baked afterimages. Native graphics
## are mandatory. --world uses formal game terrain and UI in a dry fixture.
extends Node2D

const PLAYER := preload("res://scenes/player/player.tscn")
const MAIN := preload("res://scenes/main/main.tscn")
const GHOSTS := preload("res://scripts/main/hd2d/rig/hero_dash_ghosts.gd")
var hero: Player
var rig: Node
var world: Node
var start := Vector2.ZERO
var checks := 0
var fails := 0
var out := ""
var real_world := false
var switch_only := false

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out=arg.trim_prefix("--out=")
		if arg=="--world": real_world=true
		if arg=="--switch-only": switch_only=true
	_run.call_deferred()

func check(ok: bool, label: String) -> bool:
	checks+=1
	fails+=int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL",label])
	return ok

func step(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

func snap(label: String) -> void:
	if not out.is_empty():
		get_viewport().get_texture().get_image().save_png(out.path_join(label+".png"))

func active_ghosts() -> Array[Sprite2D]:
	var result: Array[Sprite2D]=[]
	for node in get_tree().get_nodes_in_group("player_afterimages"):
		if node is Sprite2D and node.is_visible_in_tree(): result.append(node)
	return result

func _run() -> void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2);return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=true
	GameState.settings["auto_aim"]=false
	GameState.settings["screen_shake"]=false
	GameState.world_seed=BiomeMap.DEFAULT_SEED
	BiomeMap.configure(GameState.world_seed)
	if real_world:
		world=MAIN.instantiate()
		add_child(world)
		hero=world.get_node("Player")
		await step(4)
		var at:=Vector2.INF
		for heading in 16:
			var p:=WorldConfig.spawn_pos()+Vector2.from_angle(heading*TAU/16.0)*850.0
			var safe:=true
			for x in range(-180,181,30):
				for y in range(-180,181,30):
					var q:=p+Vector2(x,y)
					if ObstacleField.blocks(q,22.0) or ObstacleField.liquid_kind_at(q)!="":
						safe=false;break
				if not safe:break
			if not safe:continue
			for inst:MonsterInstance in world._sim.instances.values():
				if inst.is_alive and inst.spawn_pos.distance_to(p)<450.0:
					safe=false;break
			if safe:
				at=p;break
		if not check(at.is_finite(),"实际世界动作夹具可走且净空"):
			finish();return
		start=at
		hero.teleport_to(start)
		var streamer:=world.get_node("ChunkStreamer") as ChunkStreamer
		streamer.warmup()
		var loaded:=false
		var end:=Time.get_ticks_msec()+45000
		while Time.get_ticks_msec()<end:
			await step(1)
			var vp:=get_viewport()
			var inv:=vp.canvas_transform.affine_inverse()
			var r:=vp.get_visible_rect()
			if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)):
				loaded=true;break
		if not check(loaded,"地块已实际加载"):
			finish();return
	else:
		WorldSim.stop()
		hero=PLAYER.instantiate()
		add_child(hero)
		start=WorldConfig.spawn_pos()
	rig=hero.get_node("LiveHeroRig")
	await step(20)
	var ready_deadline := Time.get_ticks_msec() + 10000
	while is_instance_valid(rig) and not (rig.ready_to_render and rig.output.visible) and Time.get_ticks_msec() < ready_deadline:
		await step(1)
	if not check(rig.ready_to_render and rig.output.visible and GHOSTS.warm(),"真实实时角色与48个静态残影格"):
		finish();return
	var atlas:Texture2D=GHOSTS._cells[0].atlas
	var source_img:=atlas.get_image()
	var valid:=atlas.get_size()==Vector2(1024,768)
	var hashes:Dictionary={}
	for row in 6:
		for col in 8:
			var rect:=Rect2i(col*128,row*128,128,128)
			var part:=source_img.get_region(rect)
			var used:=part.get_used_rect()
			valid=valid and used.size.x>12 and used.size.y>25 and used.position.x>=2 and used.position.y>=2 and used.end.x<=126 and used.end.y<=126
			hashes[hash(part.get_data())]=true
	check(valid and hashes.size()==48,"48原生渲染格独立、非空、无裁边")
	var initial_viewports:=rig.find_children("*","SubViewport",true,false).size()
	check(initial_viewports==1,"单角色仍仅一个实时视口")
	var dirs:=[] if switch_only else ([0,4] if real_world else [0,1,2,3,4,5,6,7])
	for kind in 2:
		for heading:int in dirs:
			await exercise(heading,kind==1,true)
	# Existing setting and same VfxPool objects must return to legacy textures.
	GameState.settings["live_hero_rig"]=false
	await step(18)
	check(not rig.output.visible,"真实设置关闭实时模型")
	await exercise(4,false,false)
	GameState.settings["live_hero_rig"]=true
	await step(18)
	check(rig.output.visible,"重新启用同一实时模型")
	await exercise(0,false,true)
	check(rig.find_children("*","SubViewport",true,false).size()==initial_viewports,"重复冲刺没有增加实时视口")
	finish()

func exercise(heading:int, strike:bool, live:bool) -> void:
	var label:="%s-%s-%d" % ["live" if live else "legacy","strike" if strike else "dash",heading]
	hero.teleport_to(start)
	# Between independent cases only; do not bypass time/collision during a dash.
	hero._dash_cd=0.0
	hero._attack_cooldown=0.0
	hero.current_mp=hero.stats.max_mp()
	var dir:=Vector2.from_angle(heading*TAU/8.0)
	TouchInput.joystick_active=true
	TouchInput.move_vector=dir
	await step(14)
	TouchInput.reset()
	await step(4)
	if strike:
		TouchInput.queue_attack()
		await step(3)
	var origin:=hero.global_position
	var active_before:=active_ghosts()
	if not check(active_before.is_empty(),label+" 开始前残影池已归还"):
		return
	TouchInput.queue_dash()
	var seen:Dictionary={}
	var fixed:=true
	var match_pose:=true
	var anchoring:=true
	var state_ok:=true
	var max_visible:=0
	for frame in 15:
		var before_pos:Vector2=rig.output.global_position if live else hero.visual.global_position
		var before_scale:Vector2=hero.visual.scale
		await step(1)
		var ghosts:=active_ghosts()
		max_visible=maxi(max_visible,ghosts.size())
		for ghost in ghosts:
			var id:=ghost.get_instance_id()
			if not seen.has(id):
				var phase:=seen.size()
				seen[id]={"texture":ghost.texture,"position":ghost.global_position,"alpha":ghost.modulate.a}
				anchoring=anchoring and ghost.global_position.distance_to(before_pos)<1.0
				if live:
					var expected:=Rect2(heading*128,(phase+3*int(strike))*128,128,128)
					var tex:=ghost.texture as AtlasTexture
					match_pose=match_pose and tex!=null and tex.atlas==GHOSTS._cells[0].atlas and tex.region==expected and not ghost.flip_h and not ghost.flip_v and ghost.offset==rig.output.offset and ghost.scale.is_equal_approx(rig.output.scale) and ghost.texture_filter==CanvasItem.TEXTURE_FILTER_NEAREST
				else:
					var legacy:=false
					for anim in hero.visual.sprite_frames.get_animation_names():
						for i in hero.visual.sprite_frames.get_frame_count(anim):
							if ghost.texture==hero.visual.sprite_frames.get_frame_texture(anim,i):
								legacy=true;break
						if legacy:break
					# Legacy squash tween advances in process after the old physics
					# spawn. Compare against pre-step scale, not its later live value.
					var legacy_ok:=legacy and ghost.scale.is_equal_approx(before_scale) and ghost.offset==hero.visual.offset and ghost.texture_filter==hero.visual.texture_filter and ghost.flip_h==hero.visual.flip_h and ghost.flip_v==hero.visual.flip_v
					if not legacy_ok:
						print("LEGACY CHECK frame=%d old=%s scale=%s pre=%s now=%s offset=%s now_offset=%s filter=%s now_filter=%s" % [frame,legacy,ghost.scale,before_scale,hero.visual.scale,ghost.offset,hero.visual.offset,ghost.texture_filter,hero.visual.texture_filter])
					match_pose=match_pose and legacy_ok
				match_pose=match_pose and ghost.material==null and ghost.centered and not ghost.region_enabled
			else:
				fixed=fixed and ghost.texture==seen[id].texture and ghost.global_position.is_equal_approx(seen[id].position) and ghost.modulate.a<=float(seen[id].alpha)+0.0001
		if hero._dash_timer>0.0:
			state_ok=state_ok and hero.collision_mask==Player.MASK_DASH
		if frame==8:
			snap(label)
	check(seen.size()==3 and max_visible==3,label+" 真实三次残影，最多三张")
	check(match_pose,label+" 正确朝向、阶段、模式、比例与材质")
	check(anchoring and fixed,label+" 出生位置快照固定、贴脚锚点且纹理不随角色变化")
	check(state_ok and hero.collision_mask==Player.MASK_NORMAL and (hero.global_position-origin).dot(dir)>70.0,label+" 正式冲刺距离及碰撞掩码恢复")
	await step(22)
	check(active_ghosts().is_empty() and get_tree().get_nodes_in_group("player_afterimages").size()<=3,label+" 淡出后归池，不累加节点")

func finish() -> void:
	TouchInput.reset()
	if is_instance_valid(world): world.queue_free()
	elif is_instance_valid(hero): hero.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("=== HERO DASH GHOST VISUAL %s (%d checks) ===" % ["PASS" if fails==0 else "FAIL",checks])
	get_tree().quit(int(fails!=0))
