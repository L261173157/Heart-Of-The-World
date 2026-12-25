## Formal game's render-only adapter for the original compact A skinned hero.
## CharacterBody2D, touch, hitboxes, trail VFX, authoritative facing and saves stay 2D.
extends Node

const DASH_GHOSTS := preload("res://scripts/main/hd2d/rig/hero_dash_ghosts.gd")
const SOLVER := preload("res://scripts/main/hd2d/rig/live_motion_solver.gd")
const FOREHAND := preload("res://scripts/main/hd2d/rig/forehand_motion_adapter.gd")
const MODEL_PATH := "res://assets/hd2d/live_compact/hero_compact_live.glb"
const TERRAIN_IK := preload("res://scripts/main/hd2d/rig/courtyard_ik.gd")
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
const CANVAS := Vector2i(128, 128)
# 1.55m compact model: the native idle mask at 25 px/m was only 35px
# tall against the original 84px hero. Use the same world conversion for
# rendering, displacement-driven gait and courtyard foot IK.
const SCALE_PX_PER_M := 55.0
# The old 72px-wide blob includes the legacy sword/large cloth silhouette.
# A 36px by 16px contact ellipse better fits the actual compact boots.
const RIG_SHADOW_SCALE := Vector2(2.75, 3.0)
const ORTHO_HEIGHT := 3.3
const ANCHOR := Vector2(64, 102)
const C := Transform3D(Basis(Vector3.RIGHT, Vector3(0, 0, -1), Vector3.UP), Vector3.ZERO)

var player: Player
var viewport: SubViewport
var model: Node3D
var skeleton: Skeleton3D
var output: Sprite2D
var solver: RefCounted
var forehand: RefCounted
var ready_to_render := false
var applied_poses := 0
var last_pose := {}
var last_state := ""
var last_source_age := 0.0
var last_displacement := Vector2.ZERO
var _previous_position := Vector2.ZERO
var _previous_teleport := -1
var _previous_heading := 0.0
var _bone_names := PackedStringArray()
var _parents := PackedInt32Array()
var _selected := false
var _output_visible := false
var _poll := 0.25
var elevation_px := 0.0
var _attempted_selection := false
var _old_shadow_scale := Vector2.ONE


func _ready() -> void:
	player = get_parent() as Player
	process_physics_priority = 80 # later than the body, earlier than canvas interpolation
	_previous_position = player.global_position
	_previous_teleport = player.teleport_serial


func ensure_rig() -> bool:
	if ready_to_render:
		return true
	var source := load(MODEL_PATH) as PackedScene
	if source == null:
		return false
	_bone_names.clear()
	_parents.clear()
	solver = SOLVER.new()
	if not solver.initialize():
		return false
	model = source.instantiate() as Node3D
	if model == null:
		return false
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	skeleton = skeletons[0] as Skeleton3D if skeletons.size() == 1 else null
	if skeleton == null or skeleton.get_bone_count() != 65:
		model.free()
		return false
	for i in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(i)
		if not solver.current_pose.has(bone):
			model.free()
			return false
		_bone_names.append(bone)
		_parents.append(skeleton.get_bone_parent(i))
	forehand = FOREHAND.new()
	if not forehand.initialize(solver.manifest) or not bool(forehand.remount_model(model).get("pass", false)):
		model.free()
		return false

	viewport = SubViewport.new()
	viewport.name = "LiveRigViewport"
	viewport.size = CANVAS
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	viewport.add_child(model)
	var environment_node := WorldEnvironment.new()
	var ambient := Environment.new()
	ambient.background_mode = Environment.BG_COLOR
	ambient.background_color = Color(0, 0, 0, 0)
	ambient.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.ambient_light_color = Color("bad4e2")
	ambient.ambient_light_energy = 0.64
	environment_node.environment = ambient
	viewport.add_child(environment_node)
	var light := DirectionalLight3D.new()
	light.light_color = Color("ffcf93")
	light.rotation_degrees = Vector3(-42, -40, 0)
	light.light_energy = 0.95
	light.shadow_enabled = false # one small hero view; no separate 3D shadow map
	viewport.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = ORTHO_HEIGHT
	camera.near = 0.05
	camera.far = 30.0
	viewport.add_child(camera)
	var dir := Vector3(0.0, 5.8, 8.15).normalized()
	camera.look_at_from_position(dir * 10.0, Vector3.ZERO)
	var shifted := camera.basis.y * ((ANCHOR.y - CANVAS.y * 0.5) * ORTHO_HEIGHT / CANVAS.y)
	camera.position += shifted
	camera.current = true

	output = Sprite2D.new()
	output.name = "LiveRigPixels"
	output.texture = viewport.get_texture()
	output.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	output.offset = Vector2(CANVAS) * 0.5 - ANCHOR
	output.scale = Vector2.ONE * (ORTHO_HEIGHT * SCALE_PX_PER_M / CANVAS.y)
	output.hide()
	player.add_child(output)
	ready_to_render = true
	# Warm the static texture cells on mode activation, not during the first dash.
	DASH_GHOSTS.warm()
	_reset_pose(player.facing)
	return true


func _physics_process(delta: float) -> void:
	# Do not open a GPU viewport in ordinary headless gameplay regressions.
	if DisplayServer.get_name() == "headless":
		return
	_poll += delta
	if _poll >= 0.20:
		_poll = 0.0
		var wanted := bool(GameState.settings.get("live_hero_rig", false))
		if wanted and not _attempted_selection:
			_attempted_selection = true
			_selected = ensure_rig()
			if _selected:
				_reset_pose(player.facing)
		elif not wanted:
			_selected = false
			_attempted_selection = false
	_set_display(_selected and player.visible and not player._is_dead)
	if not _output_visible:
		return
	tick_pose(delta)


