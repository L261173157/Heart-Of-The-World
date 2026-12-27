## Desk renderer diagnostic only. Native non-fixed frame intervals, fixed actor locations, no phone claim.
extends Node
const BOAR := preload("res://scenes/monsters/boar.tscn")
const BOSS := preload("res://scenes/monsters/guardian.tscn")
const PLAYER := preload("res://scenes/player/player.tscn")
const RIG := preload("res://scripts/main/hd2d/rig/enemy_rig.gd")
var hero: Player
var actors: Array[MonsterBase] = []

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=false
	WorldSim.stop()
	WorldSim.sim=EcologySim.new()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	hero=PLAYER.instantiate()
	add_child(hero)
	hero.global_position=Vector2(640,300)
	hero.get_node("Camera2D").enabled=false
	hero.set_physics_process(false)
	for i in 7:
		var a: MonsterBase = (BOSS if i==6 else BOAR).instantiate()
		add_child(a)
		a.set_physics_process(false)
		var inst:=MonsterInstance.new()
		inst.id=i+1
		inst.species=load("res://data/species/turtle_king.tres" if i==6 else "res://data/species/turtle.tres")
		inst.age=200
		inst.size_scale=inst.species.boss_size_scale if i==6 else 1.0
		inst.spawn_pos=WorldConfig.spawn_pos()
		a.setup(inst)
		a.position=Vector2(160+i*146,230 if i%2==0 else 380)
		actors.append(a)
	var ok:=true
	for enabled in [false,true,false,true]:
		GameState.settings["live_hero_rig"]=enabled
		# Include transition separately, not in steady-state percentile.
		var times: Array[float] = []
		var prior:=Time.get_ticks_usec()
		var warm_start:=Time.get_ticks_usec()
		var hr:=hero.get_node("LiveHeroRig")
		for i in 1000:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			times.append((now-prior)/1000.0)
			prior=now
			if i>=49 and (hr.ready_to_render and hr._output_visible)==enabled and RIG.active_count==(4 if enabled else 0):break
			if now-warm_start>15000000:break
		times.sort()
		var hero_live: bool = hr.ready_to_render and hr._output_visible
		ok=ok and hero_live==enabled and RIG.active_count==(4 if enabled else 0)
		print("TRANSITION live=",enabled," peak_ms=",times[-1]," enemy_slots=",RIG.active_count," hero=",hero_live)
		times.clear()
		prior=Time.get_ticks_usec()
		for i in 150:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			times.append((now-prior)/1000.0)
			prior=now
		times.sort()
		print("STEADY live=", enabled," p50_ms=",times[74]," p95_ms=",times[142]," peak_ms=",times[-1], " enemy_slots=", RIG.active_count)
	print("=== ENEMY FRAME TIME ", "PASS" if ok else "FAIL", " ===")
	get_tree().quit(int(not ok))
