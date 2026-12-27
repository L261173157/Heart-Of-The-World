## Pure motion-data preparation. No Node, scene resources or RenderingServer operations
## are performed here. The caller owns and joins its thread before consuming these values.
extends RefCounted
const SOLVER := preload("res://scripts/main/hd2d/rig/live_motion_solver.gd")
const FOREHAND := preload("res://scripts/main/hd2d/rig/forehand_motion_adapter.gd")

func prepare() -> Dictionary:
	var solver := SOLVER.new()
	if not solver.initialize():
		return {}
	var forehand := FOREHAND.new()
	if not forehand.initialize(solver.manifest):
		return {}
	return {"solver":solver,"forehand":forehand}
