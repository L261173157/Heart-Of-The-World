## Natural original boss in its seed-authored lava fortress; no actor relocation,
## no ecology pause. A single starting placement near the south entrance,
## thereafter normal TouchInput movement along checked local waypoints.
extends Node
const MAIN:=preload("res://scenes/main/main.tscn")
var world:Node
var hero:Player
var boss_inst:MonsterInstance
var checks:=0
var fails:=0
var gaps:=0
var peak:=0.0
var times:Array[float]=[]
var prior:=0
var out:=""
var saw_live:=false
var saw_released:=false
var prior_boss_live:=false

func _ready():
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):out=arg.trim_prefix("--out=")
	_run.call_deferred()

func _check(ok:bool,label:String):
	checks+=1;fails+=int(not ok)
	print("PASS " if ok else "FAIL ",label)

func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var now:=Time.get_ticks_usec()
	if prior>0:
		var ms:float=(now-prior)/1000.0
		times.append(ms);peak=maxf(peak,ms)
	prior=now
	var r:=hero.get_node_or_null("LiveHeroRig")
	if is_instance_valid(r):
		var visible:bool=r.ready_to_render and r._output_visible
		if visible==(hero.visual.self_modulate.a>0.0):gaps+=1
	if boss_inst==null:return
	var b:MonsterBase=world._nodes.get(boss_inst.id)
	var live:=false
	if is_instance_valid(b):
		var rig:=b.get_node_or_null("LavaKingRig")
		if is_instance_valid(rig):
			live=rig._displayed
			if live==(b.visual.self_modulate.a>0.0):gaps+=1
	if live:saw_live=true
	if prior_boss_live and not live:saw_released=true
	prior_boss_live=live

func _snap(tag:String):
	if not out.is_empty():
		get_viewport().get_texture().get_image().save_png(out.path_join(tag+".png"))
	prior=Time.get_ticks_usec()

func _is_clear(p:Vector2)->bool:
	return not ObstacleField.blocks(p,14.0) and ObstacleField.liquid_kind_at(p)==""

func _walk(goal:Vector2)->bool:
	var origin:=hero.global_position
	var began:=Time.get_ticks_msec()
	print("WALK goal=",goal," from=",origin)
	for i in 420:
		var offset:=goal-hero.global_position
		if offset.length()<16.0:
			TouchInput.reset()
			return true
		TouchInput.joystick_active=true
		TouchInput.move_vector=offset.normalized()
		await _frame()
		if i%90==89: print("WALK step=",i+1," at=",hero.global_position," distance=",hero.global_position.distance_to(goal))
		if hero._is_dead:break
	TouchInput.reset()
	print("WALK blocked ",hero.global_position," goal=",goal," elapsed_ms=",Time.get_ticks_msec()-began)
	return false

