## 统一怪物骨骼表现预算：四个敌方槽 + 主角单独的一个槽，总计最多五个实时视口。
## 低优先级回退原条带；同优先级不抢占，避免反复换模。
extends Node

const MAX_ACTIVE := 4
static var active_count := 0
static var _holders: Array[Node] = []
static var _sources: Dictionary = {}

var model_path: String
var canvas: Vector2i
var ortho: float
var camera_shift: float
var foot: Vector2
var width_metres: float
var bone_count: int
var clips: Array[StringName]
var death_seconds := 1.25
var monster: MonsterBase
var _settle_frames := 0
var viewport: SubViewport
var model: Node3D
var anim: AnimationPlayer
var output: Sprite2D
var pose_name := &"idle"
var pose_fraction := 0.0
var heading := Vector2.RIGHT
var _death_age := 0.0
var _death_seen := false
var _warm_frames := 0
var _poll := 0.3
var _has_slot := false
var _failed := false
var _old_alpha := 1.0
var _old_shadow_pos := Vector2.ZERO
var _displayed := false


func _ready() -> void:
	monster = get_parent() as MonsterBase
	process_priority = 80
	# 已死亡个体流式重建时直接取终姿，不重新演死亡。
	if monster.inst != null and not monster.inst.is_alive:
		_death_seen = true
		_death_age = 1000.0
	if DisplayServer.get_name() == "headless":
		set_process(false)


func _process(delta: float) -> void:
	if not is_instance_valid(monster) or monster.inst == null:
		return
	# 只读原状态；即使暂时屏外，也继续保存死亡表现时相。
	_update_pose_clock(delta)
	_poll += delta
	if _poll >= 0.20:
		_poll = 0.0
		var wanted := bool(GameState.settings.get("live_hero_rig", false))
		var vp := monster.get_viewport()
		var screen := vp.get_visible_rect().grow(128.0 if _has_slot else 28.0)
		var on_screen := monster.is_visible_in_tree() and screen.has_point(vp.canvas_transform * monster.global_position)
		if not wanted or not on_screen:
			_release()
		elif not _has_slot and not _failed and _admit():
			_failed = not _acquire()
	if not _has_slot:
		return
	if _settle_frames < 2:
		_apply_pose()
		if pose_name == &"die" and pose_fraction >= 1.0:
			_settle_frames += 1
		else:
			_settle_frames = 0
	else:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_align_output()
	if _warm_frames > 0:
		_warm_frames -= 1
		return
	if not _displayed:
		_old_alpha = monster.visual.self_modulate.a
		monster.visual.self_modulate.a = 0.0
		if is_instance_valid(monster._shadow):
			_old_shadow_pos = monster._shadow.position
		output.show()
		_displayed = true
		_align_output()


## Called by species adapters; only clocks and visual priority are overridden.
func _update_pose_clock(delta: float) -> void:
	if _death_pose(delta):
		return
	_locomotion_pose()


func _death_pose(delta: float) -> bool:
	if monster.state == MonsterBase.S_CORPSE:
		if not _death_seen:
			_death_seen = true
			_death_age = 0.0
		_death_age += delta
		pose_name = &"die"
		pose_fraction = clampf(_death_age / death_seconds, 0.0, 1.0)
		return true
	return false


func _locomotion_pose() -> void:
	var src := monster.visual
	if monster._action_anim_timer > 0.0 and src.animation in clips and src.animation in [&"attack", &"hurt", &"windup"]:
		pose_name = src.animation
		if pose_name != &"hurt" and not monster._attack_aim_dir.is_zero_approx():
			heading = monster._attack_aim_dir
		var count := maxi(1, src.sprite_frames.get_frame_count(src.animation))
		pose_fraction = clampf(float(src.frame + src.frame_progress) / count, 0.0, 1.0)
		return
	# 闲置与步行用原条带相位，不用副时钟改变步频。
	if monster.velocity.length_squared() > 25.0:
		heading = monster.velocity.normalized()
		pose_name = &"walk"
	else:
		pose_name = &"idle"
	var count := maxi(1, src.sprite_frames.get_frame_count(src.animation))
	pose_fraction = fposmod(float(src.frame + src.frame_progress) / count, 1.0)


