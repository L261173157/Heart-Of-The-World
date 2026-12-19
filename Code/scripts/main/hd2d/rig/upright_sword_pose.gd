extends RefCounted
## Optional visual-only forehand carry study for the compact A skeleton.
## The original weapon is reverse-mounted relative to the authored finger grip.
## remount_model() corrects that invariant on four DUPLICATED preview meshes;
## adapt() then flexes the arm, retaining the closed source finger grip.
## Never feed the result back into the controller/contact/combat solver.
const MotionMath = preload("res://scripts/main/hd2d/rig/live_motion_math.gd")
const C := Transform3D(Basis(Vector3.RIGHT, Vector3(0, 0, -1), Vector3.UP), Vector3.ZERO)
const WEAPON_NAMES := ["Right hand sword", "Leather sword handle", "Brass sword guard", "Sword pommel"]
const ARM := ["upperarm_r", "lowerarm_r", "hand_r"]
var math = MotionMath.new()
var ready_pose: Dictionary = {}
var target_rotations: Dictionary = {}
var hand_descendants: Array = []
var initialized := false
var remount_report: Dictionary = {}

func initialize(manifest: Dictionary) -> bool:
	if not manifest.has("model") or not manifest.has("ready"):
		return false
	math.initialize(manifest.model)
	ready_pose = MotionMath.from_portable(manifest.ready)
	for n in ARM:
		if not ready_pose.has(n): return false
	# Source: Quaternius UAL2 Sword_Regular_A frame 0, already retargeted into A.
	# 25 deg shoulder flexion + 45 deg forearm flexion + 30 deg hand flexion.
	# This adds 15 deg wrist extension relative to the source grip, not 180 deg.
	for i in ARM.size():
		var n: String = ARM[i]
		var angle: float = [-25.0, -45.0, -30.0][i]
		target_rotations[n] = (Quaternion(Vector3.RIGHT, deg_to_rad(angle)) * MotionMath.rotation(ready_pose[n])).normalized()
	for n in math.order:
		if math.is_descendant(n, "hand_r"):
			hand_descendants.append(n)
	initialized = true
	return true

## Input/output: actor-relative global canonical bone transforms, Z up, -Y front.
## heading is the ALREADY applied world yaw. At weight 0 output is exact input.
## Blend rotations in parent-relative coordinates, then rebuild only this branch:
## no stretched segments, and every finger/weapon follows the actual hand.
func adapt(pose: Dictionary, heading: float, weight: float = 1.0) -> Dictionary:
	if not initialized or weight <= 0.0: return pose.duplicate()
	var w := clampf(weight, 0.0, 1.0)
	var out := pose.duplicate()
	var yaw := Quaternion(Vector3(0, 0, 1), heading)
	# Preserve the current upper torso's subtle source sway rather than pinning
	# the hand to the world while the chest animates during the walk.
	var chest_delta: Quaternion = MotionMath.rotation(pose.spine_03) * (yaw * MotionMath.rotation(ready_pose.spine_03)).inverse()
	var desired: Dictionary = {}
	for n in ARM:
		desired[n] = (chest_delta * yaw * target_rotations[n]).normalized()
	for n in ARM:
		var parent: String = math.parents[n]
		var source_parent := MotionMath.rotation(pose[parent])
		var source_local := (source_parent.inverse() * MotionMath.rotation(pose[n])).normalized()
		var target_parent: Quaternion = desired[parent] if desired.has(parent) else MotionMath.rotation(pose[parent])
		var target_local: Quaternion = (target_parent.inverse() * desired[n]).normalized()
		var rotation: Quaternion = (MotionMath.rotation(out[parent]) * source_local.slerp(target_local, w)).normalized()
		out[n] = MotionMath.at(rotation, out[parent] * math.offsets[n])
	# Rigid hand delta keeps all original per-finger local rotations and distances.
	var hand_delta: Transform3D = out.hand_r * pose.hand_r.affine_inverse()
	for n in hand_descendants:
		out[n] = hand_delta * pose[n]
	return out

func _normalized_name(value: String) -> String:
	return value.to_lower().replace(" ", "").replace("_", "")

