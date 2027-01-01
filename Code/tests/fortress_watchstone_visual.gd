## Normal-save local survival walkthrough. One initial placement used only
## to prepare a save near the fortress; subsequent movement is true input.
## No protection, strength/HP changes, enemy moves or ecology pause.
extends Node
const MAIN:=preload("res://scenes/main/main.tscn")
var world:Node
var hero:Player
var mark:Node2D
var boss_id:=-1
var checks:=0
var fails:=0
var out:=""
var minimum_hp:=INF
var warning_seen:=false
var warning_readable:=false
var saw_live:=false
var saw_release:=false
var prior_live:=false
var gaps:=0
var read_text:=""
var died:=false

func _ready():_run.call_deferred()
func check(ok:bool,label:String):
	checks+=1;fails+=int(not ok)
	print("PASS " if ok else "FAIL ",label)

func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_instance_valid(hero):return
	minimum_hp=minf(minimum_hp,hero.current_hp)
	died=died or hero._is_dead
	var hr:=hero.get_node_or_null("LiveHeroRig")
	if hr!=null and hr.ready_to_render and hr._output_visible==(hero.visual.self_modulate.a>0.0):gaps+=1
	if boss_id<0:return
	var boss:MonsterBase=world._nodes.get(boss_id)
	var live:=false
	if is_instance_valid(boss):
		var rig:=boss.get_node_or_null("LavaKingRig")
		if rig!=null:
			live=rig._displayed
			if live==(boss.visual.self_modulate.a>0.0):gaps+=1
		if boss.state==Guardian.S_WINDUP and boss._ring.visible and live:
			if not warning_seen:
				warning_seen=true
				var hud:=world.get_node("HUD")
				var root:Control=hud.get_node("Root")
				var boss_rect:Rect2=hud._boss_layer.get_global_rect()
				var warning_pos:Vector2=get_viewport().canvas_transform*boss._ring.global_position
				warning_readable=hud._boss_layer.visible and boss_rect.size.x<=320 and boss_rect.size.y<=48 and not boss_rect.grow(6).has_point(warning_pos) and (hud.toast_label.modulate.a<=0.01 or not hud.toast_label.get_global_rect().grow(2).has_point(warning_pos))
				print("WARNING boss_pos=",boss.global_position," player=",hero.global_position," radius=",boss._move_radius," HUD=",boss_rect," ring_screen=",warning_pos," readable=",warning_readable)
				_snap("03-first-warning")
	if live:saw_live=true
	if prior_live and not live:saw_release=true
	prior_live=live

func _snap(tag:String):
	if not out.is_empty():get_viewport().get_texture().get_image().save_png(out.path_join(tag+".png"))

func _path_between(path:PackedVector2Array,start:int,end:int)->PackedVector2Array:
	var simple:=PackedVector2Array([path[start]])
	for i in range(start+1,end):
		if (path[i]-path[i-1]).normalized().distance_to((path[i+1]-path[i]).normalized())>0.025:simple.append(path[i])
	if end>start:simple.append(path[end])
	return simple

func _walk(goal:Vector2, stop_on_warning:=false)->bool:
	print("WALK ",hero.global_position," -> ",goal)
	for i in 360:
		if died:break
		if stop_on_warning and warning_seen:
			TouchInput.reset();return true
		var delta:=goal-hero.global_position
		if delta.length()<14.0:
			TouchInput.reset();return true
		TouchInput.joystick_active=true
		TouchInput.move_vector=delta.normalized()
		await _frame()
		if i%90==89:print(" step=",i+1," distance=",hero.global_position.distance_to(goal)," hp=",hero.current_hp)
	TouchInput.reset();return false

func _loaded()->bool:
	var streamer:=world.get_node("ChunkStreamer") as ChunkStreamer
	# Normal scene streaming. No warmup/preload call.
	for i in 480:
		await _frame()
		var vp:=get_viewport()
		var inv:=vp.canvas_transform.affine_inverse()
		var r:=vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*r.position,inv*r.end-inv*r.position)):return true
	return false

