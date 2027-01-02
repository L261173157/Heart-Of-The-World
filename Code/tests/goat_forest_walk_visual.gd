## Local forest exploration route; a single initial placement prepares the
## forest segment of an ordinary play session. Then only production movement
## and touch interaction, no changing enemies, ecology, protection or HP.
extends Node
var checks:=0
var fails:=0
var world:Node
var hero:Player
var out:=""
var seed_id:=BiomeMap.DEFAULT_SEED
var reads:Array[String]=[]
var distance:=0.0
var min_hp:=INF
var goat_seen:=false
var goat_fled:=false
var goat_ids:Dictionary={}
var chosen:=""
var bed_pos:=Vector2.INF
var original:MonsterInstance
func _ready():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):seed_id=int(a.trim_prefix("--seed="))
		if a.begins_with("--out="):out=a.trim_prefix("--out=")
	_run.call_deferred()
func check(ok:bool,msg:String)->bool:
	checks+=1;fails+=int(not ok);print("PASS " if ok else "FAIL ",msg);return ok
func dry(a:Vector2,b:Vector2)->bool:
	var n:=maxi(1,ceili(a.distance_to(b)/12.0))
	for i in n+1:
		var p:=a.lerp(b,float(i)/n)
		if ObstacleField.blocks(p,22.0) or ObstacleField.liquid_kind_at(p)!="":return false
	return true
func step():
	var previous:=hero.global_position
	await get_tree().physics_frame
	await get_tree().process_frame
	distance+=hero.global_position.distance_to(previous)
	min_hp=minf(min_hp,hero.current_hp)
	for id in goat_ids.keys():
		var a:MonsterBase=world._nodes.get(id)
		if not is_instance_valid(a) or not a.inst.is_alive:continue
		var screen:=get_viewport().canvas_transform*a.global_position
		if DisplayServer.get_name()=="headless" or get_viewport().get_visible_rect().has_point(screen):
			if a.global_position.distance_to(hero.global_position)<440.0:
				goat_seen=true
				if a.state==MonsterBase.S_FLEE:goat_fled=true
func walk(goal:Vector2)->bool:
	for i in 480:
		var delta:=goal-hero.global_position
		if delta.length()<14.0:TouchInput.reset();return true
		if hero._is_dead:break
		TouchInput.joystick_active=true;TouchInput.move_vector=delta.normalized()
		await step()
	TouchInput.reset();return false
func snap(name:String):
	if DisplayServer.get_name()!="headless" and not out.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(name+".png"))
func _run():
	GameState.save_enabled=false;GameState.reset_all();GameState.world_seed=seed_id
	seed(20270102)
	GameState.settings["live_hero_rig"]=true
	world=preload("res://scenes/main/main.tscn").instantiate();add_child(world)
	hero=world.get_node("Player");await get_tree().physics_frame
	var sim:EcologySim=world._sim
	var best:=INF
	var start:=Vector2.INF
	var read_at:=Vector2.INF
	var exit_at:=Vector2.INF
	# Find a nearby true bed and resident with two clear approaches; no test
	# creates a new path, animal, nest or map marker.
	for inst:MonsterInstance in sim.instances.values():
		if inst.species.species_name!="山羊" or not inst.is_alive:continue
		var key:=inst.region_id+"|山羊"
		if not sim.nests.get(key,{}).get("active",false):continue
		var bed:Vector2=world._nest_pos_of(key)
		if bed.distance_to(WorldConfig.spawn_pos())>=best or inst.spawn_pos.distance_to(bed)>420.0:continue
		for a in 16:
			var dir:=Vector2.from_angle(a*TAU/16.0)
			var near:=bed+dir*60.0
			if not dry(near,bed):continue
			var from:=bed+dir*306.0
			if not dry(from,near) or BiomeMap.terrain_at(from)!="forest":continue
			# After reading, one can leave toward another open direction, not
			# forced to retrace a single mandated path.
			for b in [2,-2,4,-4,6,-6,8]:
				var to:=bed+dir.rotated(b*TAU/16.0)*238.0
				if not dry(near,to) or to.distance_to(from)<170.0:continue
				if to.distance_to(inst.spawn_pos)>350.0:continue
				best=bed.distance_to(WorldConfig.spawn_pos());start=from;read_at=near;exit_at=to
				bed_pos=bed;chosen=key;original=inst
				break
			if chosen==key:break
	if not check(original!=null and start.is_finite(),"real forest resident and bedding on two walkable approaches"):_finish();return
	for inst:MonsterInstance in sim.instances.values():
		if inst.region_id==original.region_id and inst.species.species_name=="山羊" and inst.is_alive:goat_ids[inst.id]=inst.spawn_pos
	print("ROUTE ",chosen," original=",original.id," start=",start," bed=",bed_pos," leave=",exit_at)
	EventBus.exploration_read_requested.connect(func(t:String):reads.append(t))
	hero.teleport_to(start)
	hero._protect_timer=0.0
	var hp0:=hero.current_hp
	var streamer:ChunkStreamer=world.get_node("ChunkStreamer")
	streamer.warmup()
	for i in 180:
		await step()
		var inv:=get_viewport().canvas_transform.affine_inverse()
		var r:=get_viewport().get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)) and world._nest_nodes.has(chosen):break
	check(world._nest_nodes.has(chosen) and hero.global_position.distance_to(bed_pos)>96.0 and hero._current_context().get("target_title","")!="山羊卧床","natural streamed bed seen before entering interaction range")
	await snap("01-discover")
	if not check(await walk(read_at),"walk to bedding using normal joystick"):_finish();return
	var ctx:=hero._current_context()
	check(ctx.get("target_title","")=="山羊卧床","actual contextual approach")
	TouchInput.queue_interact(str(ctx.get("target_id","")))
	for i in 5:await step()
	check(reads.size()==1 and reads[0].contains("附近未必就有山羊"),"actual touch reads truthful bedding")
	await snap("02-read")
	var walked:=await walk(exit_at)
	check(walked and hero.global_position.distance_to(bed_pos)>96.0,"choose different walkable route away from bedding")
	# Natural encounter without chasing or forcing an animal into the scene.
	for i in 20:await step()
	check(goat_seen,"real same-region free-living goat encountered during walk")
	check(hero._current_context().get("target_title","")!="山羊卧床" and GameState.tracked_quest_id.is_empty() and sim.nests.get(chosen,{}).get("active",false),"leave freely without quest or nest mutation")
	check(not hero._is_dead and hero._protect_timer<=0.0,"normal unprotected survival")
	await snap("03-leave")
	print("WALKED ",distance," hp_start=",hp0," hp_min=",min_hp," hp_end=",hero.current_hp," goat_seen=",goat_seen," flee=",goat_fled)
	_finish()
func _finish():
	TouchInput.reset()
	print("=== GOAT FOREST WALK ","PASS" if fails==0 else "FAIL"," (",checks," checks) seed=",seed_id," ===")
	get_tree().quit(int(fails>0))
