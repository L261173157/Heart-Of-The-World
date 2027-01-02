## Real world/nest/player/context APIs; isolated local positioning fixture,
## not a natural route or phone acceptance.
extends Node
var checks:=0
var fails:=0
var reads:Array[String]=[]
var seed_id:=BiomeMap.DEFAULT_SEED
var out:=""
func _ready():
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):seed_id=int(a.trim_prefix("--seed="))
		if a.begins_with("--out="):out=a.trim_prefix("--out=")
	_run.call_deferred()
func check(ok:bool,msg:String):
	checks+=1;fails+=int(not ok)
	print("PASS " if ok else "FAIL ",msg)
func _run():
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.world_seed=seed_id
	var world:=preload("res://scenes/main/main.tscn").instantiate()
	add_child(world)
	await get_tree().physics_frame
	WorldSim.set_process(false)
	var sim:EcologySim=world._sim
	var player:Player=world.get_node("Player")
	var chosen:=""
	var at:=Vector2.INF
	var region_id:=""
	var best:=INF
	for key:String in sim.nests:
		if not key.ends_with("|山羊") or not sim.nests[key].get("active",false):continue
		var pos:Vector2=world._nest_pos_of(key)
		for angle in 8:
			var p:=pos+Vector2.from_angle(angle*TAU/8.0)*64.0
			if ObstacleField.blocks(p,22.0) or ObstacleField.liquid_kind_at(p)!="":continue
			var clear:=true
			for i in 9:
				if ObstacleField.blocks(p.lerp(pos,float(i)/8.0),8.0):clear=false;break
			if not clear:continue
			var d:=p.distance_to(WorldConfig.spawn_pos())
			if d<best:best=d;at=p;chosen=key;region_id=key.trim_suffix("|山羊")
	if chosen.is_empty():check(false,"real active accessible goat bedding");_finish();return
	world._create_nest_node(chosen,region_id,"山羊")
	var nest:NestNode=world._nest_nodes.get(chosen)
	if not is_instance_valid(nest):check(false,"real bedding node");_finish();return
	EventBus.exploration_read_requested.connect(func(t:String):reads.append(t))
	nest.observe()
	check(reads.is_empty(),"cannot read from camp remotely")
	player.teleport_to(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if DisplayServer.get_name()!="headless" and not out.is_empty():
		var streamer:ChunkStreamer=world.get_node("ChunkStreamer")
		streamer.warmup()
		for i in 480:
			await get_tree().process_frame
			var inv:=get_viewport().canvas_transform.affine_inverse()
			var r:=get_viewport().get_visible_rect()
			if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)):break
	var ctx:=player._current_context()
	print("BED ",chosen," context=",ctx," pos=",at)
	check(ctx.get("target_title","")=="山羊卧床" and ctx.get("label","")=="观察","actual nearby context")
	# Direct call and context both reject unsafe/blocked reads.
	get_tree().paused=true
	nest.observe()
	check(reads.is_empty() and not player._current_context().get("available",false),"pause blocks context and direct observe")
	get_tree().paused=false
	GameState._load_incomplete=true
	nest.observe()
	check(reads.is_empty() and player._current_context().get("target_title","")!="山羊卧床","incomplete load blocks observation")
	GameState._load_incomplete=false
	var wall:=StaticBody2D.new()
	wall.collision_layer=1
	wall.position=player.global_position.lerp(nest.global_position,0.5)
	var shape:=CollisionShape2D.new()
	var circle:=CircleShape2D.new();circle.radius=15.0
	shape.shape=circle;wall.add_child(shape);world.add_child(wall)
	await get_tree().physics_frame;await get_tree().physics_frame
	nest.observe()
	check(reads.is_empty() and player._current_context().get("target_title","")!="山羊卧床","actual wall blocks context and direct observe")
	wall.queue_free();await get_tree().physics_frame;await get_tree().physics_frame
	var gold:=GameState.gold
	TouchInput.queue_interact(str(ctx.get("target_id","")))
	for i in 4:await get_tree().physics_frame
	check(reads.size()==1 and reads[0].contains("附近未必就有山羊"),"truthful optional reading through locked context")
	check(GameState.gold==gold and GameState.tracked_quest_id.is_empty(),"no gold or task change")
	if DisplayServer.get_name()!="headless" and not out.is_empty():
		await RenderingServer.frame_post_draw
		var hud:=world.get_node("HUD")
		check(hud._toast_is_reading and hud.toast_label.text==reads[0],"actual reading visible in HUD")
		get_viewport().get_texture().get_image().save_png(out.path_join("bedding-reading.png"))
	for i in NestNode.NEST_HP:nest.take_damage(1.0)
	player._try_interact(str(ctx.get("target_id","")))
	check(reads.size()==1 and not sim.nests[chosen].get("active",true),"destroyed context cannot read")
	await get_tree().process_frame
	for i in EcologySim.NEST_REBUILD_TICKS:sim._process_nests()
	await get_tree().process_frame
	await get_tree().physics_frame
	check(sim.nests[chosen].get("active",false),"original breeding recovery")
	var new_ctx:=player._current_context()
	check(new_ctx.get("target_title","")=="山羊卧床" and new_ctx.get("target_id","")!=ctx.get("target_id",""),"rebuilt node gets new interaction identity")
	player._try_interact(str(ctx.get("target_id","")))
	check(reads.size()==1,"stale tap cannot retarget rebuilt bedding")
	player._try_interact(str(new_ctx.get("target_id","")))
	check(reads.size()==2,"rebuilt bedding can be read")
	_finish()
func _finish():
	print("=== GOAT BEDDING OBSERVATION ", "PASS" if fails==0 else "FAIL"," (",checks," checks) seed=",seed_id," ===")
	get_tree().quit(int(fails>0))
