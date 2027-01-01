## 开始菜单 -> 自然出生 -> 营地路石 -> 观察真巢 -> 原地步行回营。
## 预算路线，仅证明通路和桌面视野；不代替陌生玩家盲测。
extends Node

const MENU := preload("res://scenes/ui/main_menu.tscn")
const ACTIONS := [&"move_left", &"move_right", &"move_up", &"move_down"]
const STEP := 32.0
var _seed := BiomeMap.DEFAULT_SEED
var _out := ""
var _hero: Player
var _world: Node
var _grid := AStarGrid2D.new()
var _home := Vector2.ZERO
var _foot_probe := CircleShape2D.new()
var _hints: Array[String] = []
var _landmarks: Array[Vector2] = []
var _seen := {}
var _elapsed_px := 0.0
var _progress_since_cue := 0.0
var _max_gap_px := 0.0
var _failed := 0
var _checks := 0
var _track_views := false
var _direction := "out"
var _blocked_point := Vector2.INF


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): _seed = int(arg.trim_prefix("--seed="))
		if arg.begins_with("--out="): _out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	GameState.save_enabled = false
	GameState.reset_all()
	GameState.world_seed = _seed
	BiomeMap.configure(_seed, GameState.world_generation)
	GameState.player_snapshot = null
	var menu := MENU.instantiate()
	# 指定菜单为当前场景，使测试节点在生产换场流程中保持。
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await get_tree().process_frame
	(menu.get_node("MenuBox/StartBtn") as Button).pressed.emit()
	await get_tree().scene_changed
	_world = get_tree().current_scene
	_hero = _world.get_node("Player")
	_home = WorldConfig.spawn_pos()
	var view := _world.get_node_or_null("WildDenOverlook") as Node2D
	var south := _world.get_node_or_null("CampWaymark0") as Node2D
	var west := _world.get_node_or_null("CampWaymark1") as Node2D
	if not _check(view != null and south != null and west != null, "正式菜单进入新世界，路石和观察点在场"):
		_finish()
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(_hero.global_position.distance_to(_home) < 10.0 and GameState.player_snapshot == null, "从营地自然出生，无预存角色位置")
	_foot_probe.radius = 20.0
	EventBus.exploration_read_requested.connect(func(message: String) -> void: _hints.append(message))
	_landmarks.assign(view.trail_outcrops)
	var approach: Vector2 = view._approach
	_landmarks.append(approach)
	var exits := _landmarks.duplicate()
	exits.append(view.position)
	var outcrops := 0
	for at: Vector2 in view.trail_outcrops:
		if at.is_finite(): outcrops += 1
	_check(outcrops == 3, "样本地形中有三种不同地貌")
	print("WORLD SEED %d generation=%d spawn=%s markers=%s den=%s" % [
		_seed, GameState.world_generation, _home, _landmarks, view._den_position])
	_build_grid(view.position)
	if not _check(await _walk(south.position + Vector2(27, 16)), "实际走到双痕路石") \
			or not _check(await _interact("归痕"), "用交互输入读到双痕路石"):
		_finish()
		return
	if not _check(await _walk(west.position + Vector2(27, 16)), "实际走到回风路石") \
			or not _check(await _interact("灰白断岩"), "回风路石指向第一个实际地貌"):
		_finish()
		return
	_check(GameState.camp_waymarks == 3, "真实交互记录两次发现")
	if not _out.is_empty(): await _capture("camp-stone")
	_elapsed_px = 0.0
	_track_views = true
	for idx in exits.size():
		var at: Vector2 = exits[idx]
		if not at.is_finite():
			continue
		# 到可观察的岩边；停留在交互圈外缘容易和现场动态告示竞争。
		var foot := at if idx == exits.size() - 1 else at + at.direction_to(_home) * 52.0
		if not _check(await _walk(foot), "走到探索段 %d" % [idx + 1]):
			_finish()
			return
		if not _out.is_empty(): await _capture("part-%d" % [idx + 1])
	_max_gap_px = maxf(_max_gap_px, _progress_since_cue)
	_track_views = false
	var visibility := "通视三处地貌和临巢露岩" if DisplayServer.get_name() == "headless" \
		else "手机比例镜头内看得到三处地貌和临巢露岩"
	_check(_seen.size() == 4, visibility)
	if not _check(await _interact("山猪的巢还在用"), "生产入口观察真实山猪巢"):
		_finish()
		return
	_check(GameState.tracked_quest_id.is_empty() and GameState.outpost_quest.is_empty(), "全程未接任务或追踪标记")
	var outbound := _elapsed_px
	var outbound_gap := _max_gap_px
	_elapsed_px = 0.0
	_max_gap_px = 0.0
	_progress_since_cue = 0.0
	_seen.clear()
	_direction = "back"
	_track_views = true
	# 户外原路返回，未按回城按钮也未修改玩家坐标。
	exits.pop_back()
	exits.reverse()
	for at: Vector2 in exits:
		if at.is_finite() and not _check(await _walk(at + at.direction_to(_home) * 52.0), "可以沿地貌往回走"):
			_finish()
			return
	_check(await _walk(_home + Vector2(0, 100)) and _hero.global_position.distance_to(_home) < 150.0, "走回营地")
	_max_gap_px = maxf(_max_gap_px, _progress_since_cue)
	_track_views = false
	print("DISTANCE seed=%d outbound=%.1f inbound=%.1f outbound_cue_gap=%.1f return_cue_gap=%.1f return_cues=%d" % [
		_seed, outbound, _elapsed_px, outbound_gap, _max_gap_px, _seen.size()])
	if not _out.is_empty(): await _capture("back-in-camp")
	_finish()


