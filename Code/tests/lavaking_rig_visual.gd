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
	var inst := sim.spawn_instance(species,region.id,200,0,species.boss_size_scale,false,at)
	world._spawn_monster_node(inst)
	turtle=world._nodes.get(inst.id) as Guardian
	if not _check(is_instance_valid(turtle) and turtle.inst == inst,"真实模拟实例经过正式流式装配"):
		_finish();return
	# 测试定位而非替代战斗：从此以后由真实状态机推进冲锋，玩家不移动。
	turtle.position=at
	rig=turtle.get_node_or_null("LavaKingRig")
	if not _check(is_instance_valid(rig),"熔岩龟王实例自动装配表现适配"):
		_finish();return
	var old_shadow := turtle._shadow.position
	var collider: Vector2 = (turtle.get_node("CollisionShape2D") as CollisionShape2D).shape.get_rect().size
	hero._protect_timer=0.0
	hero._hurt_iframes=0.0
	var names: Array[StringName] = [&"stomp",&"sweep",&"eruption"]
	for move in [0,1,2]:
		if move==2:
			turtle.take_damage(turtle.inst.max_hp() * 0.6 / (1.0 - turtle.inst.species.defense_reduction),hero.global_position,false)
			_check(turtle._boss_phase==2 and turtle.inst.guardian_phase==2,"权威半血阶段记录")
			_check(await _wait_for_pose(&"phase_change",120),"第二阶段动作可见")
			await _capture("05-phase")
		hero.teleport_to(turtle.global_position+Vector2(-88,0))
		var got := false
		for i in 1000:
			await _draw_frame()
			if not is_instance_valid(turtle) or hero._is_dead: break
			if rig._displayed and turtle.state==Guardian.S_WINDUP and turtle._current_move==move:
				got=true
				break
		if not _check(got,"真实AI发起招式 %d"%move):
			_finish();return
		var hp:=hero.current_hp
		var origin:=turtle._ring.global_position
		var dir:=turtle._move_direction
		_check(rig.pose_name==StringName(str(names[move])+"_windup") and rig.heading.dot(dir)>0.99,"对应锁向前摇 %d"%move)
		_check(turtle._ring.visible and turtle._ring.shape==move and not turtle._ring.impact,"预警几何未改变")
		for i in 16: await _draw_frame()
		_check(turtle.state==Guardian.S_WINDUP and hero.current_hp>=hp and turtle._ring.global_position.is_equal_approx(origin),"前摇没有提前命中")
		await _capture("move%d-windup"%move)
		hero._protect_timer=0.0
		hero._hurt_iframes=0.0
		for i in 170:
			await _draw_frame()
			if turtle.state==Guardian.S_RECOVER: break
		_check(turtle.state==Guardian.S_RECOVER and rig.pose_name==names[move] and rig.pose_fraction<0.10 and turtle._ring.impact,"伤害边界对应打击首帧")
		_check(hero.current_hp<hp,"玩家在原范围内实际受伤")
		await _capture("move%d-impact"%move)
		_check(turtle._shadow.global_position.distance_to(rig.output.global_position)<1.5,"脚点落影贴合")
		for i in 150:
			await _draw_frame()
			if turtle.state!=Guardian.S_RECOVER:break
	_check(turtle.get_node("CollisionShape2D").shape.get_rect().size == collider,"碰撞尺寸不变")
	# Actual death through the original damage entry point.
	turtle.take_damage(turtle.current_hp+100000,hero.global_position,true,1.0,false,hero)
	for i in 150:
		await _draw_frame()
		if rig._settle_frames>=2 and rig.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED:break
	_check(not inst.is_alive and turtle.state==MonsterBase.S_CORPSE and rig.pose_name==&"die" and rig.pose_fraction>=0.99,"真实死亡及终姿")
	_check(rig.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"终姿不再重复渲染")
	await _capture("corpse")
	GameState.settings["live_hero_rig"]=false
	for i in 90:
		await _draw_frame()
		if not rig._has_slot: break
	_check(not rig._has_slot and turtle.visual.self_modulate.a==1.0 and turtle._shadow.position==old_shadow,"回退恢复原精灵/影锚")
	GameState.settings["live_hero_rig"]=true
	_check(await _wait_for_pose(&"die",150) and rig.pose_fraction>=0.99,"重开保留死亡终姿")
	await _capture("corpse-restored")
	_finish()

func _finish() -> void:
	print("=== LAVA KING RIG VISUAL %s (%d checks) ===" % ["PASS" if _fails==0 else "FAIL",_checks])
	get_tree().quit(int(_fails!=0))
