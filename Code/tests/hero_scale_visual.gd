## Native desktop comparison of the official player's legacy and live rig at the same camera.
## Disposable world fixture; not a blind playthrough or device test.
extends Node
const MAIN := preload("res://scenes/main/main.tscn")
var hero: Player
var rig: Node
var world: Node
var out := ""
var baseline := false
var courtyard_only := false
var actions_only := false
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
var checks := 0
var fails := 0
var legacy_px := 0.0
var idle_min := INF
var idle_max := 0.0

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
		if arg == "--baseline": baseline = true
		if arg == "--courtyard-only": courtyard_only = true
		if arg == "--actions-only": actions_only = true
	_run.call_deferred()

func check(ok: bool, label: String) -> bool:
	checks += 1
	fails += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	return ok

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

func snap(tag: String) -> void:
	if not out.is_empty():
		get_viewport().get_texture().get_image().save_png(out.path_join(tag+".png"))

func measure(tag: String) -> Rect2i:
	var image: Image = rig.viewport.get_texture().get_image()
	var used := image.get_used_rect()
	var s: float = rig.output.scale.y
	var zoom: float = hero.get_node("Camera2D").zoom.y
	var rect := Rect2(Vector2(used.position)-rig.ANCHOR, Vector2(used.size))
	print("MEASURE %s mask=%s world_h=%.2f screen_h=%.2f relative_bottom=%.2f shadow_scale=%s" % [tag,used,used.size.y*s,used.size.y*s*zoom,rect.end.y*s,hero._shadow.shadow_scale])
	check(used.size.x > 8 and used.size.y > 8 and used.position.x >= 2 and used.position.y >= 2 and used.end.x <= 126 and used.end.y <= 126, "真实像素无裁边 "+tag)
	if not out.is_empty(): image.save_png(out.path_join(tag+"-mask.png"))
	return used

