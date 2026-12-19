## 正式主场景：摇杆靠近、HUD 触屏进出、过桥、实体碰撞及冷读档。
extends Node

const STICK_AT := Vector2(160, 560)

const MAIN := preload("res://scenes/main/main.tscn")
var _world: Node2D
var _player: Player
var _failed := 0

func _ready() -> void:
	GameState.save_enabled = false
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	_failed += 0 if ok else 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])

func _step(frames: int) -> void:
	for i: int in frames:
		await get_tree().physics_frame
		await get_tree().process_frame

func _fade() -> void:
	# 等正式过渡完成，避免重载分块时硬编码的等待时间小于实际过渡。
	for i: int in 180:
		if not _world._teleporting:
			break
		await _step(1)
	_check(not _world._teleporting, "门的淡入淡出结束")
	await _step(3)

func _mount() -> void:
	_world = MAIN.instantiate()
	add_child(_world)
	_player = _world.get_node("Player")
	WorldSim.set_process(false)
	await _step(10)

func _run() -> void:
	if "--courtyard-reader" in OS.get_cmdline_user_args():
		await _mount()
		await _assert_context()
		var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
		_check(_player.global_position.distance_to(center + Vector2(-24, 10)) < 1.0, "冷读保存位置在庭院")
		await _leave_using_touch()
		await _cleanup()
		if _failed == 0: print("=== CAMP COURTYARD COLD READER PASS ===")
		get_tree().quit(_failed)
		return
	GameState.reset_all()
	GameState.world_seed = BiomeMap.DEFAULT_SEED
	GameState.SAVE_PATH = "user://camp_courtyard_%d.json" % OS.get_process_id()
	await _mount()
	# 不让院外的正常 1 秒自动发单与进门动画争抢，隔离庭院的赏金断言。
	for child in _world.get_children():
		if child is BountyManager:
			child._roll_delay = 60.0
	var entrance: TownDoor = _world.get_node("CourtyardDoor")
	var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	_check(ObstacleField.interior_index_at(center + Vector2(0, 245)) == -1, "院外没有庭院语义")
	await _approach(entrance, Vector2(0, 104), Vector2.UP)
	_assert_button(entrance, "进入庭院", "庭院")
	_check(entrance._prompt_copy(true, true) == "轻点「进入庭院」" and
		entrance._prompt_copy(true, false).ends_with("交互 E"), "触屏提示不用键盘键位")
	await _tap_door(entrance, true)
	_check(entrance.can_interact() and not _world._teleporting, "取消触摸不会进门")
	# 院外步行允许正常探索；先结算门前脚下的迷雾，再检查进院不改户外状态。
	_world._reveal_fog()
	var hp := _player.current_hp
	var discovered := GameState.discovered_landmarks.duplicate()
	var bounty := GameState.bounty.duplicate(true)
	var fog := GameState.explored.duplicate()
	var before_fog := GameState.fog_version
	_touch(0, STICK_AT, true) # 左拇指仍压着摇杆，右手开门。
	await _step(1)
	var stick: Control = _world.get_node("HUD/Root/Joystick")
	_check(stick.get("_touch_index") == 0, "开门前左手仍持有摇杆触点")
	await _tap_door(entrance)
	_check(_world._teleporting and not _context_button().is_visible_in_tree()
		and stick.get("_touch_index") == -1, "淡入时隐藏旧按钮并释放左手触点")
	_touch(0, STICK_AT, false)
	await _fade()
	_check(_player.global_position.distance_to(center + ObstacleField.COURTYARD_ARRIVAL) < 1.0, "点击 HUD 进入并停在桥南")
	_check(str(_world.get_node("HUD").get("_context_payload").get("target_id", "")) != "npc:%d" % entrance.get_instance_id()
		and not TouchInput.joystick_active, "到达后不保留入口按钮或旧摇杆")
	_check(is_equal_approx(_player.current_hp, hp), "传送不重置生命")
	_check(GameState.discovered_landmarks == discovered, "庭院不写户外地标")
	_check(GameState.bounty == bounty, "庭院不改赏金")
	_check(GameState.explored == fog and GameState.fog_version == before_fog, "庭院不揭露户外迷雾 (当前 %d，原 %d)" % [GameState.fog_version, before_fog])
	await _assert_context()
	var visual_root := _world.get_node("CampCourtyard")
	var lamp: Sprite2D = visual_root.get_node_or_null("HD2DStoneLantern")
	_check(lamp != null and lamp.texture.get_size() == Vector2(80, 80)
		and lamp.get_child(0).z_index == -1, "烘焙灯体与独立地影已进入正式场景")
	_check(visual_root.get_node("GroundArt").material is ShaderMaterial
		and _player.material is ShaderMaterial and _player.visual.use_parent_material
		and _player.visual.material == null, "地表和角色各用自己的光材质")
	_check(_world.get_node("HUD").get_node("Root").material == null, "不对战斗 HUD 套地表材质")
	_check(visual_root.get_node("CourtyardSolids").get_child_count() == 9, "视觉高度不创建额外碰撞体")

	_start_stick(Vector2.UP)
	await _step(53)
	_touch(0, STICK_AT + Vector2.UP * 50.0, false)
	await _step(8)
	_check(_player.global_position.y < center.y + 25, "真实玩家通过桥到北岸")
	await _assert_obstacle(center + Vector2(-125, 146), Vector2.UP, 110.0, "水面挡玩家")
	await _assert_obstacle(center + Vector2(190, 164), Vector2.DOWN, 212.0, "南围墙挡玩家")
	await _assert_obstacle(center + Vector2(260, 69), Vector2.UP, 30.0, "花坛挡玩家")
	await _leave_using_touch()
	_player.teleport_to(center + Vector2(-24, 10))
	await _step(4)
	GameState.player_snapshot = _player.save_snapshot()
	GameState.save_enabled = true
	_check(GameState.save_now(), "真实庭院坐标可保存")
	GameState.save_enabled = false
	await _cleanup()
	var output: Array = []
	var old := OS.get_environment("HOTW_TEST_SAVE")
	OS.set_environment("HOTW_TEST_SAVE", ProjectSettings.globalize_path(GameState.SAVE_PATH))
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/camp_courtyard_test.tscn",
		"--quit-after", "15000", "--", "--courtyard-reader"
	]), output, true)
	OS.set_environment("HOTW_TEST_SAVE", old)
	for line: String in output: print(line)
	_check(code == 0 and "=== CAMP COURTYARD COLD READER PASS ===" in "\n".join(output), "庭院保存独立进程往返")
	if _failed == 0: print("=== CAMP COURTYARD PASS ===")
	get_tree().quit(_failed)

