## Decode the actual ecology JSON and reconstruct the species adapter with a saved dead instance.
extends Node
const BOAR := preload("res://scenes/monsters/boar.tscn")
const WILD := preload("res://scenes/monsters/goblin.tscn")
const BOSS := preload("res://scenes/monsters/guardian.tscn")
const RIG := preload("res://scripts/main/hd2d/rig/enemy_rig.gd")

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=true
	WorldSim.stop()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	var region:=SimRegion.new()
	region.id="fixture"
	region.terrain="lava"
	region.center=WorldConfig.spawn_pos()
	var species:=SpeciesCatalog.build_all()
	var sim:=EcologySim.new()
	sim.setup([region],species, {})
	var q:=sim.spawn_instance(sim.find_species("青甲龟"),region.id,100)
	var k:=sim.spawn_instance(sim.find_species("熔岩龟王"),region.id,200)
	var w:=sim.spawn_instance(sim.find_species("山猪"),region.id,30)
	var g:=sim.spawn_instance(sim.find_species("山羊"),region.id,30)
	sim.spawn_instance(sim.find_species("青甲龟"),region.id,100) # Valid save contains a surviving population.
	sim.report_guardian_phase(k.id,2)
	sim.report_killed(q.id)
	sim.report_killed(k.id)
	sim.report_killed(w.id)
	sim.report_killed(g.id)
	var data: Dictionary=JSON.parse_string(JSON.stringify(sim.to_dict()))
	var restored:=EcologySim.new()
	var ok:=restored.restore_from_dict([region],species,data)
	WorldSim.sim=restored
	var actors: Array[MonsterBase]=[]
	for id in [q.id,k.id,w.id,g.id]:
		var inst: MonsterInstance = restored.instances.get(id)
		if inst==null or inst.is_alive:
			print("FAIL dead instance JSON");get_tree().quit(1);return
		var a: MonsterBase=(BOSS if id==k.id else (WILD if id in [w.id,g.id] else BOAR)).instantiate()
		add_child(a)
		a.set_physics_process(false)
		a.setup(inst)
		a.on_sim_death()
		a.position=Vector2(330 if id==q.id else (570 if id==w.id else (950 if id==g.id else 800)),300)
		actors.append(a)
		ok=ok and inst.corpse_ticks==sim.instances[id].corpse_ticks
		if id==k.id: ok=ok and inst.guardian_phase==2
	for i in 40:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	for a in actors:
		var r:=a.get_node("LavaKingRig" if a is Guardian else (("MountainGoatRig" if a.inst.species.species_name=="山羊" else "WildBoarRig") if a is Goblin else "QingjiaRig"))
		var valid: bool = r._displayed and r.pose_name==&"die" and r.pose_fraction>=0.999 and r.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED
		ok=ok and valid and a.state==MonsterBase.S_CORPSE and a.collision_layer==0 and a.collision_mask==0
		print("RESTORED ",a.inst.species.species_name," terminal=",valid," ticks=",a.inst.corpse_ticks)
	print("=== ENEMY RIG CORPSE JSON ", "PASS" if ok else "FAIL"," ===")
	get_tree().quit(int(not ok))