func _build_grid(destination: Vector2) -> void:
	var x := minf(_home.x, destination.x)
	var y := minf(_home.y, destination.y)
	var i := maxf(_home.x, destination.x)
	var j := maxf(_home.y, destination.y)
	var lo := Vector2i((Vector2(x, y) / STEP).floor()) - Vector2i(24, 24)
	var hi := Vector2i((Vector2(i, j) / STEP).ceil()) + Vector2i(25, 25)
	_grid.region = Rect2i(lo, hi - lo)
	_grid.cell_size = Vector2.ONE * STEP
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _foot_probe
	query.collision_mask = 1
	query.exclude = [_hero.get_rid()]
	var space := _hero.get_world_2d().direct_space_state
	for row in range(lo.y, hi.y):
		for column in range(lo.x, hi.x):
			var cell := Vector2i(column, row)
			var p := Vector2(cell) * STEP
			# blocks() 已包含作者实际墙体。保留地也含可走的旧猎场道路，
			# 不把装饰禁用范围当作阻挡，否则回归自己制造绕路。
			var cannot := ObstacleField.blocks(p, 20.0) or ObstacleField.liquid_kind_at(p) != ""
			if not cannot and p.distance_to(_home) <= 970.0:
				query.transform = Transform2D(0.0, p)
				cannot = not space.intersect_shape(query, 1).is_empty()
			_grid.set_point_solid(cell, cannot)


func _cell(p: Vector2) -> Vector2i:
	var center := Vector2i((p / STEP).round())
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(-2, 3):
		for x in range(-2, 3):
			var c := center + Vector2i(x, y)
			if _grid.region.has_point(c) and not _grid.is_point_solid(c):
				var d := (Vector2(c) * STEP).distance_squared_to(p)
				if d < best_d:
					best = c
					best_d = d
	return best


func _walk(target: Vector2) -> bool:
	# 短暂停在活动怪身边并非不可通行。测试代理只用正常方向键绕过，
	# 不关闭生态、不移除障碍，只在本段暂时绕开阻塞格。
	var avoided: Array[Vector2i] = []
	var arrived := false
	for attempt in 5:
		_blocked_point = Vector2.INF
		arrived = await _walk_grid(target)
		if arrived or not _blocked_point.is_finite() or _hero.get("_is_dead"):
			break
		var cell := Vector2i((_blocked_point / STEP).round())
		if not _grid.region.has_point(cell) or _grid.is_point_solid(cell):
			break
		_grid.set_point_solid(cell, true)
		avoided.append(cell)
		print("REPLAN temporarily avoid %s" % cell)
	for cell in avoided:
		_grid.set_point_solid(cell, false)
	return arrived