func _collect(node: Node, parent_transform: Transform3D, found: Dictionary) -> void:
	var local := parent_transform
	if node is Node3D: local = parent_transform * node.transform
	if node is MeshInstance3D:
		for expected in WEAPON_NAMES:
			if _normalized_name(node.name) == _normalized_name(expected):
				found[expected] = {"node": node, "transform": local}
	for child in node.get_children(): _collect(child, local, found)

## Call ONCE on the optional preview's rig. Original resource and file untouched.
## The 180 deg rest-space remount is NOT interpolated: grip changes are a choice
## of equipment setup. Only adapt()'s arm weight is blendable. Attack trajectories
## authored for the reverse mounting are not certified for this new mounting.
func remount_model(model: Node3D) -> Dictionary:
	if not initialized: return {"pass": false, "error": "initialize first"}
	if model.has_meta("upright_sword_remounted"):
		return {"pass": false, "error": "preview model already remounted"}
	var found: Dictionary = {}
	# Ignore root placement: the mesh rest coordinates are inside this rig.
	for child in model.get_children(): _collect(child, Transform3D.IDENTITY, found)
	for name in WEAPON_NAMES:
		if not found.has(name): return {"pass": false, "error": "missing preview weapon mesh: " + name}
	var handle: MeshInstance3D = found["Leather sword handle"].node
	var handle_to_model: Transform3D = found["Leather sword handle"].transform
	var bounds_min := Vector3(INF, INF, INF)
	var bounds_max := Vector3(-INF, -INF, -INF)
	for surface in handle.mesh.get_surface_count():
		var positions: PackedVector3Array = handle.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for point in positions:
			var p: Vector3 = handle_to_model * point
			bounds_min = bounds_min.min(p)
			bounds_max = bounds_max.max(p)
	var pivot := (bounds_min + bounds_max) * 0.5
	# Hand-longitudinal axis across the palm; rotate about the real handle center.
	var axis: Vector3 = (C.basis * math.rest.hand_r.basis.y).normalized()
	var rotation := Basis(axis, PI)
	var remount := Transform3D(rotation, pivot - rotation * pivot)
	var report_meshes: Array = []
	for name in WEAPON_NAMES:
		var node: MeshInstance3D = found[name].node
		var original: Mesh = node.mesh
		var local_to_model: Transform3D = found[name].transform
		var local_remount := local_to_model.affine_inverse() * remount * local_to_model
		var duplicate := ArrayMesh.new()
		var vertices := 0
		for surface in original.get_surface_count():
			var arrays: Array = original.surface_get_arrays(surface).duplicate(true)
			var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in positions.size(): positions[i] = local_remount * positions[i]
			arrays[Mesh.ARRAY_VERTEX] = positions
			vertices += positions.size()
			if arrays[Mesh.ARRAY_NORMAL] != null:
				var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				for i in normals.size(): normals[i] = (local_remount.basis * normals[i]).normalized()
				arrays[Mesh.ARRAY_NORMAL] = normals
			if arrays[Mesh.ARRAY_TANGENT] != null:
				var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
				for i in tangents.size()/4:
					var t := local_remount.basis * Vector3(tangents[i*4], tangents[i*4+1], tangents[i*4+2])
					tangents[i*4] = t.x; tangents[i*4+1] = t.y; tangents[i*4+2] = t.z
				arrays[Mesh.ARRAY_TANGENT] = tangents
			duplicate.add_surface_from_arrays(original.surface_get_primitive_type(surface), arrays)
			duplicate.surface_set_material(surface, original.surface_get_material(surface))
		node.mesh = duplicate
		report_meshes.append({"name": name, "vertices": vertices, "resource_duplicated": node.mesh != original})
	model.set_meta("upright_sword_remounted", true)
	remount_report = {"pass": true, "meshes": report_meshes,
		"pivot_model_gltf": [pivot.x, pivot.y, pivot.z],
		"axis_model_gltf": [axis.x, axis.y, axis.z],
		"angle_degrees": 180.0, "skin_weights_and_bind_unchanged": true,
		"source_files_unchanged": true}
	return remount_report.duplicate(true)