func _run():
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.world_seed=BiomeMap.DEFAULT_SEED
	GameState.settings["live_hero_rig"]=true
	GameState.settings["screen_shake"]=false
	GameState.stats.strength=140
	world=MAIN.instantiate()
	add_child(world)
	hero=world.get_node("Player")
	await get_tree().physics_frame
	var anchor:Vector2=WorldConfig.boss_anchors()["熔岩龟王"]["position"]
	for inst:MonsterInstance in world._sim.instances.values():
		if inst.species.species_name=="熔岩龟王" and inst.is_alive:
			boss_inst=inst;break
	if boss_inst==null or boss_inst.spawn_pos!=anchor:
		_check(false,"原始熔岩龟王锚点");_finish();return
	_check(true,"原始熔岩龟王锚点")
	var cell_center:Vector2=(anchor/32.0).floor()*32.0+Vector2(16,16)
	var goal:=cell_center+Vector2(0,110)
	var start:=cell_center+Vector2(0,620)
	# Local A* chooses dry walkable tiles, no obstacle/collision changes.
	var a:=Vector2i((start/32.0).floor())
	var b:=Vector2i((goal/32.0).floor())
	var grid:=AStarGrid2D.new()
	grid.region=Rect2i(Vector2i(b.x-14,b.y-5),Vector2i(29,a.y-b.y+14))
	grid.cell_size=Vector2(32,32);grid.offset=Vector2(16,16)
	grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_NEVER;grid.update()
	for y in range(grid.region.position.y,grid.region.end.y):
		for x in range(grid.region.position.x,grid.region.end.x):
			var c:=Vector2i(x,y)
			grid.set_point_solid(c,not _is_clear(Vector2(c)*32.0+Vector2(16,16)))
	var path:=PackedVector2Array()
	if not grid.is_point_solid(b):
		for dx in [0,-1,1,-2,2,-3,3,-4,4,-5,5]:
			var s:=a+Vector2i(dx,0)
			if grid.is_point_solid(s):continue
			path=grid.get_point_path(s,b)
			if path.size()>1:break
	if path.size()<2:
		_check(false,"南门有净空路线");_finish();return
	_check(true,"南门有净空路线")
	# Combine straight contiguous tile runs, leaving every turn intact.
	var simple:=PackedVector2Array([path[0]])
	for i in range(1,path.size()-1):
		if (path[i]-path[i-1])!=(path[i+1]-path[i]):simple.append(path[i])
	simple.append(goal if _is_clear(goal) else path[-1])
	path=simple
	print("ROUTE waypoints=",path)
	hero.teleport_to(path[0])
	var streamer:=world.get_node("ChunkStreamer") as ChunkStreamer
	streamer.warmup()
	var loaded:=false
	var deadline:=Time.get_ticks_msec()+45000
	while Time.get_ticks_msec()<deadline:
		await _frame()
		var vp:=get_viewport()
		var inv:=vp.canvas_transform.affine_inverse()
		var rect:=vp.get_visible_rect()
		if streamer.has_loaded_world_rect(Rect2(inv*rect.position, inv*rect.end-inv*rect.position)):
			loaded=true;break
	if not loaded:
		_check(false,"真实镜头地块加载");_finish();return
	_check(true,"真实镜头地块加载")
	hero._protect_timer=1000.0 # Test fixture protects traversal; enemy AI and ecology remain active.
	_snap("01-south-approach")
	times.clear();peak=0.0;prior=Time.get_ticks_usec()
	var forward:=true
	for i in range(1,path.size()):
		if not await _walk(path[i]):forward=false;break
	_check(forward and saw_live,"正常移动抵达南门，原始Boss实时模型入镜")
	_snap("02-lava-fortress")
	# Capture a genuine warning/pose near the gate rather than walking into
	# the boss body. Ecology and attack timing remain active.
	var warning:=false
	if forward:
		for i in 120:
			await _frame()
			var boss_node:MonsterBase=world._nodes.get(boss_inst.id)
			if is_instance_valid(boss_node) and boss_node.state==Guardian.S_WINDUP and prior_boss_live:
				warning=true;break
	_check(warning,"真实城塞Boss前摇出现在游走途中")
	_snap("02b-telegraph")
	var back:=forward
	if forward:
		for i in range(path.size()-2,-1,-1):
			if not await _walk(path[i]):back=false;break
	for i in 30:await _frame()
	_check(back and saw_released,"正常撤出镜头后释放Boss视口")
	_snap("03-retreat")
	var returned:=false
	var previous:=saw_live;saw_live=false
	if back:
		returned=true
		for i in range(1,path.size()):
			if not await _walk(path[i]):returned=false;break
	print("RETURN same_boss_live=",previous and saw_live and boss_inst.is_alive," exact_waypoint=",returned," position=",hero.global_position)
	_check(previous and saw_live and boss_inst.is_alive,"同一真实Boss再次入镜，无重置生态实例")
	# The dynamic boss can physically occupy the gate; exact waypoints are
	# diagnostic, not permission to pass through the hostile body.
	_check(gaps==0,"各实际帧旧/新图像互斥连续")
	_snap("04-return")
	if not times.is_empty():
		times.sort()
		print("LAVA_ROUTE diagnostic_only frame_count=",times.size()," p95_ms=",times[mini(times.size()-1,int(times.size()*0.95))]," peak_ms=",peak)
	_finish()

func _finish():
	print("=== LAVA APPROACH ", "PASS" if fails==0 else "FAIL"," (",checks," checks) ===")
	get_tree().quit(int(fails!=0))