func _set_display(use_rig: bool) -> void:
	if use_rig == _output_visible or not ready_to_render:
		return
	_output_visible = use_rig
	output.visible = use_rig
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if use_rig else SubViewport.UPDATE_DISABLED
	# Keep source sprites animated for legacy hand/pivot math. Suppress pixels only;
	# this never touches DirectionalWeapon.active, collision shapes, or skill effects.
	player.visual.self_modulate.a = 0.0 if use_rig else 1.0
	player._weapon_visual.render_blade = not use_rig
	if use_rig:
		if player._shadow != null:
			_old_shadow_scale = player._shadow.shadow_scale
			player._shadow.shadow_scale = RIG_SHADOW_SCALE
		_reset_pose(player.facing)
	elif player._shadow != null:
		player._shadow.position.y = player._feet_y
		player._shadow.shadow_scale = _old_shadow_scale


# Called only by the original afterimage spawn point; choose the last actual
# rendered heading and attack state, not the next requested direction.
func dash_ghost_texture(elapsed: float) -> Texture2D:
	if not _output_visible:
		return null
	var direction := Vector2(sin(_previous_heading), cos(_previous_heading))
	return DASH_GHOSTS.frame_for(direction, elapsed, last_state == "attack", Player.AFTERIMAGE_INTERVAL)


func _reset_pose(direction: Vector2) -> void:
	_previous_position = player.global_position
	_previous_teleport = player.teleport_serial
	_previous_heading = _heading(direction)
	last_displacement = Vector2.ZERO
	last_state = "idle"
	last_source_age = 0.0
	solver.reset(_previous_heading)
	_apply(forehand.reset(solver.current_pose, _previous_heading))
	_align_output(0.0)


func tick_pose(delta: float) -> void:
	if not ready_to_render or delta <= 0.0:
		return
	var now := player.global_position
	var displacement := now - _previous_position
	if _previous_teleport != player.teleport_serial or displacement.length_squared() > 96.0 * 96.0:
		_reset_pose(player.facing)
		return
	_previous_position = now
	last_displacement = displacement
	var state := "idle"
	var age := 0.0
	var direction := player.facing
	if player._attack_timer > 0.0 or player._attack_anim_linger > 0.0:
		state = "attack"
		direction = player._attack_direction
		age = source_attack_age(player._attack_elapsed, Player.ATTACK_WINDUP, Player.ATTACK_WINDOW,
			Player.ATTACK_WINDOW + Player.ATTACK_ANIM_LINGER)
	elif player._skill_action == "heavy":
		state = "attack"
		direction = player._skill_direction
		var windup: float = player._skill_windup()
		age = source_attack_age(player._skill_elapsed, windup, windup + player._skill_impact_time(), player._skill_duration())
	elif player._guard_is_held():
		state = "guard"
		direction = player.guard_direction
	elif player._dash_timer > 0.0:
		state = "dash"
	elif player._hurt_anim_timer > 0.0:
		state = "hurt"

	# Headings rotate real bones; never horizontally flip sword and shield.
	var target := _heading(direction)
	var yaw := target if state == "attack" or state == "guard" else rotate_toward(_previous_heading, target, delta * 18.0)
	_previous_heading = yaw
	var stride_delta := displacement
	if state == "dash" or state == "hurt":
		stride_delta = stride_delta.limit_length(220.0 * delta)
	var canonical := Vector3(stride_delta.x, -stride_delta.y, 0.0) / SCALE_PX_PER_M
	var result: Dictionary = solver.step(delta, canonical, yaw, state, age)
	result["recovery_age"] = solver._recovery_age
	result["guard_progress"] = solver.guard_progress
	last_state = state
	last_source_age = age
	var pose: Dictionary = forehand.step(result.get("pose", {}), float(result.get("heading", yaw)), state, age, delta, result)
	if not pose.is_empty():
		_apply(rendered_terrain_pose(pose))

	_align_output(delta)


static func source_attack_age(age: float, windup: float, hit_end: float, visual_end: float) -> float:
	# Align both ends of the current game's damage window with the sample's poses.
	if age <= windup:
		return 0.14 * clampf(age / maxf(windup, 0.001), 0.0, 1.0)
	if age < hit_end:
		return lerpf(0.14, 0.28, (age - windup) / maxf(hit_end - windup, 0.001))
	return lerpf(0.28, 0.52, clampf((age - hit_end) / maxf(visual_end - hit_end, 0.001), 0.0, 1.0))


static func _heading(direction: Vector2) -> float:
	return atan2(direction.x, direction.y)


func _align_output(delta: float) -> void:
	var center := ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	var target := RELIEF.projected_height(player.global_position - center)
	elevation_px = target if delta <= 0.0 else move_toward(elevation_px, target, delta * 112.0)
	output.position = player.to_local(player.to_global(Vector2(0, player._feet_y - elevation_px)).round())
	output.modulate = player.visual.modulate
	if _output_visible and player._shadow != null:
		player._shadow.position.y = player._feet_y - elevation_px


func rendered_terrain_pose(pose: Dictionary) -> Dictionary:
	var local := player.global_position - ObstacleField.interior_pocket(ObstacleField.COURTYARD_INDEX)
	return TERRAIN_IK.adapt(pose, solver.math, local, SCALE_PX_PER_M)


func _apply(pose: Dictionary) -> void:
	for i in _bone_names.size():
		var transform: Transform3D = pose[_bone_names[i]]
		var parent := _parents[i]
		if parent >= 0:
			var parent_transform: Transform3D = pose[_bone_names[parent]]
			transform = parent_transform.affine_inverse() * transform
		else:
			transform = C * transform
		skeleton.set_bone_pose(i, transform)
	last_pose = pose
	applied_poses += 1
