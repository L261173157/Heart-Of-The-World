## 桌面原生渲染专测：隔离存档，正式世界、真实模拟个体与玩家伤害链。
## 定位夹具不算完整游戏开局或 iPhone 实测。
extends Node
const MAIN := preload("res://scenes/main/main.tscn")
const RIG := preload("res://scripts/main/hd2d/rig/enemy_rig.gd")
var _out := ""
var _checks := 0
var _fails := 0
var world: Node
var hero: Player
var turtle: Guardian
var actors: Array[MonsterBase] = []
var switched := 0
var gaps := 0
var peak := 0
var last: Dictionary = {}
var pressure := false
var rig: Node

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): _out = arg.trim_prefix("--out=")
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	_checks += 1
	_fails += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL",label])
	return ok

func _draw_frame() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if pressure: _monitor()

func _capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	if not _out.is_empty():
		get_viewport().get_texture().get_image().save_png(_out.path_join(tag+".png"))
	if is_instance_valid(rig) and rig._has_slot:
		var rect: Rect2i = rig.viewport.get_texture().get_image().get_used_rect()
		_check(rect.size.x >= 15 and rect.size.y >= 15 and rect.position.x >= 2 and rect.position.y >= 2 and rect.end.x <= 126 and rect.end.y <= 126, "骨骼像素非空无裁切 " + tag)

func _wait_for_pose(clip: StringName, frames: int) -> bool:
	for i in frames:
		await _draw_frame()
		if is_instance_valid(rig) and rig._displayed and rig.pose_name == clip:
			return true
	return false

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(2);return
	GameState.save_enabled = false
	GameState.reset_all()
	GameState.world_seed = BiomeMap.DEFAULT_SEED
	GameState.stats.strength = 140
	GameState.settings["live_hero_rig"] = true
	world = MAIN.instantiate()
	add_child(world)
	hero = world.get_node("Player")
	await get_tree().physics_frame
	var home := WorldConfig.spawn_pos()
	var sim: EcologySim = world._sim
	var species := sim.find_species("熔岩龟王")
	var at := Vector2.INF
	# 正式可走干地定位夹具，避开固定场景物体和已有生态个体。
	for angle in range(16):
		var dir := Vector2.from_angle(angle*TAU/16.0)
		var p := home + dir*850.0
		var good := true
		for i in range(11):
			var q := p + Vector2(-170.0+34.0*i,0.0)
			if ObstacleField.blocks(q, 48.0) or ObstacleField.liquid_kind_at(q)!="":
				good = false;break
		if not good:continue
		for existing: MonsterInstance in sim.instances.values():
			if existing.is_alive and existing.spawn_pos.distance_to(p)<350.0:
				good = false;break
		if good and sim.region_of_point(p)!=null:
			at=p;break
	if not _check(at.is_finite() and species!=null,"找到正式区域内的空旷干地夹具"):
		_finish();return
	hero.teleport_to(at + Vector2(-88,0))
	var streamer := world.get_node("ChunkStreamer") as ChunkStreamer
	streamer.warmup()
	var loaded := false
	var until := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < until:
		await _draw_frame()
		var vp := get_viewport()
		var inv := vp.canvas_transform.affine_inverse()
		var r := vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv * r.position, (inv * r.end) - (inv * r.position))):
			loaded = true
			break
	if not _check(loaded,"先等待真实镜头地形全部装载再开战"):
		_finish();return
	WorldSim.set_process(false) # Isolate combat from habitat-driven migration/age ticks; authority intact.
	var region := sim.region_of_point(at)
	hero.teleport_to(at)
	hero._protect_timer = 1000.0
	# Actual world fixture: idle actors are positioned outside detection distance;
	# only position is controlled; no fake telegraph state or hit is injected.
	var qsp := sim.find_species("青甲龟")
	var wsp := sim.find_species("山猪")
	var gsp := sim.find_species("山羊")
	for off in [Vector2(-290,0),Vector2(-260,-95)]:
		var b := _spawn(sim,qsp,region.id,at+off) as Boar
		actors.append(b)
	var wild:=_spawn(sim,wsp,region.id,at+Vector2(260,95)) as Goblin
	actors.append(wild)
	var goat:=_spawn(sim,gsp,region.id,at+Vector2(290,0)) as Goblin
	actors.append(goat)
	for i in 90: await _draw_frame()
	_check(wild.get_node("WildBoarRig")._displayed and goat.get_node("MountainGoatRig")._displayed,"山猪、山羊与青甲共享同一预算，实际同屏")
	var corpse := actors[0]
	var cr := corpse.get_node("QingjiaRig")
	_check(RIG.active_count==4 and cr._displayed,"四个实际个体先占据敌方槽")
	corpse.take_damage(corpse.current_hp+10000,hero.global_position,true,1.0,false,hero)
	for i in 120: await _draw_frame()
	_check(corpse.state==MonsterBase.S_CORPSE and cr.pose_fraction>=0.99 and cr._has_slot and cr.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"既有尸体终姿冻结且初始仍占槽")
	pressure=true
	var incoming := _spawn(sim,qsp,region.id,at+Vector2(155,0)) as Boar
	actors.append(incoming)
	var extra := _spawn(sim,qsp,region.id,at+Vector2(-300,100)) as Boar
	actors.append(extra)
	var additional:=_spawn(sim,wsp,region.id,at+Vector2(260,-90)) as Goblin
	actors.append(additional)
	var ir := incoming.get_node("QingjiaRig")
	var got_tell:=false
	for i in 180:
		await _draw_frame()
		if incoming.state==Boar.S_TELL and ir._displayed:
			got_tell=true
			break
	_check(got_tell and not cr._has_slot,"实际青甲龟前摇抢占终姿尸体的槽")
	_check(ir.pose_name==&"windup" and incoming._guard_hint.visible,"警告仍由原状态机驱动")
	turtle = _spawn(sim,species,region.id,at+Vector2(0,-120)) as Guardian
	actors.append(turtle)
	rig=turtle.get_node("LavaKingRig")
	for i in 140:
		await _draw_frame()
		if rig._displayed and turtle.state==Guardian.S_WINDUP: break
	_check(rig._displayed and RIG.active_count==4,"Boss 入场抢占低优先级槽，总敌方四槽")
	_check(peak<=5 and gaps==0 and RIG.active_count<=4,"总实时上限5且每个活体只显示一种表现")
	await _capture("mixed-fight")
	# Disable / re-enable while the real actors remain in the world.
	GameState.settings["live_hero_rig"]=false
	for i in 40: await _draw_frame()
	_check(RIG.active_count==0,"关闭设置释放所有敌方槽")
	await _capture("mixed-fallback")
	GameState.settings["live_hero_rig"]=true
	for i in 45: await _draw_frame()
	_check(RIG.active_count<=4 and rig._displayed,"重开恢复混合战斗中的Boss")
	# Rebuild the authority corpse's presentation node (same sim ID).
	var dead_id:=corpse.inst.id
	var dead_inst:=corpse.inst
	actors.erase(corpse)
	world._nodes.erase(dead_id)
	corpse.queue_free()
	await _draw_frame()
	world._spawn_monster_node(dead_inst)
	var rebuilt:=world._nodes.get(dead_id) as MonsterBase
	actors.append(rebuilt)
	rebuilt.position=at+Vector2(-290,0)
	for i in 30: await _draw_frame()
	var rr:=rebuilt.get_node("QingjiaRig")
	_check(rebuilt.inst==dead_inst and rebuilt.state==MonsterBase.S_CORPSE and rr.pose_fraction>=0.99,"权威尸体重建直接取死亡终姿")
	# All actors go well outside the camera but stay within world stream radius.
	for actor in actors: actor.position += Vector2(0,1200)
	for i in 45: await _draw_frame()
	_check(RIG.active_count==0,"屏外全部释放")
	print("MIXED peak=",peak," gaps=",gaps," switches=",switched)
	_finish()


