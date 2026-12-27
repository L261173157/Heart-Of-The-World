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
	var mode := "mixed"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--case="): mode=arg.trim_prefix("--case=")
	var want_hero := mode in ["hero","mixed"]
	var wanted_enemies := 4 if mode=="mixed" else (1 if mode in ["boss","q1"] else (3 if mode=="q3" else 0))
	var hr:=hero.get_node("LiveHeroRig")
	hr.set_physics_process(want_hero)
	for i in actors.size():
		var a:=actors[i]
		var r:=a.get_node("LavaKingRig" if a is Guardian else "QingjiaRig")
		r.set_process(mode=="mixed" or (mode=="boss" and i==6) or (mode=="q1" and i==0) or (mode=="q3" and i<3))
	for i in 40:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	var ok := true
	var start:=Time.get_ticks_usec()
	var prior:=start
	var times: Array[float] = []
	var first_visible_ms := -1.0
	var first_complete_ms := -1.0
	var first_visible_frame := -1
	var first_hero_seen := false
	var visibility_gaps := 0
	GameState.settings["live_hero_rig"]=mode!="legacy"
	for i in 500:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		times.append((now-prior)/1000.0)
		prior=now
		var hero_live: bool=hr.ready_to_render and hr._output_visible
		var displayed:=0
		for a in actors:
			var r:=a.get_node("LavaKingRig" if a is Guardian else "QingjiaRig")
			displayed+=int(r._displayed)
			if r._displayed==(a.visual.self_modulate.a>0.0): visibility_gaps+=1
		if hero_live==(hero.visual.self_modulate.a>0.0): visibility_gaps+=1
		if first_visible_frame<0 and (hero_live or displayed>0 or mode=="legacy"):
			first_visible_frame=i
			first_visible_ms=(now-start)/1000.0
			# Test-only readback after timing the first completed frame.
			prior=Time.get_ticks_usec()
		if hero_live and not first_hero_seen:
			first_hero_seen=true
			var rect:Rect2i=hr.viewport.get_texture().get_image().get_used_rect()
			print("FIRST_HERO_PIXELS ",rect)
			ok=ok and rect.size.x>10 and rect.size.y>10
			prior=Time.get_ticks_usec()
		if hero_live==want_hero and displayed==wanted_enemies:
			if first_complete_ms<0: first_complete_ms=(now-start)/1000.0
			if i>=49: break
		if now-start>15000000: break
	times.sort()
	ok=ok and first_complete_ms>=0 and visibility_gaps==0
	print("COLD case=",mode," peak_ms=",times[-1]," first_visible_ms=",first_visible_ms," first_complete_ms=",first_complete_ms," gaps=",visibility_gaps," slots=",RIG.active_count)
	times.clear()
	prior=Time.get_ticks_usec()
	for i in 150:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		times.append((now-prior)/1000.0)
		prior=now
	times.sort()
	print("STEADY case=",mode," p50_ms=",times[74]," p95_ms=",times[142]," peak_ms=",times[-1])
	print("=== ISOLATION ", "PASS" if ok else "FAIL", " ===")
	get_tree().quit(int(not ok))
