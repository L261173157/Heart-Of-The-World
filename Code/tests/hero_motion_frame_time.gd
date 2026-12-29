## Same physics ticks and real touch inputs in every native non-fixed run.
## Isolated Player + real immobilized target, not full-world/iPhone performance.
extends Node
const PLAYER:=preload("res://scenes/player/player.tscn")
const GOBLIN:=preload("res://scenes/monsters/goblin.tscn")
var hero:Player
var target:MonsterBase
var rig:Node
var stage:=""
var ticks:=0
var limit:=0
var stage_done:=false
var distance:=0.0
var prev_pos:=Vector2.ZERO
var attacks:=0
var active_ticks:=0
var was_active:=false
var times:Array[float]=[]
var prior:=0
func _ready():
	process_physics_priority=-100
	_run.call_deferred()
func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
func _physics_process(_dt):
	if stage.is_empty() or stage_done:return
	if ticks>0:
		distance+=hero.global_position.distance_to(prev_pos)
		var active:=hero._attack_timer>0.0 or hero._attack_anim_linger>0.0
		active_ticks+=int(active)
		attacks+=int(active and not was_active)
		was_active=active
	prev_pos=hero.global_position
	if ticks>=limit:
		TouchInput.reset()
		stage_done=true
		return
	TouchInput.joystick_active=true
	if stage=="walk":
		TouchInput.move_vector=Vector2.RIGHT if ticks<60 else Vector2.LEFT
	else:
		TouchInput.move_vector=Vector2.ZERO
		if ticks%60==0:TouchInput.queue_attack()
	ticks+=1
func _measure(mode:String, physics_ticks:int)->bool:
	TouchInput.reset()
	stage=mode
	ticks=0;limit=physics_ticks;stage_done=false
	distance=0.0;attacks=0;active_ticks=0;was_active=false
	var hp_before:=target.current_hp if is_instance_valid(target) else 0.0
	times.clear()
	prior=Time.get_ticks_usec()
	while not stage_done:
		await _frame()
		var now:=Time.get_ticks_usec()
		times.append((now-prior)/1000.0)
		prior=now
	stage=""
	var damage:=hp_before-target.current_hp if is_instance_valid(target) else 0.0
	times.sort()
	var n:=times.size()
	print("EQUAL_WORK stage=",mode," ticks=",ticks," frames=",n," elapsed_ms=",times.reduce(func(a,b):return a+b,0.0)," p50_ms=",times[n/2]," p95_ms=",times[mini(n-1,int(n*0.95))]," peak_ms=",times[-1]," distance=",distance," attacks=",attacks," active_ticks=",active_ticks," damage=",damage)
	return (distance>100.0 if mode=="walk" else attacks==3 and damage>0.0) and ticks==physics_ticks
func _run():
	seed(20260908)
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=false
	GameState.settings["auto_aim"]=false
	GameState.settings["screen_shake"]=false
	WorldSim.stop()
	WorldSim.sim=EcologySim.new()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	hero=PLAYER.instantiate();add_child(hero)
	hero.teleport_to(WorldConfig.spawn_pos())
	rig=hero.get_node("LiveHeroRig")
	var wanted:=not "--legacy" in OS.get_cmdline_user_args()
	GameState.settings["live_hero_rig"]=wanted
	var start:=Time.get_ticks_usec()
	for i in 500:
		await _frame()
		if not wanted or rig._output_visible:break
	print("FIRST_VISIBLE mode=", "live" if wanted else "legacy", " elapsed_ms=",(Time.get_ticks_usec()-start)/1000.0)
	if wanted and not rig._output_visible:
		print("FAIL live rig did not warm");get_tree().quit(1);return
	for i in 30:await _frame()
	var ok:=await _measure("walk",120)
	for i in 30:await _frame()
	# Place a real target on the current facing side once, then use identical
	# attack presses. Disable target movement/physics, not player damage.
	target=GOBLIN.instantiate();add_child(target)
	target.set_physics_process(false);target.set_process(false)
	var species:SpeciesData=preload("res://data/species/goblin.tres").duplicate()
	species.defense_reduction=0.0
	var at:=hero.global_position+Vector2(-48,0)
	var inst:=WorldSim.sim.spawn_instance(species,"hero_timing",200,0,1.0,false,at)
	target.setup(inst)
	target.global_position=at;target.current_hp=10000.0;target.collision_mask=0
	for i in 20:await _frame()
	ok=(await _measure("attack",180)) and ok
	print("=== HERO EQUAL WORK ","PASS" if ok else "FAIL"," ===")
	get_tree().quit(int(not ok))
