## Native rendering, real seeded population and ordinary touch input. Local
## placement near the den only; not a blind route from camp or phone test.
extends Node
const MAIN := preload("res://scenes/main/main.tscn")
const RIG := preload("res://scripts/main/hd2d/rig/enemy_rig.gd")
var world: Node
var hero: Player
var animal: MonsterBase
var rig: Node
var out := ""
var checks := 0
var fails := 0
var gaps := 0
var max_active := 0
var fled := false
var hostile := false
var min_hp := INF
var observation := ""

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
	_run.call_deferred()

func check(ok: bool, label: String) -> bool:
	checks += 1
	fails += int(not ok)
	print("PASS " if ok else "FAIL ", label)
	return ok

func frame() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	max_active = maxi(max_active, RIG.active_count)
	if is_instance_valid(hero): min_hp = minf(min_hp, hero.current_hp)
	if not is_instance_valid(animal) or not is_instance_valid(rig): return
	var live: bool = rig._displayed
	if live == (animal.visual.self_modulate.a > 0.0): gaps += 1
	if animal.state in [MonsterBase.S_ATTACK, MonsterBase.S_CHASE]: hostile = true
	if live and animal.state == MonsterBase.S_FLEE and rig.pose_name == &"walk" and animal.velocity.length() > 5.0:
		fled = true

func snap(tag: String) -> void:
	if not out.is_empty(): get_viewport().get_texture().get_image().save_png(out.path_join(tag+".png"))
	if is_instance_valid(rig) and rig._displayed:
		var image: Image = rig.viewport.get_texture().get_image()
		var rect := image.get_used_rect()
		var web: Vector2 = Vector2(rect.size) * rig.output.scale
		print("MASK ",tag," ",rect," world extent=",web," collider=",animal.get_node("CollisionShape2D").shape.get_rect().size," anchor=",animal.position," foot=",rig.output.global_position)
		check(rect.size.x>=15 and rect.size.y>=15 and rect.position.x>=2 and rect.position.y>=2 and rect.end.x<=94 and rect.end.y<=94,"nonempty uncropped "+tag)
		if not out.is_empty(): image.save_png(out.path_join(tag+"-rig.png"))

func dry_segment(a: Vector2,b: Vector2) -> bool:
	var n := maxi(1,ceili(a.distance_to(b)/8.0))
	for i in n+1:
		var p := a.lerp(b,float(i)/n)
		if ObstacleField.blocks(p,22.0) or ObstacleField.liquid_kind_at(p)!="": return false
	return true

