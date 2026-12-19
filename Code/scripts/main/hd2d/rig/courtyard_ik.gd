## Per-foot projected terrain contact on the original walkable plane.
## This is a display solver: preserve bone lengths, input, hitboxes and save positions.
extends RefCounted

const MATH := preload("res://scripts/main/hd2d/rig/live_motion_math.gd")
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
const CAMERA_VERTICAL_COMPONENT := 0.8146


static func adapt(pose: Dictionary, math: RefCounted, at: Vector2, px_per_m: float) -> Dictionary:
	if not RELIEF.BRIDGE.grow(40).has_point(at):
		var near_step := false
		for point: Vector2 in RELIEF.STAIR_ORIGINS:
			if Rect2(point, Vector2(68, 15)).grow(40).has_point(at):
				near_step = true
				break
		if not near_step:
			return pose
	var base_lift := RELIEF.projected_height(at)
	var changed := pose.duplicate()
	for side: String in ["l", "r"]:
		var thigh := "thigh_" + side
		var calf := "calf_" + side
		var foot := "foot_" + side
		var ankle: Transform3D = pose[foot]
		var foot_point := at + Vector2(ankle.origin.x, -ankle.origin.y) * px_per_m
		var distance := (RELIEF.projected_height(foot_point) - base_lift) / (px_per_m * CAMERA_VERTICAL_COMPONENT)
		if absf(distance) <= 0.0001:
			continue
		var hip: Vector3 = pose[thigh].origin
		var delta := ankle.origin - hip
		var a: float = math.lengths[calf]
		var b: float = math.lengths[foot]
		var h2 := delta.x * delta.x + delta.y * delta.y
		var outer := a + b - 0.0001
		if h2 >= outer * outer:
			continue
		var zmax := sqrt(outer * outer - h2)
		var inner := absf(a - b) + 0.0001
		var inner_z := sqrt(maxf(0.0, inner * inner - h2))
		var new_z := clampf(delta.z + distance, -zmax, -inner_z)
		var lift := new_z - delta.z
		if absf(lift) < 0.0001:
			continue
		var target := ankle.origin + Vector3(0, 0, lift)
		var pole: Vector3 = math._pole(pose, pose, side, hip, target, 1.0)
		var chain := MATH._leg(hip, target, pole, a, b)
		var knee: Vector3 = chain[0]
		var thigh_pose: Transform3D = pose[thigh]
		var calf_pose: Transform3D = pose[calf]
		thigh_pose.basis = Basis(MATH._orient(MATH.rotation(thigh_pose), math.offsets[calf], knee - hip))
		calf_pose.basis = Basis(MATH._orient(MATH.rotation(calf_pose), math.offsets[foot], target - knee))
		calf_pose.origin = knee
		changed[thigh] = thigh_pose
		changed[calf] = calf_pose
		for bone: String in math.subtrees[side]:
			var part: Transform3D = pose[bone]
			part.origin.z += lift
			changed[bone] = part
	return changed
