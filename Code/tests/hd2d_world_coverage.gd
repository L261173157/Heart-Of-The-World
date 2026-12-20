extends Node
## This is a scene graph and gameplay parity contract, not a GPU screenshot test.
const MENU := preload("res://scenes/ui/main_menu.tscn")
const MAIN := preload("res://scenes/main/main.tscn")
const DEPTH := preload("res://scripts/main/hd2d/depth_art.gd")
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
var failures := 0
var checks := 0

func _ready() -> void:
	run.call_deferred()

func check(ok: bool, detail: String) -> void:
	checks += 1
	failures += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", detail])

func frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
		await get_tree().process_frame

func run() -> void:
	GameState.save_enabled = false
	GameState.reset_all()
	var menu := MENU.instantiate()
	add_child(menu)
	await frames(2)
	var vignette := get_tree().get_first_node_in_group("hd2d_title_vignette")
	check(vignette != null and vignette.is_visible_in_tree(), "标题场景实际挂载近/远景")
	menu.queue_free()
	await frames(2)
	var world := MAIN.instantiate()
	add_child(world)
	await frames(5)
	var hero := world.get_node("Player") as Player
	var rig := hero.get_node("LiveHeroRig")
	var equipped := bool(rig.ensure_rig())
	check(equipped, "正式场景共享 65 骨主角")
	if not equipped:
		get_tree().quit(1)
		return
	var terrain := world.get_node("ChunkStreamer") as ChunkStreamer
	for family: String in ["plains", "forest", "swamp", "hill", "snow", "lava"]:
		var patch: Dictionary = BiomeMap.patches_of_terrain(family)[0]
		var at := Vector2(patch.center) + Vector2(2200, 1400)
		hero.teleport_to(at)
		terrain.warmup()
		await frames(2)
		rig.tick_pose(1.0 / 60.0)
		# Streaming can be slower when a tile contains the optional reflection mask.
		# Wait for the actual ground under the landed actor, not a fixed frame count.
		var found_ground := false
		var landed_terrain := ""
		for attempt in 24:
			landed_terrain = BiomeMap.terrain_at(hero.global_position)
			var origin := (hero.global_position / float(ChunkStreamer.CHUNK)).floor() * ChunkStreamer.CHUNK
			for sprite: Sprite2D in get_tree().get_nodes_in_group("hd2d_streamed_ground"):
				if sprite.global_position == origin and sprite.material == DEPTH.ground_material() and sprite.texture != null:
					found_ground = true
					break
			if found_ground:
				break
			await frames(1)
		check(found_ground and landed_terrain == family, "%s 使用实际群系地块和世界光影 (landed=%s, loaded=%s)" % [family, landed_terrain, found_ground])
		check(rig.elevation_px == 0.0, "出院传送恢复 %s 脚点" % family)
	var buildings := get_tree().get_nodes_in_group("hd2d_camp_building")
	check(buildings.size() == 5, "营地实际五座建筑已挂载")
	for building: Node2D in buildings:
		var art := building.get_child(0) as Sprite2D
		check(art != null and art.material == DEPTH.prop_material()
			and art.get_node_or_null("HD2DPropShadow") != null, "营地建筑有统一受光和投影")
	var forts := get_tree().get_nodes_in_group("hd2d_fortress_ground")
	check(forts.size() == ObstacleField.dungeons().size() and not forts.is_empty(), "所有种子城塞都有内院立面材质")
	var campaign := get_tree().get_nodes_in_group("hd2d_campaign_ground")
	check(campaign.size() == CampaignLayout.sites().size() - 1, "主线五个外地据点都有统一地表材质")
	var outpost := get_tree().get_first_node_in_group("hd2d_outpost_ground") as Node2D
	check(outpost != null and outpost.material == DEPTH.ground_material(), "首章前哨铺装实际挂载")
	for idx in 2:
		var interior := world.get_node_or_null("TownInterior%d" % idx)
		check(interior != null and interior.get_node_or_null("HD2DStoneLantern") != null, "营地室内 %d 有专用道具" % idx)
	var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	var start := center + RELIEF.BRIDGE.get_center()
	hero.teleport_to(start)
	rig.tick_pose(1.0 / 60.0)
	check(hero.global_position == start and rig.elevation_px == RELIEF.MAX_LIFT, "过桥三维表现抬脚，不改真实位置")
	for side: Vector2 in [Vector2(-73, 70), Vector2(8, 70), Vector2(-32, 115)]:
		check(RELIEF.projected_height(side) == 0.0, "桥外不抬高 %s" % side)
	var ik_proved := false
	for row: int in range(1, 12):
		hero.teleport_to(center + RELIEF.BRIDGE.position + Vector2(40, row))
		rig.tick_pose(1.0 / 60.0)
		var base: Dictionary = rig.solver.current_pose
		var fitted: Dictionary = rig.rendered_terrain_pose(base)
		for side: String in ["l", "r"]:
			var foot_name := "foot_" + side
			if fitted[foot_name].origin.distance_to(base[foot_name].origin) > 0.0001:
				var thigh: Vector3 = fitted["thigh_" + side].origin
				var knee: Vector3 = fitted["calf_" + side].origin
				var ankle: Vector3 = fitted[foot_name].origin
				ik_proved = absf(thigh.distance_to(knee) - rig.solver.math.lengths["calf_" + side]) < 0.001 \
					and absf(knee.distance_to(ankle) - rig.solver.math.lengths[foot_name]) < 0.001
				if ik_proved: break
		if ik_proved: break
	check(ik_proved, "桥坡根据脚位独立解算膝踝并保持骨长")
	for foot: Vector2 in RELIEF.STAIR_ORIGINS:
		check(RELIEF.projected_height(foot + Vector2(24, 7)) > 0.0, "坡面表现承接旧庭院踏阶")
		check(RELIEF.projected_height(foot + Vector2(24, 15)) == 0.0, "踏阶外不干预脚点")
	world.queue_free()
	await frames(2)
	print("=== HD2D WORLD COVERAGE %s (%d checks) ===" % ["PASS" if failures == 0 else "FAIL", checks])
	get_tree().quit(int(failures > 0))
