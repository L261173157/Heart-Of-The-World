extends SceneTree
const SOLVER:=preload("res://scripts/main/hd2d/rig/live_motion_solver.gd")
func _initialize():
	_run.call_deferred()
func _reference(pose:Dictionary, geometry:Array)->Dictionary:
	var values={"l": INF, "r": INF}
	for record in geometry:
		var z:float=0.0
		for term in record[1]:
			if not pose.has(term[0]):continue
			var m:Transform3D=pose[term[0]]
			var p:Vector3=term[2]
			z+=float(term[1])*(m.basis.x.z*p.x+m.basis.y.z*p.y+m.basis.z.z*p.z+m.origin.z)
		values[record[0]]=minf(values[record[0]],z)
	return values
func _run():
	var solver:=SOLVER.new()
	if not solver.initialize():quit(1);return
	var math=solver.math
	var checks:=0
	var fails:=0
	var original_us:=0
	var packed_us:=0
	var maximum_error:=0.0
	for gait in ["walk","run","attack","guard","attack_recovery"]:
		for i in 24:
			var frame:=float(i)/23.0 * (float(solver.clips[gait].source_frames)-0.01 if gait in ["walk","run"] else 1.0)
			var pose:=solver.sample_clip(gait,frame)
			for a in [0.0,0.4,1.7]:
				var p:Dictionary=solver.MotionMath.rotate_pose(pose,a)
				# Compare complete poses, including one missing-bone partial case.
				if i==23:p.erase("foot_l")
				for kind in range(3):
					var geometry:Array=math.contact if kind==1 else (math.full_geometry if kind==2 else math.floor_geometry)
					var before:=Time.get_ticks_usec()
					var old:=_reference(p,geometry)
					var middle:=Time.get_ticks_usec()
					var new:Dictionary=math.heights(p,kind==1,kind==2)
					var end:=Time.get_ticks_usec()
					if kind==0: original_us+=middle-before;packed_us+=end-middle
					checks+=1
					for side in ["l","r"]:
						if old[side]!=new[side]:
							fails+=1
							maximum_error=maxf(maximum_error,absf(old[side]-new[side]))
	print("HEIGHT exact=", checks-fails,"/",checks," mismatches=",fails," maximum_error=",maximum_error," floor_reference_us=",original_us," packed_us=",packed_us)
	print("=== HEIGHT EQUIVALENCE ", "PASS" if fails==0 else "FAIL"," ===")
	quit(int(fails>0))
