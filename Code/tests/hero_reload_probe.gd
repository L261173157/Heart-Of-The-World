## Isolated actual Player scene-lifetime probe with real touch movement.
## Measures freeing a hero while its worker is underway (not full menu loading).
## Fresh process per mode; no fixed FPS for timing.
extends Node
const PLAYER:=preload("res://scenes/player/player.tscn")
var hero:Player
func _ready():_run.call_deferred()
func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
func _spawn()->Player:
	var p:Player=PLAYER.instantiate()
	add_child(p)
	p.teleport_to(WorldConfig.spawn_pos())
	return p
func _run():
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=false
	WorldSim.stop()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	var mode:="early"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):mode=arg.trim_prefix("--mode=")
	hero=_spawn()
	for i in 10:await _frame()
	var rig:=hero.get_node("LiveHeroRig")
	GameState.settings["live_hero_rig"]=mode!="off"
	var saw_pending:=false
	if mode!="off":
		for i in 600:
			await get_tree().physics_frame
			if HeroMotionPreparation.is_preparing() and HeroMotionPreparation._thread.is_alive():
				saw_pending=true
				if mode=="early":break
			if mode=="warm" and rig._output_visible:break
	var initial_live:bool=rig._output_visible
	var begin:=Time.get_ticks_usec()
	hero.queue_free()
	await get_tree().process_frame
	var removed:=Time.get_ticks_usec()
	hero=_spawn()
	var start:=hero.global_position
	TouchInput.joystick_active=true
	TouchInput.move_vector=Vector2.RIGHT
	var moved:=false
	for i in 180:
		await _frame()
		if hero.global_position.distance_to(start)>3.0:
			moved=true;break
	var control:=Time.get_ticks_usec()
	TouchInput.reset()
	print("RELOAD mode=",mode," pending_seen=",saw_pending," initial_live=",initial_live," remove_ms=",(removed-begin)/1000.0," controllable_ms=",(control-begin)/1000.0," moved=",moved)
	var live:=false
	if mode!="off":
		rig=hero.get_node("LiveHeroRig")
		for i in 700:
			await _frame()
			if rig._output_visible:
				var rect:Rect2i=rig.viewport.get_texture().get_image().get_used_rect()
				live=rect.size.x>10 and rect.size.y>10 and hero.visual.self_modulate.a==0.0
				break
	var reuse:=mode!="early" or (HeroMotionPreparation.jobs_started==1 and HeroMotionPreparation.results_claimed==1)
	var mode_ok:= (mode=="early" and saw_pending and not initial_live) or (mode=="warm" and initial_live) or (mode=="off" and not initial_live and HeroMotionPreparation.jobs_started==0)
	print("RELOAD ownership jobs=",HeroMotionPreparation.jobs_started," claimed=",HeroMotionPreparation.results_claimed," live=",live," reuse=",reuse)
	get_tree().quit(int(not moved or not mode_ok or (mode!="off" and not live) or not reuse))
