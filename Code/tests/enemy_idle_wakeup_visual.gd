## Isolated actual Player/Boar and Guardian nodes. Freeze enemy physics only
## to establish idle rendering, then release to original AI and use touch input.
extends Node
const PLAYER:=preload("res://scenes/player/player.tscn")
const BOAR:=preload("res://scenes/monsters/boar.tscn")
const BOSS:=preload("res://scenes/monsters/guardian.tscn")
var hero:Player
func _ready():_run.call_deferred()
func _frame():
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
func _run():
	GameState.save_enabled=false
	GameState.reset_all()
	GameState.settings["live_hero_rig"]=true
	GameState.settings["screen_shake"]=false
	WorldSim.stop()
	WorldSim.sim=EcologySim.new()
	BiomeMap.configure(BiomeMap.DEFAULT_SEED)
	hero=PLAYER.instantiate()
	add_child(hero)
	hero.teleport_to(Vector2(500,300))
	hero._protect_timer=1000.0
	var ok:=true
	for boss in [false,true]:
		var actor:MonsterBase=(BOSS if boss else BOAR).instantiate()
		add_child(actor)
		var inst:=MonsterInstance.new()
		inst.id=1+int(boss)
		inst.species=load("res://data/species/turtle_king.tres" if boss else "res://data/species/turtle.tres")
		inst.age=200
		inst.size_scale=inst.species.boss_size_scale if boss else 1.0
		inst.spawn_pos=Vector2(760,300)
		WorldSim.sim.instances[inst.id]=inst
		actor.setup(inst)
		actor.position=hero.position+Vector2(220,0)
		actor.set_physics_process(false)
		var rig:=actor.get_node("LavaKingRig" if boss else "QingjiaRig")
		for i in 150:
			await _frame()
			if rig._displayed and rig.idle_draws>=3 and rig.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED:break
		var idle:bool=rig._displayed and rig.idle_draws>=3 and rig.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED
		var old:PackedByteArray=rig.viewport.get_texture().get_image().get_data() if rig._has_slot else PackedByteArray()
		actor.set_physics_process(true)
		var first:=false
		var changed:=false
		var sampled:=0
		var saw_impact:=false
		var previous_warning:=false
		var phase_ok:=true
		for i in 350:
			TouchInput.joystick_active=true
			TouchInput.move_vector=(actor.global_position-hero.global_position).normalized() if not first else Vector2.ZERO
			await _frame()
			var warning:bool=actor.state==(Guardian.S_WINDUP if boss else Boar.S_TELL)
			if warning and rig._displayed:
				if not first:
					first=true
					var expected:StringName=rig.WINDUPS[actor._current_move] if boss else &"windup"
					var duration:float=actor._windup_duration if boss else actor.inst.species.charge_tell_time
					var fraction:float=clampf(1.0-actor._state_timer/maxf(duration,.001),0.0,1.0)
					phase_ok=rig.pose_name==expected and rig.anim.assigned_animation==expected and is_equal_approx(rig.pose_fraction,fraction) and rig.viewport.render_target_update_mode==SubViewport.UPDATE_ALWAYS
					print("WAKE boss=",boss," clip=",rig.pose_name," fraction=",rig.pose_fraction," phase_ok=",phase_ok," assigned=",rig.anim.assigned_animation," current=",rig.anim.current_animation," mode=",rig.viewport.render_target_update_mode," expected=",expected," expected_fraction=",fraction)
				var img:Image=rig.viewport.get_texture().get_image()
				var rect:=img.get_used_rect()
				phase_ok=phase_ok and rect.size.x>10 and rect.size.y>10
				changed=changed or img.get_data()!=old
				sampled+=1
			if first and previous_warning and not warning:
				saw_impact=actor.state==(Guardian.S_RECOVER if boss else Boar.S_CHARGE)
				break
			previous_warning=warning
		TouchInput.reset()
		print("WAKE boss=",boss," idle=",idle," first=",first," pixels_changed=",changed," frames=",sampled," impact_state=",saw_impact)
		ok=ok and idle and first and changed and phase_ok and saw_impact
		actor.queue_free()
		WorldSim.sim.instances.erase(inst.id)
		await _frame()
	print("=== ENEMY IDLE WAKE ", "PASS" if ok else "FAIL"," ===")
	get_tree().quit(int(not ok))