func _priority() -> int:
	if monster.state == MonsterBase.S_CORPSE:
		return 0
	return 50 if monster.inst.species.is_boss else 10


func _admit() -> bool:
	if active_count < MAX_ACTIVE:
		return true
	var victim: Node
	var lowest := _priority()
	for holder in _holders:
		if is_instance_valid(holder) and holder._priority() < lowest:
			victim = holder
			lowest = holder._priority()
	if victim == null:
		return false
	victim._release()
	return active_count < MAX_ACTIVE


func _acquire() -> bool:
	if not _sources.has(model_path):
		_sources[model_path] = load(model_path) as PackedScene
	var source: PackedScene = _sources[model_path]
	if source == null:
		return false
	model = source.instantiate() as Node3D
	if model == null:
		return false
	var players := model.find_children("*", "AnimationPlayer", true, false)
	var bones := model.find_children("*", "Skeleton3D", true, false)
	if players.size() != 1 or bones.size() != 1 or (bones[0] as Skeleton3D).get_bone_count() != bone_count:
		model.free()
		return false
	anim = players[0] as AnimationPlayer
	for clip in clips:
		if not anim.has_animation(clip):
			model.free()
			return false
	viewport = SubViewport.new()
	viewport.name = "EnemyRigViewport"
	viewport.size = canvas
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	viewport.add_child(model)
	var env := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("b9d3e2")
	lighting.ambient_light_energy = 0.66
	env.environment = lighting
	viewport.add_child(env)
	var light := DirectionalLight3D.new()
	light.light_color = Color("ffcf93")
	light.light_energy = 1.1
	light.rotation_degrees = Vector3(-45, -35, 0)
	light.shadow_enabled = false
	viewport.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = ortho
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 5.8, 8.15), Vector3.ZERO)
	camera.position += camera.basis.y * camera_shift
	camera.current = true
	output = Sprite2D.new()
	output.name = name + "Pixels"
	output.texture = viewport.get_texture()
	output.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	output.offset = Vector2(canvas) * 0.5 - foot
	output.hide()
	monster.add_child(output)
	_has_slot = true
	active_count += 1
	_holders.append(self)
	_settle_frames = 0
	_warm_frames = 2
	_apply_pose()
	_align_output()
	return true


func _apply_pose() -> void:
	# Blender +Y 在 GLTF 转成 Godot -Z。向下看是 +Z。
	model.rotation.y = atan2(-heading.x, -heading.y)
	if anim.current_animation != pose_name:
		anim.play(pose_name)
	anim.seek(anim.get_animation(pose_name).length * pose_fraction, true)
	anim.pause()


func _align_output() -> void:
	var source := monster.visual
	# 用原 idle 帧的内容宽度建立尺度，不读回 GPU，不改变角色碰撞或血条尺寸。
	var geom := MonsterBase._frames_geometry(source.sprite_frames)
	var metre := maxf(1.0, float(geom["cw"]) * source.scale.x / width_metres)
	var base := ortho * metre / float(canvas.y)
	output.scale = Vector2(base, base * source.scale.y / maxf(0.001, source.scale.x))
	# 根投影对齐原身体锚点，旧尸体的假侧倒旋转不传播给 3D 死亡姿势。
	output.global_position = source.global_position.round()
	output.global_rotation = 0.0
	# 真实 3D 根投影等于地面中心；旧条带最低行用于旧精灵而非实时模型。
	# 视图切换时保存/恢复旧影位置，只改表现，不移动身体。
	if _displayed and is_instance_valid(monster._shadow):
		monster._shadow.position = monster.to_local(output.global_position)
	output.material = source.material
	output.use_parent_material = source.use_parent_material
	output.modulate = source.modulate


func _release() -> void:
	if not _has_slot:
		return
	if _displayed and is_instance_valid(monster.visual):
		monster.visual.self_modulate.a = _old_alpha
		if is_instance_valid(monster._shadow):
			monster._shadow.position = _old_shadow_pos
	_displayed = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.queue_free()
	if is_instance_valid(output):
		output.hide()
		output.queue_free()
	viewport = null
	model = null
	anim = null
	output = null
	_has_slot = false
	active_count -= 1
	_holders.erase(self)


func _exit_tree() -> void:
	_release()
