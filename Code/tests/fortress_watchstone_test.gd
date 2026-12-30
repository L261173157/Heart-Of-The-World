extends Node
const MAIN:=preload("res://scenes/main/main.tscn")
var checks:=0
var fails:=0
func _ready():_run.call_deferred()
func check(ok:bool,label:String):
	checks+=1;fails+=int(not ok)
	if not ok:print("FAIL ",label)
func _run():
	GameState.save_enabled=false
	GameState.reset_all()
	var sd:=BiomeMap.DEFAULT_SEED
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):sd=int(arg.trim_prefix("--seed="))
	GameState.world_seed=sd
	var world:=MAIN.instantiate()
	add_child(world)
	await get_tree().physics_frame
	var mark:=get_tree().get_first_node_in_group("fortress_watchstone") as Node2D
	check(mark!=null,"optional watchstone in this seed")
	if mark==null:
		print("=== WATCHSTONE FAIL (",checks," checks) ===");get_tree().quit(1);return
	check(mark.retreat.is_finite() and mark.viewpoint.is_finite(),"actual retreat and near-side observation nodes")
	check(mark.position.distance_to(mark._site_center)>=380.0,"mark outside immediate anchor vicinity")
	check(mark.trail[0]==mark.retreat and mark.trail[-1]==mark.viewpoint and mark.trail.has(mark.position),"trace connects both ends and the stone")
	for i in range(1,mark.trail.size()):
		for j in range(5):
			var p:Vector2=mark.trail[i-1].lerp(mark.trail[i],float(j)/4.0)
			check(not ObstacleField.blocks(p,16.0) and ObstacleField.liquid_kind_at(p)=="","existing dry clearance")
	for item:Dictionary in CampaignLayout.objects()+OutpostLayout.objects()+LandmarkRegistry.landmarks():
		var at:Vector2=item.get("position",item.get("pos",Vector2.INF))
		check(at.distance_to(mark.position)>=112.0,"no stolen context")
	var inst:MonsterInstance
	for actor:MonsterInstance in world._sim.instances.values():
		if actor.is_alive and actor.species.species_name=="熔岩龟王":inst=actor;break
	var old_campaign:=GameState.campaign_quest.duplicate(true)
	var old_outpost:=GameState.outpost_quest.duplicate(true)
	var old_gold:=GameState.gold
	var second:=preload("res://scripts/main/fortress_watchstone.gd").new()
	var second_ok:bool=second.setup(world._sim)
	var observed:String=second.observation_text()
	second.free()
	check(second_ok and GameState.campaign_quest==old_campaign and GameState.outpost_quest==old_outpost and GameState.gold==old_gold,"optional setup/read does not create quest or reward")
	check(inst!=null and mark.current_status()=="alive" and observed.contains("仍在"),"real live boss status")
	if inst!=null:
		# Separate isolated contract: authority death updates the observation,
		# not the other way around. No spawn, grant, or write to a real save.
		world._sim.report_killed(inst.id,inst.spawn_pos)
		check(mark.current_status()=="absent" and mark.observation_text().contains("仍可能复生"),"truthful after authoritative death")
	print("WATCHSTONE seed=",sd," point=",mark.position," retreat=",mark.retreat," view=",mark.viewpoint," steps=",mark.trail.size())
	print("=== WATCHSTONE ","PASS" if fails==0 else "FAIL"," (",checks," checks) ===")
	get_tree().quit(int(fails>0))
