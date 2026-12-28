## Real Player + touch input; verify async preparation and frozen idle retain pixels.
## Uses disposable isolated positions, not phone input or a full-world route.
extends Node
const PLAYER:=preload("res://scenes/player/player.tscn")
var hero:Player
var rig:Node
var checks:=0
var fails:=0
var gaps:=0
var _first_control_ms:=-1.0
var _first_3d_ms:=-1.0

func _ready():
	_run.call_deferred()

func _check(ok:bool,label:String)->void:
	checks+=1
	fails+=int(not ok)
	print("PASS " if ok else "FAIL ",label)

func _frame()->void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

func _visible_consistent()->bool:
	var live:bool=rig.ready_to_render and rig._output_visible
	var old:=hero.visual.self_modulate.a>0.0
	return live!=old and hero._weapon_visual.render_blade==old

func _run()->void:
	if DisplayServer.get_name()=="headless":get_tree().quit(2);return
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=false
	GameState.settings["auto_aim"]=false
	GameState.settings["screen_shake"]=false
	WorldSim.stop()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	hero=PLAYER.instantiate()
	add_child(hero)
	hero.teleport_to(WorldConfig.spawn_pos())
	rig=hero.get_node("LiveHeroRig")
	for i in 10:await _frame()
	var start:=hero.global_position
	var begin:=Time.get_ticks_usec()
	var first_rendered:=false
	var saw_pending:=false
	TouchInput.joystick_active=true
	TouchInput.move_vector=Vector2.RIGHT
	GameState.settings["live_hero_rig"]=true
	for i in 700:
		await _frame()
		gaps+=int(not _visible_consistent())
		var now:=Time.get_ticks_usec()
		if hero.global_position.distance_to(start)>3.0 and _first_control_ms<0.0:
			_first_control_ms=(now-begin)/1000.0
		if HeroMotionPreparation.is_preparing() or rig._warming:saw_pending=true
		if rig.ready_to_render and rig._output_visible:
			_first_3d_ms=(now-begin)/1000.0
			var rect:Rect2i=rig.viewport.get_texture().get_image().get_used_rect()
			first_rendered=rect.size.x>10 and rect.size.y>10
			break
		if now-begin>15000000:break
	TouchInput.reset()
	_check(saw_pending,"异步准备有真实等待阶段")
	_check(_first_control_ms>=0 and _first_3d_ms>_first_control_ms,"旧角色仍可实际移动，不必等骨骼资源")
	_check(first_rendered and gaps==0,"首次3D实际绘制非空，无双显/全隐或武器脱节")
	print("FIRST_CONTROL_MS ",_first_control_ms," FIRST_LIVE_MS ",_first_3d_ms)
	# Wait through locomotion settle, then confirm the view and bones really idle.
	for i in 150:
		await _frame()
		if rig.skipped_idle_poses>=5:break
	if not rig.ready_to_render:
		_finish();return
	var before:int=rig.applied_poses
	var before_skip:int=rig.skipped_idle_poses
	var image_before:PackedByteArray=rig.viewport.get_texture().get_image().get_data()
	for i in 20:await _frame()
	_check(rig.applied_poses==before and rig.skipped_idle_poses>before_skip and rig.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"完全静止后不重复骨骼计算和绘制")
	_check(rig.viewport.get_texture().get_image().get_data()==image_before and _visible_consistent(),"冻结像素仍然完整可见")
	TouchInput.queue_attack()
	for i in 10:
		await _frame()
		if rig.last_state=="attack":break
	_check(rig.last_state=="attack" and rig.applied_poses>before and rig.viewport.render_target_update_mode!=SubViewport.UPDATE_DISABLED,"攻击立即唤醒，仍用真实动作时钟")
	GameState.settings["live_hero_rig"]=false
	for i in 5:await _frame()
	_check(_visible_consistent() and not rig._output_visible,"关闭立即恢复旧像素与武器")
	GameState.settings["live_hero_rig"]=true
	for i in 15:
		await _frame()
		gaps+=int(not _visible_consistent())
		if rig._output_visible:break
	_check(rig._output_visible and gaps==0,"重启也在实际绘制后切换")
	_finish()

func _finish()->void:
	print("=== HERO ASYNC WARM ", "PASS" if fails==0 else "FAIL"," (",checks," checks) ===")
	get_tree().quit(int(fails!=0))