func _spawn(sim: EcologySim, sp: SpeciesData, region_id: String, p: Vector2) -> MonsterBase:
	var inst:=sim.spawn_instance(sp,region_id,sp.maturity_age,0,sp.boss_size_scale if sp.is_boss else 1.0,false,p)
	world._spawn_monster_node(inst)
	var actor:=world._nodes.get(inst.id) as MonsterBase
	actor.position=p
	return actor


func _monitor() -> void:
	var active:=0
	var hr:=hero.get_node("LiveHeroRig")
	if hr.ready_to_render and hr.viewport.render_target_update_mode!=SubViewport.UPDATE_DISABLED: active+=1
	for a in actors:
		if not is_instance_valid(a): continue
		var r:=a.get_node_or_null("LavaKingRig" if a is Guardian else (("MountainGoatRig" if a.inst.species.species_name=="山羊" else "WildBoarRig") if a is Goblin else "QingjiaRig"))
		if not is_instance_valid(r): continue
		var render: bool = r._displayed and is_instance_valid(r.output) and r.output.visible
		var old:=a.visual.self_modulate.a>0.0
		if render==old:gaps+=1
		if r._has_slot and r.viewport.render_target_update_mode!=SubViewport.UPDATE_DISABLED:active+=1
		if last.has(a.get_instance_id()) and last[a.get_instance_id()]!=render:switched+=1
		last[a.get_instance_id()]=render
	peak=maxi(active,peak)

func _finish() -> void:
	print("=== MIXED ENEMY RIG VISUAL %s (%d checks) ===" % ["PASS" if _fails==0 else "FAIL",_checks])
	get_tree().quit(int(_fails!=0))