func _run():
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):out=arg.trim_prefix("--out=")
	GameState.SAVE_PATH="user://watchstone_normal_route.json"
	GameState.save_enabled=false
	GameState.reset_all();GameState.world_seed=BiomeMap.DEFAULT_SEED
	GameState.settings["live_hero_rig"]=true
	GameState.settings["screen_shake"]=false
	world=MAIN.instantiate();add_child(world)
	hero=world.get_node("Player")
	await get_tree().physics_frame
	mark=get_tree().get_first_node_in_group("fortress_watchstone") as Node2D
	if mark==null:check(false,"watchstone exists");_finish();return
	# Prepare a valid ordinary save at the distant end. The location fixture
	# is disclosed; from the saved game onward never position the player.
	var start:Vector2=mark.retreat
	hero.teleport_to(start)
	GameState.save_enabled=true
	var saved:=GameState.save_now()
	check(saved,"normal save writes")
	world.queue_free();await get_tree().process_frame;await get_tree().physics_frame
	hero=null;mark=null
	GameState._load()
	check(not GameState._load_incomplete,"normal save reloads")
	world=MAIN.instantiate();add_child(world)
	hero=world.get_node("Player")
	await get_tree().physics_frame
	mark=get_tree().get_first_node_in_group("fortress_watchstone") as Node2D
	if mark==null:check(false,"restored watchstone");_finish();return
	check(hero.global_position.distance_to(start)<4.0 and hero._protect_timer<=0.0,"saved spawn and no protection")
	var hp0:=hero.current_hp
	print("NORMAL_SAVE hp=",hp0," max=",hero.stats.max_hp()," level=",hero.stats.level," strength=",hero.stats.strength," protect=",hero._protect_timer)
	check(await _loaded(),"normal loaded camera")
	for inst:MonsterInstance in world._sim.instances.values():
		if inst.is_alive and inst.species.species_name=="熔岩龟王":boss_id=inst.id;break
	check(boss_id>0,"original live boss restored")
	_snap("01-resumed")
	var path:PackedVector2Array=mark.trail
	var index:=path.find(mark.position)
	if index<=0:check(false,"real trace");_finish();return
	var approach:=_path_between(path,0,index)
	var first:=true
	for i in range(1,approach.size()):
		first=(await _walk(approach[i])) and first
		if not first:break
	check(first and not died,"survive walking to the optional stone")
	_snap("02-watchstone")
	var ctx:Dictionary=hero._current_context()
	EventBus.exploration_read_requested.connect(func(t:String):read_text=t)
	if ctx.get("available",false):
		TouchInput.queue_interact(str(ctx.target_id))
		for i in 5:await _frame()
	print("CONTEXT ",ctx," text=",read_text)
	check(read_text.contains("龟王") and read_text.contains("碎石"),"normal contextual interaction gives truthful retreat information")
	var hud:=world.get_node("HUD")
	check(hud._toast_is_reading and hud.toast_label.text==read_text and hud.toast_label.get_global_rect().end.x<hud.get_node("Root").get_global_rect().get_center().x,"actual stone reading in side lane")
	_snap("02b-reading")
	var near:=_path_between(path,index,path.size()-1)
	var reached:=true
	for i in range(1,near.size()):
		reached=(await _walk(near[i],true)) and reached
		if warning_seen or not reached:break
	_snap("03-near-side")
	check(not died and reached and saw_live,"near-side observation with live Boss")
	# Optional further cautious approach beyond the observation point,
	# stopping immediately on a real windup. A player may equally choose
	# the peaceful retreat from the earlier vantage.
	if reached and not warning_seen:
		for dist in [48.0,96.0,128.0]:
			var at:Vector2=mark.viewpoint+Vector2(0,-dist)
			if ObstacleField.blocks(at,16.0) or ObstacleField.liquid_kind_at(at)!="":break
			if not await _walk(at,true):break
			if warning_seen or died:break
			for i in 24:
				await _frame()
				if warning_seen or died:break
			if warning_seen or died:break
	check(warning_seen and warning_readable,"real warning readable outside compact HUD")
	# Retreat to the actual ground trace, using normal movement and a legal
	# dash if warned; no shield/protection timer edits.
	var far:=_path_between(path,0,path.size()-1)
	var nearest:=0
	var best:=INF
	for i in far.size():
		var d:=hero.global_position.distance_to(far[i])
		if d<best:best=d;nearest=i
	if warning_seen:
		TouchInput.joystick_active=true
		TouchInput.move_vector=(far[nearest]-hero.global_position).normalized()
		if TouchInput.move_vector.length()<0.1:TouchInput.move_vector=Vector2.DOWN
		TouchInput.queue_dash()
		for i in 8:await _frame()
	var back:=true
	for i in range(nearest,-1,-1):
		back=(await _walk(far[i])) and back
		if not back:break
	for i in 30:await _frame()
	var b:MonsterBase=world._nodes.get(boss_id)
	var separation:float=hero.global_position.distance_to(b.global_position) if is_instance_valid(b) else INF
	print("RETREAT separation=",separation," visual_slot_released=",saw_release," hp=",hero.current_hp)
	check(back and not died and separation>320.0,"survive retreat beyond anchor detection vicinity")
	_snap("04-retreat")
	saw_live=false
	var returned:=true
	for i in range(1,approach.size()):
		returned=(await _walk(approach[i])) and returned
		if not returned:break
	for i in range(1,near.size()):
		if saw_live:break
		returned=(await _walk(near[i])) and returned
		if not returned:break
	check(returned and not died and saw_live and world._sim.instances.get(boss_id).is_alive,"actual return toward same live boss, not through the body")
	check(gaps==0,"no old/new blank or overlap")
	_snap("05-return")
	print("SURVIVAL hp_start=",hp0," min_hp=",minimum_hp," hp_end=",hero.current_hp," died=",died," warning=",warning_seen," release=",saw_release)
	_finish()

func _finish():
	TouchInput.reset()
	print("=== WATCHSTONE SURVIVAL ","PASS" if fails==0 else "FAIL"," (",checks," checks) ===")
	get_tree().quit(int(fails>0))