func _assert_obstacle(start: Vector2, direction: Vector2, edge: float, label: String) -> void:
	_player.teleport_to(start)
	await _step(4)
	TouchInput.joystick_active = true
	TouchInput.move_vector = direction
	await _step(37)
	TouchInput.reset()
	await _step(6)
	var dy := _player.global_position.y - ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX).y
	var gap := (edge - dy) * direction.y
	_check(gap >= 8.5 and gap <= 12.5, "%s（停在边缘外 %.1fpx）" % [label, gap])

func _assert_context() -> void:
	var hud := _world.get_node("HUD")
	var radar: Minimap = hud.get_node("%Minimap")
	radar.show()
	radar._refresh_navigation()
	var exit_pos := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX) + ObstacleField.COURTYARD_EXIT
	_check(_world._room_context == ObstacleField.COURTYARD_INDEX
		and hud._region_name == "庭院", "显示庭院，保留营地区域语义")
	_check(radar._target.get("pos", Vector2.ZERO) == exit_pos and radar._markers.is_empty(), "雷达指向真实出口")
	await _step(1)

func _leave_using_touch() -> void:
	var door: TownDoor = _world.get_node("CampCourtyard/ExitDoor")
	await _approach(door, Vector2(0, -75), Vector2.DOWN)
	_assert_button(door, "返回营地", "营地")
	await _tap_door(door)
	await _fade()
	var entrance: TownDoor = _world.get_node("CourtyardDoor")
	_check(_world._room_context == -1 and _player.global_position.distance_to(entrance.global_position + Vector2(0, 90)) < 1.0,
		"触屏返回营地入口外")

func _context_button() -> Button:
	return _world.get_node("HUD/Root/ContextBtn")

func _touch(index: int, point: Vector2, down: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = get_viewport().get_screen_transform() * point
	event.pressed = down
	event.canceled = canceled
	Input.parse_input_event(event)

func _start_stick(direction: Vector2) -> void:
	_touch(0, STICK_AT, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = get_viewport().get_screen_transform() * (STICK_AT + direction * 50.0)
	Input.parse_input_event(drag)

func _approach(door: TownDoor, start_offset: Vector2, direction: Vector2) -> void:
	_player.teleport_to(door.global_position + start_offset)
	await _step(6)
	_check(not door.can_interact() and not _context_button().is_visible_in_tree(), "远离%s不显示交互按钮" % door.interaction_title())
	_start_stick(direction)
	for i: int in 45:
		await _step(1)
		if door.can_interact():
			break
	_touch(0, STICK_AT + direction * 50.0, false)
	await _step(5)
	_check(door.can_interact() and not _world._teleporting, "摇杆靠近%s只显示提示，不会自动传送" % door.interaction_title())

func _assert_button(door: TownDoor, action: String, target: String) -> void:
	var button := _context_button()
	var caption: Label = button.get_node("Caption")
	var title: Label = button.get_node("ContextTarget")
	var hud := _world.get_node("HUD")
	var payload: Dictionary = hud.get("_context_payload")
	_check(button.is_visible_in_tree() and get_viewport().get_visible_rect().encloses(button.get_global_rect())
		and caption.text == action and title.text == target
		and payload.get("target_id") == "npc:%d" % door.get_instance_id(), "可见触屏动作与门的目的地一致：" + action)
	var attack: Control = hud.get_node("%AttackBtn")
	var dash: Control = hud.get_node("%DashBtn")
	_check(not button.get_global_rect().intersects(attack.get_global_rect())
		and not button.get_global_rect().intersects(dash.get_global_rect()), "门按钮不占用攻击或冲刺触区")

func _tap_door(door: TownDoor, canceled := false) -> void:
	var button := _context_button()
	var point := button.get_global_rect().get_center()
	_touch(1, point, true)
	await _step(2)
	_check(button.get("_touch_index") == 1 and door.can_interact() and not _world._teleporting,
		"按下门按钮锁定对象，松手才执行")
	_touch(1, point, false, canceled)
	await _step(3)

func _cleanup() -> void:
	TouchInput.reset()
	WorldSim.stop()
	_world.queue_free()
	await _step(3)