func _run() -> void:
	if DisplayServer.get_name()=="headless": get_tree().quit(2); return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.world_seed=BiomeMap.DEFAULT_SEED
	GameState.settings["live_hero_rig"]=false
	GameState.settings["screen_shake"]=false
	world=MAIN.instantiate()
	add_child(world)
	hero=world.get_node("Player")
	rig=hero.get_node("LiveHeroRig")
	await frames(4)
	if courtyard_only:
		await courtyard()
		finish();return
	var streamer := world.get_node("ChunkStreamer") as ChunkStreamer
	streamer.warmup()
	var loaded := false
	var end := Time.get_ticks_msec()+45000
	while Time.get_ticks_msec()<end:
		await frames(1)
		var vp:=get_viewport()
		var inv:=vp.canvas_transform.affine_inverse()
		var r:=vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)):
			loaded=true;break
	if not check(loaded,"正常场景镜头地形已加载"):
		finish();return
	await frames(8)
	var texture:=hero.visual.sprite_frames.get_frame_texture(hero.visual.animation,hero.visual.frame)
	var legacy:=texture.get_image().get_used_rect()
	legacy_px=legacy.size.y*hero.visual.scale.y
	print("LEGACY mask=%s scale=%s height=%.2f feet=%.2f shadow=%s zoom=%s player=%s" % [legacy,hero.visual.scale,legacy_px,hero._feet_y,hero._shadow.shadow_scale,hero.get_node("Camera2D").zoom,hero.global_position])
	var original_shadow:=hero._shadow.shadow_scale
	var origin:=hero.global_position
	var shape:Vector2=hero.get_node("CollisionShape2D").shape.get_rect().size
	snap("00-legacy")
	GameState.settings["live_hero_rig"]=true
	await frames(20)
	var ready_deadline := Time.get_ticks_msec() + 10000
	while is_instance_valid(rig) and not (rig.ready_to_render and rig.output.visible) and Time.get_ticks_msec() < ready_deadline:
		await frames(1)
	if not check(rig.ready_to_render and rig.output.visible and hero.visual.self_modulate.a==0.0,"从真实设置开启骨骼"):
		finish();return
	snap("01-live")
	measure("01-live")
	check(hero.global_position.distance_to(origin)<0.1 and hero.get_node("CollisionShape2D").shape.get_rect().size==shape,"同位置切换不改身体或碰撞")
	# Keep the same-camera opening evidence above, then move to an isolated dry
	# fixture so the real attack button cannot be intercepted by camp NPCs.
	var at := Vector2.INF
	for heading in 16:
		var p := WorldConfig.spawn_pos()+Vector2.from_angle(heading*TAU/16.0)*850.0
		var safe := true
		for x in range(-160,161,32):
			for y in range(-160,161,32):
				var q := p+Vector2(x,y)
				if ObstacleField.blocks(q,20.0) or ObstacleField.liquid_kind_at(q)!="":
					safe=false;break
			if not safe:break
		if not safe:continue
		for existing: MonsterInstance in world._sim.instances.values():
			if existing.is_alive and existing.spawn_pos.distance_to(p)<450.0:
				safe=false;break
		if safe:
			at=p;break
	if not check(at.is_finite(),"远离交互点和怪物的干地动作夹具"):
		finish();return
	hero.teleport_to(at)
	streamer.warmup()
	loaded=false
	end=Time.get_ticks_msec()+45000
	while Time.get_ticks_msec()<end:
		await frames(1)
		var vp:=get_viewport()
		var inv:=vp.canvas_transform.affine_inverse()
		var r:=vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)):
			loaded=true;break
	if not check(loaded,"动作夹具地形已加载"):
		finish();return
	for i in (0 if actions_only else 8):
		# Each action uses the real touch input; facing is set by normal short walk.
		var direction:=Vector2.from_angle(i*TAU/8.0)
		TouchInput.joystick_active=true
		TouchInput.move_vector=direction*0.22
		await frames(12)
		TouchInput.reset()
		await frames(18)
		check(hero.facing.dot(direction)>0.95,"正常输入朝向 %d"%i)
		check(absf(angle_difference(rig._previous_heading,rig._heading(direction)))<0.25,"实时骨架朝向 %d"%i)
		var r:=measure("idle-%d"%i)
		var height:float=r.size.y*rig.output.scale.y
		idle_min=minf(idle_min,height)
		idle_max=maxf(idle_max,height)
		if not baseline:
			check(height>=legacy_px*0.68 and height<=legacy_px*1.15,"休止画面体量接近旧角色 %d"%i)
		check(hero._shadow.global_position.distance_to(rig.output.global_position)<1.5,"根投影和落影同位 %d"%i)
		if not baseline:
			check(hero._shadow.shadow_scale.x < original_shadow.x*0.65,"落影不再沿用宽大旧精灵 %d"%i)
		snap("idle-%d"%i)
	if not actions_only: print("IDLE RANGE %.2f %.2f vs legacy %.2f" % [idle_min,idle_max,legacy_px])
	# Full-speed gait and normal attack/guard/dash on the same production player.
	TouchInput.joystick_active=true
	TouchInput.move_vector=Vector2.RIGHT
	await frames(22)
	measure("run")
	check(rig.solver.source_kind=="run","真实全速触控跑步")
	snap("run")
	TouchInput.reset()
	await frames(10)
	TouchInput.queue_attack()
	await frames(7)
	check(rig.last_state=="attack" and hero._attack_timer>0.0,"实际攻击计时")
	print("ATTACK age=%.3f reach=%.1f hitbox=%s" % [rig.last_source_age,Player.ATTACK_REACH,hero.attack_hitbox.position])
	measure("attack")
	snap("attack")
	await frames(6)
	check(hero._attack_elapsed>=Player.ATTACK_WINDUP and hero._attack_elapsed<Player.ATTACK_WINDOW
		and rig.last_source_age>=0.14 and rig.last_source_age<=0.28,"真实命中窗与骨骼挥击同相")
	measure("attack-impact")
	snap("attack-impact")
	await frames(32)
	TouchInput.guard_available=true
	TouchInput.begin_guard()
	await frames(12)
	check(rig.last_state=="guard","实际盾输入")
	measure("guard")
	snap("guard")
	TouchInput.release_guard()
	await frames(4)
	TouchInput.queue_dash()
	await frames(4)
	check(rig.last_state=="dash","实际冲刺计时")
	measure("dash")
	snap("dash")
	await frames(30)
	GameState.settings["live_hero_rig"]=false
	await frames(20)
	check(not rig.output.visible and hero.visual.self_modulate.a==1.0 and hero._shadow.shadow_scale==original_shadow,"关闭骨骼恢复原精灵和阴影")
	snap("99-legacy")
	finish()

