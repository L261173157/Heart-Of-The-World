## 正式主场景：按键进院，触屏桥面走路、实体测试、存档冷读、触屏出院。
extends Node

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
	await get_tree().create_timer(0.66).timeout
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
	var entrance: TownDoor = _world.get_node("CourtyardDoor")
	var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	_check(ObstacleField.interior_index_at(center + Vector2(0, 245)) == -1, "院外没有庭院语义")
	_player.teleport_to(entrance.global_position + Vector2(0, 35))
	await _step(6)
	_check(entrance.can_interact() and not _world._teleporting, "入口可交互，站门前不自动进入")
	var hp := _player.current_hp
	var discovered := GameState.discovered_landmarks.duplicate()
	var bounty := GameState.bounty.duplicate(true)
	var fog := GameState.explored.duplicate()
	var before_fog := GameState.fog_version
	var event := InputEventAction.new()
	event.action = "interact"
	event.pressed = true
	Input.parse_input_event(event)
	await _step(3)
	event = InputEventAction.new()
	event.action = "interact"
	event.pressed = false
	Input.parse_input_event(event)
	await _fade()
	_check(_player.global_position.distance_to(center + ObstacleField.COURTYARD_ARRIVAL) < 1.0, "键盘进入并停在桥南")
	_check(is_equal_approx(_player.current_hp, hp), "传送不重置生命")
	_check(GameState.discovered_landmarks == discovered and GameState.bounty == bounty
		and GameState.explored == fog and GameState.fog_version == before_fog, "庭院不写户外探索/发现/赏金")
	await _assert_context()

	TouchInput.joystick_active = true
	TouchInput.move_vector = Vector2.UP * 0.9
	await _step(53)
	TouchInput.reset()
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
	_player.teleport_to(door.global_position + Vector2(0, -28))
	await _step(5)
	TouchInput.queue_interact()
	await _fade()
	var entrance: TownDoor = _world.get_node("CourtyardDoor")
	_check(_world._room_context == -1 and _player.global_position.distance_to(entrance.global_position + Vector2(0, 90)) < 1.0,
		"触屏返回营地入口外")

func _cleanup() -> void:
	TouchInput.reset()
	WorldSim.stop()
	_world.queue_free()
	await _step(3)
