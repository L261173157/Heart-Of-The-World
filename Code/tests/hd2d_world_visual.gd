## Native renderer proof, deliberately separate from the headless coverage contract.
## A fake/stale, blank, clipped or hidden rig frame fails instead of claiming success.
extends Node

const MENU := preload("res://scenes/ui/main_menu.tscn")
const MAIN := preload("res://scenes/main/main.tscn")
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
var folder := ""
var hero: Player
var world: Node
var rig: Node
var captures := 0
var failures := 0
var render_times: Array[float] = []

func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			folder = arg.trim_prefix("--out=")
	run.call_deferred()

func wait_draws(count: int) -> void:
	for i in count:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

func capture(label: String) -> void:
	await wait_draws(3)
	var frame := get_viewport().get_texture().get_image()
	if frame == null or frame.is_empty() or frame.get_width() < 640:
		failures += 1
		return
	var path := folder.path_join(label + ".png")
	if frame.save_png(path) == OK:
		captures += 1
		print("CAPTURE " + path)
	else:
		failures += 1
	if is_instance_valid(rig):
		var mask: Image = rig.viewport.get_texture().get_image()
		if mask == null or mask.is_empty():
			failures += 1
			return
		var used := mask.get_used_rect()
		if used.size.y < 24 or used.size.x < 12 or used.position.x <= 0 or used.position.y <= 0 \
				or used.end.x >= mask.get_width() or used.end.y >= mask.get_height():
			failures += 1
			print("RIG ALPHA/CROP FAIL ", label, " ", used)
		else:
			print("RIG ALPHA ", label, " ", used)

func visit(label: String, position: Vector2) -> void:
	hero.teleport_to(position)
	var terrain := world.get_node("ChunkStreamer") as ChunkStreamer
	terrain.warmup()
	await wait_draws(16)
	await capture(label)

func run() -> void:
	if DisplayServer.get_name() == "headless" or folder.is_empty() or not folder.is_absolute_path():
		push_error("HD2D visual requires a native graphics display and --out=<absolute path>")
		get_tree().quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		get_tree().quit(2)
		return
	GameState.save_enabled = false
	GameState.reset_all()
	GameState.world_seed = BiomeMap.DEFAULT_SEED
	GameState.settings["live_hero_rig"] = true
	var menu := MENU.instantiate()
	add_child(menu)
	await capture("00-title")
	menu.queue_free()
	await get_tree().process_frame
	world = MAIN.instantiate()
	add_child(world)
	hero = world.get_node("Player")
	rig = hero.get_node("LiveHeroRig")
	await wait_draws(8)
	if not rig.ensure_rig():
		get_tree().quit(1)
		return
	await visit("01-camp", WorldConfig.spawn_pos())
	for family: String in ["plains", "forest", "swamp", "hill", "snow", "lava"]:
		var patch: Dictionary = BiomeMap.patches_of_terrain(family)[0]
		await visit("biome-" + family, Vector2(patch.center) + Vector2(2200, 1400))
	for idx in 2:
		await visit("interior-%d" % idx, ObstacleField.interior_pocket(idx))
	var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	await visit("courtyard-bridge", center + RELIEF.BRIDGE.get_center())
	await visit("courtyard-stairs", center + RELIEF.STAIR_ORIGINS[0] + Vector2(22, 8))
	await visit("00-first-outpost", OutpostLayout.center())
	for family: String in CampaignLayout.sites():
		if family != "plains":
			var site: Dictionary = CampaignLayout.sites()[family]
			await visit("outpost-" + family, site.center)
	for fort: Dictionary in ObstacleField.dungeons():
		await visit("fortress-" + str(fort.terrain), fort.center)
	await visit("movement-start", WorldConfig.spawn_pos())
	TouchInput.joystick_active = true
	TouchInput.move_vector = Vector2.RIGHT
	var started := Time.get_ticks_usec()
	for i in 40:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		render_times.append((now - started) / 1000.0)
		started = now
	TouchInput.reset()
	await capture("movement-end")
	render_times.sort()
	print("Observed frame interval p95 (ms; includes presentation pacing): ", render_times[37])
	print("=== HD2D WORLD VISUAL %s (%d captures) ===" % ["PASS" if failures == 0 else "FAIL", captures])
	get_tree().quit(int(failures > 0))
