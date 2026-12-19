extends Node

const MAIN := preload("res://scenes/main/main.tscn")
var failed := 0
var checks := 0
var world: Node2D
var hero: Player
var rig: Node

func _ready() -> void:
	_run.call_deferred()

func check(condition: bool, detail: String) -> void:
	checks += 1
	failed += int(not condition)
	print("%s %s" % ["PASS" if condition else "FAIL", detail])

func frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
		await get_tree().process_frame

func _run() -> void:
	GameState.save_enabled = false
	GameState.reset_all()
	world = MAIN.instantiate()
	add_child(world)
	hero = world.get_node("Player")
	rig = hero.get_node_or_null("LiveHeroRig")
	await frames(2)
	check(rig != null and rig.ensure_rig(), "正式主场景加载绑定原模型和正手剑")
	if failed > 0:
		get_tree().quit(1)
		return
	check(rig.skeleton.get_bone_count() == 65 and rig.last_pose.size() == 65, "原始 65 骨与姿态全部匹配")
	check(rig.forehand.remount_report.get("pass", false), "旧样板剑的真实网格被正手重挂")
	check(rig.viewport.size == Vector2i(128,128) and rig.viewport.own_world_3d
		and rig.viewport.transparent_bg, "单角色透明低分辨率 3D 视口")
	check(hero.visual.self_modulate.a == 1.0 and not rig.output.visible, "未启用时现有角色不受影响")
	rig._set_display(true)
	check(rig.output.visible and hero.visual.self_modulate.a == 0.0 and not hero._weapon_visual.render_blade,
		"切换骨骼仅替换身体和重复剑刃，保留权威刀光")
	rig._set_display(false)
	check(not rig.output.visible and hero.visual.self_modulate.a == 1.0
		and hero._weapon_visual.render_blade and rig.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
		"回退保留像素角色并关闭 GPU 更新")
	var before: Transform3D = rig.skeleton.get_bone_pose(rig.skeleton.find_bone("foot_l"))
	var origin := hero.global_position
	TouchInput.joystick_active = true
	TouchInput.move_vector = Vector2.RIGHT * 0.22
	for i: int in 22:
		await frames(1)
		rig.tick_pose(1.0 / 60.0)
	check(hero.global_position.x > origin.x + 1.0 and rig.last_displacement.length() > 0.0,
		"走路由正式触屏和真实位移驱动")
	check(not rig.skeleton.get_bone_pose(rig.skeleton.find_bone("foot_l")).is_equal_approx(before),
		"脚部真实骨节点随慢步变化")
	TouchInput.move_vector = Vector2.DOWN
	for i: int in 28:
		await frames(1)
		rig.tick_pose(1.0 / 60.0)
	check(rig.solver.source_kind == "run" and rig.applied_poses >= 50, "持续全速输入实际切换到跑步")
	TouchInput.reset()
	await frames(6)
	TouchInput.queue_attack()
	await frames(1)
	rig.tick_pose(1.0 / 60.0)
	check(rig.last_state == "attack" and hero._attack_timer > 0.0, "骨骼使用正常攻击入口与时钟")
	check(is_equal_approx(rig.source_attack_age(Player.ATTACK_WINDUP, 0.16, 0.26, 0.32), 0.14)
		and is_equal_approx(rig.source_attack_age(Player.ATTACK_WINDOW, 0.16, 0.26, 0.32), 0.28),
		"正式命中窗口两端保留，仅重映射显示动作")
	hero.teleport_to(WorldConfig.spawn_pos() + Vector2(0, 200))
	rig.tick_pose(1.0 / 60.0)
	check(rig.last_displacement == Vector2.ZERO and rig.last_state == "idle", "真实传送重置姿态，拒绝跨图跨步")
	check(rig.output.global_position.distance_to((hero.global_position + Vector2(0, hero._feet_y)).round()) < 0.2,
		"骨骼输出锚在正式脚点")
	TouchInput.guard_available = true
	await frames(3) # teleport forces a fresh release before a new guard
	TouchInput.begin_guard()
	for i: int in 10:
		await frames(1)
		rig.tick_pose(1.0 / 60.0)
	check(rig.last_state == "guard" and rig.solver.guard_progress > 0.0, "正式举盾触控驱动原始盾姿")
	TouchInput.release_guard()
	await frames(1)
	rig.tick_pose(1.0 / 60.0)
	check(rig.last_state != "guard", "松手离开举盾状态")
	TouchInput.reset()
	world.queue_free()
	await frames(2)
	print("=== HD2D LIVE RIG %s (%d checks) ===" % ["PASS" if failed == 0 else "FAIL", checks])
	get_tree().quit(0 if failed == 0 else 1)
