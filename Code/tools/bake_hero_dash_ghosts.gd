## Native source bake for the compact A dash trail. Uses the actual Player, rig,
## camera, Sword remount and production touch action clocks. No runtime readback.
## Run with --rendering-method gl_compatibility --fixed-fps 60 and --out=<png>.
extends Node2D

const PLAYER := preload("res://scenes/player/player.tscn")
const CELL := 128
const HEADINGS := 8
const PHASES := 3
const ROWS := PHASES * 2 # ordinary dash, then dash-strike
var hero: Player
var rig: Node
var atlas := Image.create_empty(CELL*HEADINGS, CELL*ROWS, false, Image.FORMAT_RGBA8)
var out := ""
var failed := 0

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out=arg.trim_prefix("--out=")
	_run.call_deferred()

func step(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

func _run() -> void:
	if DisplayServer.get_name()=="headless" or out.is_empty() or Engine.get_physics_ticks_per_second()!=60:
		push_error("Bake requires native graphics, fixed 60 simulation steps, and --out=<png>")
		get_tree().quit(2);return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=true
	GameState.settings["auto_aim"]=false
	GameState.settings["screen_shake"]=false
	WorldSim.stop()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	hero=PLAYER.instantiate()
	add_child(hero)
	rig=hero.get_node("LiveHeroRig")
	await step(20)
	var ready_deadline := Time.get_ticks_msec() + 10000
	while is_instance_valid(rig) and not (rig.ready_to_render and rig.output.visible) and Time.get_ticks_msec() < ready_deadline:
		await step(1)
	if not is_instance_valid(rig) or not rig.ready_to_render or not rig.output.visible:
		push_error("Live compact rig not rendered")
		get_tree().quit(2);return
	for attack in 2:
		for i in HEADINGS:
			hero.teleport_to(WorldConfig.spawn_pos())
			hero._dash_cd=0.0
			hero._attack_cooldown=0.0
			hero.current_mp=hero.stats.max_mp()
			var dir:=Vector2.from_angle(float(i)*TAU/float(HEADINGS))
			TouchInput.joystick_active=true
			TouchInput.move_vector=dir
			await step(18)
			TouchInput.reset()
			await step(4)
			if attack==1:
				TouchInput.queue_attack()
				await step(3)
			TouchInput.queue_dash()
			# The first captured pose precedes the first real residual. Following
			# poses span the three actual residual spawn instants of a 0.18s dash.
			await step(2)
			for phase in PHASES:
				if phase>0: await step(3)
				var img:Image=rig.viewport.get_texture().get_image()
				if img.get_format()!=Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				var bounds:=img.get_used_rect()
				var valid:bool=hero._dash_timer>0.0 and hero.facing.dot(dir)>0.99 and rig.last_state==("attack" if attack else "dash") and img.get_size()==Vector2i(CELL,CELL) and bounds.size.x>12 and bounds.size.y>25 and bounds.position.x>=2 and bounds.position.y>=2 and bounds.end.x<=126 and bounds.end.y<=126
				failed+=int(not valid)
				print("%s kind=%d heading=%d phase=%d state=%s age=%.3f bounds=%s" % ["BAKE" if valid else "FAIL",attack,i,phase,rig.last_state,Player.DASH_TIME-hero._dash_timer,bounds])
				atlas.blit_rect(img,Rect2i(0,0,CELL,CELL),Vector2i(i*CELL,(attack*PHASES+phase)*CELL))
			await step(22)
	if failed==0:
		failed+=int(atlas.save_png(out)!=OK)
	hero.queue_free()
	await get_tree().process_frame
	print("=== HERO DASH BAKE %s (%d samples) ===" % ["PASS" if failed==0 else "FAIL",HEADINGS*ROWS])
	get_tree().quit(int(failed!=0))
