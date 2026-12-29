## Deterministic full solver replay; compare exact transform bytes on the same
## engine/architecture, excluding diagnostic wall-clock timings. No renderer.
extends SceneTree
const SOLVER:=preload("res://scripts/main/hd2d/rig/live_motion_solver.gd")
const FOREHAND:=preload("res://scripts/main/hd2d/rig/forehand_motion_adapter.gd")
func _initialize():_run.call_deferred()
func _run():
	var solver:=SOLVER.new()
	var forehand:=FOREHAND.new()
	if not solver.initialize() or not forehand.initialize(solver.manifest):
		quit(1);return
	var digest:=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var frames:=0
	for i in 240:
		var state:="idle"
		var direction:=0.0
		var d:=Vector3.ZERO
		var age:=0.0
		if i<45:
			d=Vector3(.055,0,0);direction=PI/2.0
		elif i<78:
			d=Vector3(-.035,.018,0);direction=-2.0
		elif i<108:
			direction=-2.0
		elif i<140:
			direction=-2.0;state="attack";age=minf(.52,(i-108)/60.0)
		elif i<164:
			direction=-2.0;state="idle"
		elif i<188:
			direction=.6;state="guard"
		elif i<214:
			direction=.6
		else:
			direction=0.0;state="dash";d=Vector3(0,-.07,0)
		var r:Dictionary=solver.step(1.0/60.0,d,direction,state,age)
		r["recovery_age"]=solver._recovery_age;r["guard_progress"]=solver.guard_progress
		var pose:Dictionary=forehand.step(r.pose,float(r.heading),state,age,1.0/60.0,r)
		var data:=[]
		for b in solver.math.order:
			data.append(r.pose[b])
			data.append(pose[b] if pose.has(b) else r.pose[b])
		digest.update(var_to_bytes([data,r.support,r.mode,r.heading,r.diagnostics.full_boot_z,solver.guard_progress,solver.phase]))
		frames+=1
	print("SOLVER REPLAY frames=",frames," sha256=",digest.finish().hex_encode())
	quit(0 if frames==240 else 1)
