## Actual world view at the hill fortress gate. Location fixture, not a playthrough.
extends Node
const MAIN:=preload("res://scenes/main/main.tscn")
func _ready():_run.call_deferred()
func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
func _run():
	GameState.save_enabled=false
	GameState.reset_all();GameState.world_seed=BiomeMap.DEFAULT_SEED
	GameState.settings["live_hero_rig"]=false
	var out:=""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):out=arg.trim_prefix("--out=")
	var world:=MAIN.instantiate();add_child(world)
	var hero:Player=world.get_node("Player")
	await get_tree().physics_frame
	var site:Dictionary={}
	for d:Dictionary in ObstacleField.dungeons():
		if d.terrain=="hill":site=d;break
	if site.is_empty():get_tree().quit(1);return
	hero.teleport_to(Vector2(site.center)+Vector2(0,192))
	hero._protect_timer=1000
	var streamer:=world.get_node("ChunkStreamer") as ChunkStreamer
	streamer.warmup()
	var loaded:=false
	for attempt in 400:
		await _frame()
		var vp:=get_viewport()
		var inv:=vp.canvas_transform.affine_inverse()
		var r:=vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*r.position, inv*r.end-inv*r.position)):
			loaded=true;break
	for i in 20:await _frame()
	if not out.is_empty():get_viewport().get_texture().get_image().save_png(out)
	print("=== HILL FORTRESS ", "PASS" if loaded else "FAIL"," ===")
	get_tree().quit(int(not loaded))