func courtyard() -> void:
	GameState.settings["live_hero_rig"]=true
	var center:=ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	var door:TownDoor=world.get_node("CourtyardDoor")
	hero.teleport_to(door.global_position+Vector2(0,104))
	await frames(10)
	TouchInput.joystick_active=true
	TouchInput.move_vector=Vector2.UP
	for i in 45:
		await frames(1)
		if door.can_interact(): break
	TouchInput.reset()
	await frames(5)
	if not check(door.can_interact(),"实际入口可交互"):
		return
	TouchInput.queue_interact("npc:%d"%door.get_instance_id())
	await frames(2)
	for i in 100:
		if not world._teleporting and world._room_context==ObstacleField.COURTYARD_INDEX: break
		await frames(1)
	await frames(16)
	var ready_deadline := Time.get_ticks_msec() + 10000
	while is_instance_valid(rig) and not (rig.ready_to_render and rig.output.visible) and Time.get_ticks_msec() < ready_deadline:
		await frames(1)
	print("COURTYARD context=%d rig=%s display=%s pos=%s" % [world._room_context, rig.ready_to_render, rig.output.visible if rig.ready_to_render else false, hero.global_position-center])
	if not check(rig.ready_to_render and rig.output.visible and world._room_context==ObstacleField.COURTYARD_INDEX,"正式庭院与实时模型已装配"):
		return
	measure("bridge-south")
	snap("bridge-south")
	TouchInput.joystick_active=true
	TouchInput.move_vector=Vector2.UP
	var found_center:=false
	var crossed:=false
	for i in 100:
		await get_tree().physics_frame
		await get_tree().process_frame
		if not found_center and rig.elevation_px>=7.9:
			found_center=true
			await RenderingServer.frame_post_draw
			measure("bridge-center")
			snap("bridge-center")
			check(absf(rig.output.position.y-(hero._feet_y-rig.elevation_px))<1.1,"桥面抬升显示保持权威脚点")
			check(hero._shadow.global_position.distance_to(rig.output.global_position)<1.5,"桥面阴影跟随同一个投影高度")
		if hero.global_position.y<center.y+24:
			crossed=true;break
	TouchInput.reset()
	await frames(9)
	check(found_center and crossed and is_zero_approx(rig.elevation_px),"正常输入越桥，北岸回到底面")
	measure("bridge-north")
	snap("bridge-north")
	# stair clips use a localized fixture, not a claim of walking through walls.
	for i in RELIEF.STAIR_ORIGINS.size():
		var step:Vector2=RELIEF.STAIR_ORIGINS[i]
		hero.teleport_to(center+step+Vector2(30,7))
		await frames(10)
		check(rig.elevation_px>3.0 and hero._shadow.global_position.distance_to(rig.output.global_position)<1.5,"踏阶 %d 投影和阴影一致"%i)
		measure("stairs-%d"%i)
		snap("stairs-%d"%i)

func finish() -> void:
	if is_instance_valid(world):
		TouchInput.reset()
		world.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	print("=== HERO SCALE VISUAL %s (%d checks) ===" % ["PASS" if fails==0 else "FAIL",checks])
	get_tree().quit(int(fails!=0))