func _walk_grid(target: Vector2) -> bool:
	var a := _cell(_hero.global_position)
	var b := _cell(target)
	if a.x < 0 or b.x < 0:
		print("NO GRID ENDPOINT for ", target)
		return false
	var path := _grid.get_point_path(a, b)
	if path.is_empty():
		print("NO PATH ", a, " -> ", b)
		return false
	for i in range(1 if path.size() > 1 else 0, path.size()):
		var point := path[i]
		var deadline := Engine.get_physics_frames() + 96
		while _hero.global_position.distance_to(point) > 8.0:
			if Engine.get_physics_frames() > deadline or _hero.get("_is_dead"):
				print("STOP pos=%s target=%s hp=%s" % [_hero.global_position, point, _hero.current_hp])
				_blocked_point = point
				_release()
				return false
			var previous := _hero.global_position
			var vec := previous.direction_to(point) * clampf(previous.distance_to(point) / 15.0, 0.68, 1.0)
			var mags := [-vec.x, vec.x, -vec.y, vec.y]
			for action in 4:
				if mags[action] > 0.01: Input.action_press(ACTIONS[action], mags[action])
				else: Input.action_release(ACTIONS[action])
			await get_tree().physics_frame
			var walked := previous.distance_to(_hero.global_position)
			_elapsed_px += walked
			if _track_views:
				_progress_since_cue += walked
				_check_visible()
	_release()
	return true


func _check_visible() -> void:
	var vp := get_viewport()
	var safe := vp.get_visible_rect().grow(-170.0)
	var from := _hero.global_position
	for i in _landmarks.size():
		var at := _landmarks[i]
		if _seen.has(i) or not at.is_finite() or from.distance_squared_to(at) > 720.0 * 720.0:
			continue
		var in_view := DisplayServer.get_name() == "headless" or safe.has_point(vp.canvas_transform * at)
		if not in_view or ObstacleField.blocks(from.lerp(at, 0.5), 10.0):
			continue
		var ray := PhysicsRayQueryParameters2D.create(from, at, 1)
		ray.exclude = [_hero.get_rid()]
		if _hero.get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			_seen[i] = _elapsed_px
			_max_gap_px = maxf(_max_gap_px, _progress_since_cue)
			_progress_since_cue = 0.0
			print("CUE %s %d travelled=%.1f range=%.1f at=%s" % [_direction, i + 1, _elapsed_px, from.distance_to(at), from])


func _release() -> void:
	for action: StringName in ACTIONS:
		Input.action_release(action)


func _interact(fragment: String) -> bool:
	for i in 4: await get_tree().physics_frame
	var previous := _hints.size()
	Input.action_press("interact")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("interact")
	print("HINT expected=%s actual=%s pos=%s context=%s" % [fragment,
		_hints[-1] if not _hints.is_empty() else "-", _hero.global_position, _hero._current_context()])
	for i in range(previous, _hints.size()):
		if _hints[i].contains(fragment):
			return true
	return false


func _capture(tag: String) -> void:
	if _out.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().create_timer(0.8).timeout
	var vp := get_viewport()
	var deadline := Time.get_ticks_msec() + 12000
	var streamer := _world.get_node("ChunkStreamer") as ChunkStreamer
	while Time.get_ticks_msec() < deadline:
		var inv := vp.canvas_transform.affine_inverse()
		var rect := vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv * rect.position, (inv * rect.end) - (inv * rect.position))):
			await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			if img.save_png(_out.path_join("%s-%d.png" % [tag, _seed])) == OK:
				print("CAPTURE %s %s" % [tag, img.get_size()])
			return
		await get_tree().process_frame
	print("CAPTURE unavailable ", tag)


func _check(ok: bool, label: String) -> bool:
	_checks += 1
	_failed += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	return ok


func _finish() -> void:
	print("=== WILD DEN WALK %s seed=%d checks=%d ===" % ["PASS" if _failed == 0 else "FAIL", _seed, _checks])
	get_tree().quit(int(_failed != 0))
