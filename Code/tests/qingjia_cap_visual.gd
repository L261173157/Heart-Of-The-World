## 纯表现视口压力夹具：真实 Boar 节点与物种资源，冻结物理，不计算手机帧率。
extends Node
const BOAR:=preload("res://scenes/monsters/boar.tscn")
const RIG:=preload("res://scripts/main/hd2d/rig/qingjia_rig.gd")
func _ready(): _run.call_deferred()
func _run():
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2);return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=true
	WorldSim.stop()
	WorldSim.sim=EcologySim.new()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	var turtles:Array[Boar]=[]
	for i in 6:
		var b:= BOAR.instantiate() as Boar
		add_child(b)
		b.set_physics_process(false)
		var inst:=MonsterInstance.new()
		inst.id=i+1;inst.species=load("res://data/species/turtle.tres");inst.age=100;inst.size_scale=1.;inst.spawn_pos=WorldConfig.spawn_pos()
		b.setup(inst)
		b.position=Vector2(180+i*130,250)
		turtles.append(b)
	for i in 50:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	var display:=0
	var fallback:=0
	for b in turtles:
		var r:=b.get_node_or_null("QingjiaRig")
		print("CAP ", r._has_slot, " ",r._displayed," ",b.visual.self_modulate.a)
		display+=int(r._displayed)
		fallback+=int(not r._displayed and b.visual.self_modulate.a==1.0)
	print("CAP total ",RIG.active_count," rendered ",display," fallback ",fallback)
	var ok:=RIG.active_count==4 and display==4 and fallback==2
	for b in turtles:
		b.position.x += 10000
	for i in 45:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	print("CAP released ",RIG.active_count)
	ok=ok and RIG.active_count==0
	print("=== QINGJIA CAP %s ===" % ["PASS" if ok else "FAIL"])
	get_tree().quit(int(not ok))
