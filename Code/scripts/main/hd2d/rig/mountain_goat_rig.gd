## 山羊：使用原 Goblin 的被动生物状态与步相。仅表现，绝不创建主动攻击。
extends "res://scripts/main/hd2d/rig/enemy_rig.gd"


const HURT_SECONDS := 0.4
var _hit_cooldown := 0.0


func _ready() -> void:
	name = "MountainGoatRig"
	model_path = "res://assets/hd2d/enemies/mountain_goat/mountain_goat.glb"
	canvas = Vector2i(96, 96)
	ortho = 4.1
	camera_shift = 1.05
	foot = Vector2(48, 72.59)
	width_metres = 1.8
	bone_count = 15
	clips.assign([&"idle", &"walk", &"windup", &"attack", &"hurt", &"die"])
	super()

# 同基类原动画保护窗，避免密集受击重播成卡帧。纯展示计时。
func on_actual_hit() -> void:
	if _hit_cooldown <= 0.0:
		_hit_cooldown = 0.45


func _update_pose_clock(delta: float) -> void:
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	if _death_pose(delta):
		return
	if _hit_cooldown > 0.05:
		pose_name = &"hurt"
		pose_fraction = clampf((0.45 - _hit_cooldown) / HURT_SECONDS, 0.0, 1.0)
		return
	_locomotion_pose()
