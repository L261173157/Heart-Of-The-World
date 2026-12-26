## 熔岩龟王：真实锁定预警与收招时钟驱动独立骨骼。伤害、圈和相位仍归 Guardian。
extends "res://scripts/main/hd2d/rig/enemy_rig.gd"

const MOVES: Array[StringName] = [&"stomp", &"sweep", &"eruption"]
const WINDUPS: Array[StringName] = [&"stomp_windup", &"sweep_windup", &"eruption_windup"]


func _ready() -> void:
	name = "LavaKingRig"
	model_path = "res://assets/hd2d/enemies/lavaking/lavaking.glb"
	canvas = Vector2i(128, 128)
	ortho = 5.8
	camera_shift = 0.8
	foot = Vector2(64, 64 + 0.8 * 128 / 5.8)
	width_metres = 4.4
	bone_count = 15
	death_seconds = 1.50
	clips.assign([&"idle", &"walk", &"stomp_windup", &"stomp", &"sweep_windup", &"sweep", &"eruption_windup", &"eruption", &"phase_change", &"hurt", &"die"])
	super()


func _update_pose_clock(delta: float) -> void:
	if _death_pose(delta):
		return
	var boss := monster as Guardian
	match boss.state:
		Guardian.S_WINDUP:
			heading = boss._move_direction
			pose_name = WINDUPS[boss._current_move]
			pose_fraction = clampf(1.0 - boss._state_timer / maxf(boss._windup_duration, 0.001), 0.0, 1.0)
		Guardian.S_RECOVER:
			heading = boss._move_direction
			pose_name = MOVES[boss._current_move]
			pose_fraction = clampf(1.0 - boss._state_timer / maxf(boss._recovery_duration, 0.001), 0.0, 1.0)
		Guardian.S_PHASE_CHANGE:
			pose_name = &"phase_change"
			pose_fraction = clampf(1.0 - boss._state_timer / maxf(boss.inst.species.guardian_phase_time, 0.001), 0.0, 1.0)
		_:
			_locomotion_pose()
