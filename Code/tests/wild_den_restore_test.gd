extends Node

var _checks := 0
var _failures := 0
var _seed := BiomeMap.DEFAULT_SEED
var _out := ""


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			_seed = int(arg.trim_prefix("--seed="))
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	_failures += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _run() -> void:
	GameState.save_enabled = false
	GameState.SAVE_PATH = "user://wild_den_restore_%d.json" % OS.get_process_id()
	GameState.world_seed = _seed
	BiomeMap.configure(_seed)
	var world := preload("res://scenes/main/main.tscn").instantiate()
	add_child(world)
	await get_tree().physics_frame
	WorldSim.set_process(false)
	var view := world.get_node_or_null("WildDenOverlook")
	_check(view != null, "真实生态世界装配观察点")
	if view == null:
		_finish()
		return
	var camp := WorldConfig.spawn_pos()
	var p: Vector2 = view.position
	var den: Vector2 = view._den_position
	var approach: Vector2 = view._approach
	_check(p.distance_to(camp) > WorldConfig.HOME_CAMP_RADIUS + 160.0, "没有覆盖营地")
	_check(view._fits(p, 50.0) and view._clear_sight(p, den, false), "观察点为真实干地并通视巢")
	_check(approach.is_finite(), "靠近能找到同一片区域内的灰白露岩")
	if approach.is_finite():
		_check(view._fits(approach, 58.0) and view._clear_sight(approach, p, true), "露岩至石洼可步行，不画假通路")
		print("DEN APPROACH home=", camp, " landmark=", approach, " overlook=", p, " den=", den)
	var trail: PackedVector2Array = view.hunting_trail.duplicate()
	print("HUNTING TRAIL seed=%d patches=%d" % [_seed, trail.size()])
	_check(not trail.is_empty(), "这两个样本可形成真实干地草径")
	var trail_safe := true
	var side: Vector2 = view.trail_outcrops[1].direction_to(view.trail_outcrops[2]).orthogonal()
	for at in trail:
		trail_safe = trail_safe and view._trail_ground(at, side)
		for item: Dictionary in CampaignLayout.objects() + OutpostLayout.objects() + LandmarkRegistry.landmarks():
			var anchor: Vector2 = item.get("position", item.get("pos", Vector2.INF))
			trail_safe = trail_safe and anchor.distance_to(at) >= 104.0
	_check(trail_safe, "草径不覆盖墙、水域或已有交互物件")
	_check(view.get_node_or_null("OldHuntingTrail") is Node2D, "草径仅为地景节点")
	var second: Vector2 = view.trail_outcrops[1]
	view.trail_outcrops[1] = Vector2.INF
	view._choose_hunting_trail()
	_check(view.hunting_trail.is_empty(), "缺少砾滩时不生成虚假通路")
	view.trail_outcrops[1] = second
	view._choose_hunting_trail()
	_check(view.hunting_trail == trail, "同一地图重复生成保持一致")
	_check(view.current_status() == "occupied", "真实新世界初始巢存在")
	var player := get_tree().get_first_node_in_group("player") as Player
	var hints: Array[String] = []
	EventBus.exploration_read_requested.connect(func(message: String) -> void: hints.append(message))
	var west := world.get_node_or_null("CampWaymark1") as Node2D
	var south := world.get_node_or_null("CampWaymark0") as Node2D
	_check(west != null and south != null, "实装两处营地路石")
	if west != null and south != null:
		west.interact()
		_check(GameState.camp_waymarks == 0, "不能远程读路石")
		for mark: Node2D in [west, south]:
			player.teleport_to(mark.position + Vector2(29, 17))
			await get_tree().physics_frame
			var context: Dictionary = player._current_context()
			_check(context.get("target_title", "") == mark.title, "原近身交互选择 " + str(mark.title))
			player._try_interact()
			if mark == west:
				_check(not hints.is_empty() and hints[-1].contains("就能回营") and hints[-1].contains("风口石洼"), "区分回营路线和远行地标")
		_check(GameState.camp_waymarks == 3, "逆序读两石，保留已读位")
		_check(GameState.tracked_quest_id.is_empty() and GameState.outpost_quest.is_empty(), "没有接任务或改追踪")
		GameState.save_enabled = true
		_check(GameState.save_now(false), "真实隔离存档保存")
		var snapshot: Variant = JSON.parse_string(FileAccess.get_file_as_string(GameState.SAVE_PATH))
		_check(snapshot is Dictionary and int(snapshot.get("camp_waymarks", 0)) == 3, "隔离存档含两处已读")
		GameState.save_enabled = false


	# 模拟首处地貌不生成的合法回退；必须仍能知道营地方向和石洼信息。
	if west != null:
		var originally: Vector2 = view.trail_outcrops[0]
		view.trail_outcrops[0] = Vector2.INF
		player.teleport_to(west.position + Vector2(29, 17))
		await get_tree().physics_frame
		var count := hints.size()
		player._try_interact()
		_check(hints.size() > count and not hints[-1].contains("灰白断岩")
			and hints[-1].contains("就能回营") and hints[-1].contains("风口石洼"),
			"首处地貌省略时不报假线索，仍提示回营和石洼")
		view.trail_outcrops[0] = originally

	# 近身入口应选中观察点，而非附近先前已有的支线牌。
	var toward_camp := p.direction_to(camp)
	for offset: Vector2 in [toward_camp * 64.0, toward_camp.rotated(0.66) * 61.0, toward_camp.rotated(-0.66) * 58.0]:
		if not view._fits(p + offset, 18.0) or not view._clear_sight(p + offset, p, true):
			continue
		player.teleport_to(p + offset)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var context: Dictionary = player._current_context()
		_check(context.get("target_title", "") == view.title, "靠近石洼优先显示真实观察入口 %s" % offset)

	var sim: EcologySim = world._sim
	var key: String = "%s|山猪" % view._region_id
	if not _out.is_empty() and DisplayServer.get_name() != "headless":
		# 仅取局部画面，定位不是往返测试。
		player.teleport_to(approach if approach.is_finite() else p)
		var streamer := world.get_node("ChunkStreamer") as ChunkStreamer
		streamer.warmup()
		var deadline := Time.get_ticks_msec() + 22000
		var captured := false
		while Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			var viewport := get_viewport()
			var inv := viewport.get_canvas_transform().affine_inverse()
			var r := viewport.get_visible_rect()
			if streamer.has_loaded_world_rect(Rect2(inv * r.position, (inv * r.end) - (inv * r.position))):
				await RenderingServer.frame_post_draw
				captured = viewport.get_texture().get_image().save_png(_out) == OK
				break
		_check(captured, "加载后的实际桌面帧")
	if not world._nest_nodes.has(key):
		world._create_nest_node(key, view._region_id, "山猪")
	var nest: Node = world._nest_nodes.get(key)
	_check(nest != null, "观察点连接可受击巢，不是装饰假巢")
	if nest != null:
		for i in NestNode.NEST_HP:
			nest.take_damage(1.0)
		_check(view.current_status() == "rebuilding", "真实受击改变现场状态")
		var cold := EcologySim.new()
		_check(cold.restore_from_dict(sim.regions.values(), sim.species_list, sim.to_dict(), WorldConfig.boss_anchors()), "独立模拟实例冷读")
		_check(not cold.nests.get(key, {}).get("active", true) and cold.nests.get(key, {}).get("rebuild", 0) > 0, "冷读保留破巢及重建倒计时")
		for i in EcologySim.NEST_REBUILD_TICKS:
			sim._process_nests()
		_check(view.current_status() == "occupied", "真实重建刷新观察结果")
	_finish()


func _finish() -> void:
	print("=== WILD DEN RESTORE %s seed=%d (%d checks) ===" % ["PASS" if _failures == 0 else "FAIL", _seed, _checks])
	get_tree().quit(0 if _failures == 0 else 1)
