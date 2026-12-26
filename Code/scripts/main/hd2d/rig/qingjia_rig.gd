## 青甲龟：共用全局敌方槽，读取原冲锋状态机，不改战斗。
extends "res://scripts/main/hd2d/rig/enemy_rig.gd"

func _ready() -> void:
	name = "QingjiaRig"
	model_path = "res://assets/hd2d/enemies/qingjia/qingjia.glb"
	canvas = Vector2i(96, 96)
	ortho = 4.0
	camera_shift = 0.7
	foot = Vector2(48, 64.8)
	width_metres = 3.4
	bone_count = 13
	clips.assign([&"idle", &"walk", &"windup", &"charge", &"attack", &"hurt", &"die"])
	super()


func _priority() -> int:
	if monster.state == MonsterBase.S_CORPSE:
		return 0
	if monster.state in [Boar.S_TELL, Boar.S_CHARGE]:
		return 30
	return 10


func _update_pose_clock(delta: float) -> void:
	if _death_pose(delta):
		return
	var boar := monster as Boar
	if monster.state == Boar.S_TELL:
		heading = boar._charge_dir
		pose_name = &"windup"
		pose_fraction = clampf(1.0 - boar._state_timer / maxf(monster.inst.species.charge_tell_time, 0.001), 0.0, 1.0)
		return
	if monster.state == Boar.S_CHARGE:
		heading = boar._charge_dir
		pose_name = &"charge"
		var age := monster.inst.species.charge_max_time - boar._state_timer
		pose_fraction = fposmod(age / 0.75, 1.0)
		return
	_locomotion_pose()
