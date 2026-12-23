## 青甲龟的纯表现适配。保留原 AnimatedSprite2D 的动作时钟、碰撞、生态、伤害和颜色逻辑。
## 最多四个屏内实时视口；其他个体正常保留像素外观，关闭设置或远离即可释放。
extends Node

const MODEL := "res://assets/hd2d/enemies/qingjia/qingjia.glb"
const CANVAS := Vector2i(96, 96)
const ORTHO := 4.0
const FOOT := Vector2(48, 64.8)
const MAX_ACTIVE := 4
const CLIPS := [&"idle", &"walk", &"windup", &"charge", &"attack", &"hurt", &"die"]
static var active_count := 0
static var _source: PackedScene

var monster: Boar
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
	name = "QingjiaRig"
	monster = get_parent() as Boar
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
		elif not _has_slot and not _failed and active_count < MAX_ACTIVE:
			_failed = not _acquire()
	if not _has_slot:
		return
	_apply_pose()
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


func _update_pose_clock(delta: float) -> void:
	if monster.state == MonsterBase.S_CORPSE:
		if not _death_seen:
			_death_seen = true
			_death_age = 0.0
		_death_age += delta
		pose_name = &"die"
		pose_fraction = clampf(_death_age / 1.25, 0.0, 1.0)
		return
	if monster.state == Boar.S_TELL:
		heading = monster._charge_dir
		pose_name = &"windup"
		pose_fraction = clampf(1.0 - monster._state_timer / maxf(monster.inst.species.charge_tell_time, 0.001), 0.0, 1.0)
		return
	if monster.state == Boar.S_CHARGE:
		heading = monster._charge_dir
		pose_name = &"charge"
		var age := monster.inst.species.charge_max_time - monster._state_timer
		pose_fraction = fposmod(age / 0.75, 1.0)
		return
	var src := monster.visual
	if monster._action_anim_timer > 0.0 and src.animation in [&"attack", &"hurt", &"windup"]:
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


func _acquire() -> bool:
	if _source == null:
		_source = load(MODEL) as PackedScene
	if _source == null:
		return false
	model = _source.instantiate() as Node3D
	if model == null:
		return false
	var players := model.find_children("*", "AnimationPlayer", true, false)
	var bones := model.find_children("*", "Skeleton3D", true, false)
	if players.size() != 1 or bones.size() != 1 or (bones[0] as Skeleton3D).get_bone_count() != 13:
		model.free()
		return false
	anim = players[0] as AnimationPlayer
	for clip in CLIPS:
		if not anim.has_animation(clip):
			model.free()
			return false
	viewport = SubViewport.new()
	viewport.name = "QingjiaViewport"
	viewport.size = CANVAS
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
	camera.size = ORTHO
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 5.8, 8.15), Vector3.ZERO)
	camera.position += camera.basis.y * 0.7
	camera.current = true
	output = Sprite2D.new()
	output.name = "QingjiaPixels"
	output.texture = viewport.get_texture()
	output.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	output.offset = Vector2(CANVAS) * 0.5 - FOOT
	output.hide()
	monster.add_child(output)
	_has_slot = true
	active_count += 1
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
	var metre := maxf(1.0, float(geom["cw"]) * source.scale.x / 3.4)
	var base := ORTHO * metre / float(CANVAS.y)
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


func _exit_tree() -> void:
	_release()