func _run() -> void:
	if DisplayServer.get_name()=="headless": get_tree().quit(2);return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.world_seed=BiomeMap.DEFAULT_SEED
	seed(20261231)
	GameState.settings["live_hero_rig"]=true
	world=MAIN.instantiate();add_child(world)
	hero=world.get_node("Player")
	await get_tree().physics_frame
	var den:=world.get_node_or_null("WildDenOverlook")
	if not check(den!=null,"real den exists"):_finish();return
	var start:=Vector2.INF
	var original:MonsterInstance
	var best:=INF
	for inst:MonsterInstance in world._sim.instances.values():
		if not inst.is_alive or inst.species.species_name!="山猪" or inst.region_id!=den._region_id:continue
		for angle in 16:
			var p:=inst.spawn_pos+Vector2.from_angle(angle*TAU/16.0)*240.0
			var score:=p.distance_to(den.position)
			if score<best and dry_segment(p,inst.spawn_pos):
				start=p;original=inst;best=score
	if not check(original!=null,"original living wild boar near den with dry approach"):_finish();return
	print("NATURAL id=",original.id," born=",original.spawn_pos," den=",den._den_position," local_start=",start)
	var spawn_before:=original.spawn_pos
	world._sim.instance_died.connect(func(inst:MonsterInstance,cause:String):
		if inst.id==original.id:print("ORIGINAL DEATH cause=",cause," at frame=",Engine.get_physics_frames()))
	hero.teleport_to(start)
	hero._protect_timer=0.0
	var hp0:=hero.current_hp
	for i in 480:
		await frame()
		animal=world._nodes.get(original.id)
		if is_instance_valid(animal):
			rig=animal.get_node_or_null("WildBoarRig")
			if rig!=null and rig._displayed and original.is_alive:break
	if not check(is_instance_valid(animal) and is_instance_valid(rig) and rig._displayed and original.is_alive,"natural instance streams into actual 3D display"):_finish();return
	check(animal is Goblin and animal.inst==original and original.species.ambient and original.spawn_pos==spawn_before,"exact original passive species, not charge archetype")
	var collision:Vector2=animal.get_node("CollisionShape2D").shape.get_rect().size
	var old_geom:=MonsterBase._frames_geometry(animal.visual.sprite_frames)
	print("OLD GEOMETRY ",old_geom," scale=",animal.visual.scale," old shadow=",rig._old_shadow_pos)
	snap("01-natural")
	# This local start is at the actual optional overlook. Read it using
	# ordinary contextual touch, independently of the animal encounter.
	EventBus.exploration_read_requested.connect(func(t:String): observation=t)
	var ctx:=hero._current_context()
	print("OBSERVE_CONTEXT ",ctx)
	if ctx.get("available",false):
		TouchInput.queue_interact(str(ctx.target_id))
		for i in 4:await frame()
	check(observation.contains("山猪") and GameState.tracked_quest_id.is_empty(),"optional truthful den observation without quest")
	var hud:=world.get_node("HUD")
	check(hud._toast_is_reading and hud.toast_label.text==observation and hud.toast_label.get_global_rect().end.x<hud.get_node("Root").get_global_rect().get_center().x,"actual den reading in side lane")
	snap("01b-reading")
	var approach:=animal.global_position
	for i in 150:
		var delta:=animal.global_position-hero.global_position
		if fled and delta.length()<230.0:break
		if delta.length()<72.0 or not original.is_alive:break
		TouchInput.joystick_active=true;TouchInput.move_vector=delta.normalized()
		await frame()
		if fled and delta.length()<230.0:break
	TouchInput.reset()
	print("NATURAL FINAL alive=",original.is_alive," fled=",fled," hostile=",hostile," state=",animal.state," velocity=",animal.velocity," distance=",animal.global_position.distance_to(hero.global_position)," HP=",hero.current_hp)
	check(fled and not hostile and hero.current_hp==hp0,"normal approach triggers original flee, not an invented attack")
	check(original.spawn_pos==spawn_before and (not original.is_alive or animal.get_node("CollisionShape2D").shape.get_rect().size==collision),"no mutation to natural spawn or live collision")
	check(animal._shadow.global_position.distance_to(rig.output.global_position)<1.5,"real model root and shadow agree")
	snap("02-flee")
	# Separate authority fixture: the same naturally streamed instance receives
	# real damage via production API, not part of the peaceful observation.
	WorldSim.set_process(false)
	# The following isolated fixture loads the whole target camera before
	# presenting the animal in the final screenshot. Do not confuse this
	# with the earlier natural encounter or cold-load timing.
	var streamer:=world.get_node("ChunkStreamer") as ChunkStreamer
	streamer.warmup()
	var loaded:=false
	for i in 360:
		await frame()
		var inv:=get_viewport().canvas_transform.affine_inverse()
		var rect:=get_viewport().get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*rect.position,inv*rect.end-inv*rect.position)):
			loaded=true
			break
	check(loaded,"isolated live fixture has a fully drawn camera")
	if not original.is_alive:
		# Natural predation is allowed; isolate a new authority fixture rather
		# than resurrecting or altering the observation individual.
		var at:=hero.global_position+Vector2(90,0)
		at=ObstacleField.nudge_free(at,24.0)
		var sim:EcologySim=world._sim
		original=sim.spawn_instance(sim.find_species("山猪"),sim.region_of_point(at).id,20,0,1.0,false,at)
		world._spawn_monster_node(original)
		animal=world._nodes.get(original.id)
		rig=animal.get_node("WildBoarRig")
		for i in 90:
			await frame()
			if rig._displayed:break
		check(rig._displayed,"separate authority fixture admitted")
	if is_instance_valid(rig) and rig._displayed and original.is_alive:
		snap("02b-full-live")
	var hp:=animal.current_hp
	animal.take_damage(1.0,hero.global_position,false)
	for i in 4:await frame()
	check(animal.current_hp<hp and is_equal_approx(original.hp_mirror,animal.current_hp),"real hit updates authoritative health")
	check(rig.pose_name==&"hurt" and rig.pose_fraction>0.0 and rig.pose_fraction<1.0,"real hit starts original skeletal hurt pose")
	snap("03-hit")
	animal.take_damage(animal.current_hp+10000.0,hero.global_position,true,1.0,false,hero)
	for i in 160:
		await frame()
		if rig.pose_name==&"die" and rig.pose_fraction>=0.99:break
	check(not original.is_alive and animal.state==MonsterBase.S_CORPSE and rig.pose_name==&"die" and rig.pose_fraction>=0.99,"real death and terminal pose")
	check(animal.collision_layer==0 and animal.collision_mask==0,"original corpse collision semantics")
	snap("04-corpse")
	GameState.settings["live_hero_rig"]=false
	for i in 60:
		await frame()
		if not rig._has_slot:break
	check(not rig._has_slot and animal.visual.self_modulate.a>0.0 and animal._shadow.position==rig._old_shadow_pos,"fallback restores legacy sprite and shadow")
	snap("05-fallback")
	GameState.settings["live_hero_rig"]=true
	for i in 120:
		await frame()
		if rig._displayed:break
	# Equal priority live actors can use all four slots before the corpse; if
	# so full-slot fallback is correct rather than stealing a living slot.
	check(not rig._displayed or (rig.pose_name==&"die" and rig.pose_fraction>=0.99),"re-enable never replays a corpse")
	check(gaps==0 and max_active<=4,"exclusive display and global cap")
	print("NORMAL observation hero HP start/min/end=",hp0,"/",min_hp,"/",hero.current_hp," slots=",max_active," gaps=",gaps)
	_finish()

func _finish():
	TouchInput.reset()
	print("=== WILD BOAR RIG VISUAL ","PASS" if fails==0 else "FAIL"," (",checks," checks) ===")
	get_tree().quit(int(fails!=0))
