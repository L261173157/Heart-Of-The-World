extends RefCounted
## Canonical global bone math. Z up, -Y forward. No controller or renderer state.
## Ported from frozen support_transitions / restart_short_rig_candidate /
## walk_run_flight_candidate / airborne_brake_candidate, with exact endpoints.
const SIDES = ["l", "r"]
const EPS = 0.0000001
var order: Array = []
var parents: Dictionary = {}
var rest: Dictionary = {}
var offsets: Dictionary = {}
var lengths: Dictionary = {}
var subtrees: Dictionary = {}
var scale: float = 1.0
var leg_length: float = 1.0
var contact: Array = []
var floor_geometry: Array = []
var full_geometry: Array = []
var _contact_cache: Dictionary = {}
# Immutable packed inputs. Preserve every skinned vertex and original term
# ordering; prepare once off the gameplay thread with the motion model.
var _height_contact: Array = []
var _height_floor: Array = []
var _height_full: Array = []

static func vec(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func matrix(rows) -> Transform3D:
	return Transform3D(Basis(Vector3(rows[0][0], rows[1][0], rows[2][0]), Vector3(rows[0][1], rows[1][1], rows[2][1]), Vector3(rows[0][2], rows[1][2], rows[2][2])), Vector3(rows[0][3], rows[1][3], rows[2][3]))

static func from_portable(data: Dictionary) -> Dictionary:
	var pose: Dictionary = {}
	for n in data.get("matrices", data):
		pose[n] = matrix(data.get("matrices", data)[n])
	return pose

func initialize(data: Dictionary) -> void:
	parents = data.parents
	order = data.bone_order
	for n in order:
		rest[n] = matrix(data.rest_matrices[n])
		var p = parents[n]
		if p != null:
			offsets[n] = rest[p].affine_inverse() * rest[n].origin
			lengths[n] = rest[n].origin.distance_to(rest[p].origin)
	leg_length = lengths.calf_l + lengths.foot_l
	scale = float(data.get("scale", leg_length / 0.8875884))
	for side in SIDES:
		subtrees[side] = []
		for n in order:
			if n == "foot_" + side or is_descendant(n, "foot_" + side):
				subtrees[side].append(n)
	contact = _geometry(data.get("contact_vertices", []))
	full_geometry = _geometry(data.get("full_boot_vertices", []))
	floor_geometry = _geometry(data.get("floor_boot_vertices", []))
	if floor_geometry.is_empty():
		floor_geometry = full_geometry
	_height_contact = _pack_height_geometry(contact)
	_height_full = _pack_height_geometry(full_geometry)
	_height_floor = _pack_height_geometry(floor_geometry)

func _geometry(records: Array) -> Array:
	var out: Array = []
	for r in records:
		var terms: Array = []
		for t in r.terms:
			terms.append([t.bone, float(t.weight), vec(t.bone_local_point)])
		out.append([r.side, terms])
	return out

# Convert string/dictionary lookups per weighted vertex into compact indices.
# We retain float64 weights and the original Vector3 points (same precision
# as _geometry) and do not eliminate or approximate any geometry.
func _pack_height_geometry(geometry: Array) -> Array:
	var names := PackedStringArray()
	var lookup := {}
	var ends := PackedInt32Array()
	var sides := PackedByteArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat64Array()
	var points := PackedVector3Array()
	for record in geometry:
		for term in record[1]:
			var name: String = term[0]
			if not lookup.has(name):
				lookup[name] = names.size()
				names.append(name)
			bones.append(lookup[name])
			weights.append(term[1])
			points.append(term[2])
		ends.append(bones.size())
		sides.append(0 if record[0] == "l" else 1)
	return [names, ends, sides, bones, weights, points]

func is_descendant(n: String, ancestor: String) -> bool:
	var p = parents[n]
	while p != null:
		if p == ancestor:
			return true
		p = parents[p]
	return false

static func smooth(u: float) -> float:
	var t = clampf(u, 0.0, 1.0)
	return t*t*t*(t*(t*6.0-15.0)+10.0)

static func interval(t: float, a: float, b: float) -> float:
	return clampf((t-a)/maxf(EPS, b-a), 0.0, 1.0)

static func cruise(u: float, r: float = 0.1) -> float:
	var t = clampf(u, 0.0, 1.0)
	if t > 1.0-r:
		return 1.0-cruise(1.0-t, r)
	if t < r:
		var s = t/r
		return r*(s*s*s-0.5*s*s*s*s)/(1.0-r)
	return (t-r/2.0)/(1.0-r)

static func at(q: Quaternion, p: Vector3) -> Transform3D:
	return Transform3D(Basis(q.normalized()), p)

static func rotation(t: Transform3D) -> Quaternion:
	return t.basis.get_rotation_quaternion().normalized()

static func angle(a: Quaternion, b: Quaternion) -> float:
	return 2.0*acos(clampf(absf(a.dot(b)), 0.0, 1.0))

static func translate(pose: Dictionary, v: Vector3) -> Dictionary:
	var out = {}
	for n in pose:
		var m: Transform3D = pose[n]
		m.origin += v
		out[n] = m
	return out

static func rotate_pose(pose: Dictionary, yaw: float) -> Dictionary:
	var transform = Transform3D(Basis(Vector3(0,0,1), yaw), Vector3.ZERO)
	var out = {}
	for n in pose:
		out[n] = transform * pose[n]
	return out

func rebuild(rotations: Dictionary, anchors: Dictionary) -> Dictionary:
	var out = {}
	for n in order:
		var pos: Vector3 = anchors[n] if anchors.has(n) else out[parents[n]] * offsets[n]
		out[n] = at(rotations[n], pos)
	return out

func heights(pose: Dictionary, use_contact: bool = false, use_full: bool = false) -> Dictionary:
	var geometry: Array = _height_contact if use_contact else (_height_full if use_full else _height_floor)
	if geometry.is_empty():
		return {"l": INF, "r": INF}
	var names: PackedStringArray = geometry[0]
	var ends: PackedInt32Array = geometry[1]
	var sides: PackedByteArray = geometry[2]
	var bones: PackedInt32Array = geometry[3]
	var weights: PackedFloat64Array = geometry[4]
	var points: PackedVector3Array = geometry[5]
	# Only 4–11 distinct bones drive the thousands of weighted terms. Extract
	# each vertical row once. No transform/intermediate Vector3 is built per
	# vertex, and the old double scalar summation order is unchanged.
	var rows := PackedVector4Array()
	var present := PackedByteArray()
	rows.resize(names.size())
	present.resize(names.size())
	for i in names.size():
		if pose.has(names[i]):
			var m: Transform3D = pose[names[i]]
			rows[i] = Vector4(m.basis.x.z, m.basis.y.z, m.basis.z.z, m.origin.z)
			present[i] = 1
	var left: float = INF
	var right: float = INF
	var start := 0
	for v in ends.size():
		var z: float = 0.0
		var end: int = ends[v]
		for k in range(start, end):
			var bone: int = bones[k]
			if present[bone] == 0:
				continue
			var row: Vector4 = rows[bone]
			var p: Vector3 = points[k]
			z += weights[k] * (row.x*p.x + row.y*p.y + row.z*p.z + row.w)
		if sides[v] == 0:
			left = minf(left, z)
		else:
			right = minf(right, z)
		start = end
	return {"l": left, "r": right}

func loaded(pose: Dictionary, tolerance: float = 0.003) -> Array:
	var floor_z = heights(pose)
	var result: Array = []
	for s in SIDES:
		if floor_z[s] <= tolerance:
			result.append(s)
	return result

func blend_pose(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	if t <= 0.0:
		return a.duplicate()
	if t >= 1.0:
		return b.duplicate()
	var q = {}; var anchors = {}
	for n in order:
		q[n] = rotation(a[n]).slerp(rotation(b[n]), t)
		if parents[n] == null or n == "pelvis":
			anchors[n] = a[n].origin.lerp(b[n].origin, t)
	return rebuild(q, anchors)

func _pole(start: Dictionary, end: Dictionary, side: String, hip: Vector3, ankle: Vector3, blend: float) -> Vector3:
	var axis = (ankle-hip).normalized()
	var bends: Array = []
	for pose in [start, end]:
		var h: Vector3 = pose["thigh_"+side].origin
		var k: Vector3 = pose["calf_"+side].origin
		var a: Vector3 = pose["foot_"+side].origin
		var old = (a-h).normalized()
		var bend = k-h-old*((k-h).dot(old))
		if bend.length() < 0.00001:
			bend = Vector3(0,-1,0)-old*old.dot(Vector3(0,-1,0))
		if bend.length() < 0.00001:
			bend = Vector3(1,0,0)-old*old.x
		bend = arc(old, axis) * bend.normalized()
		bend -= axis*bend.dot(axis)
		bends.append(bend.normalized())
	var radians = atan2(axis.dot(bends[0].cross(bends[1])), clampf(bends[0].dot(bends[1]), -1.0, 1.0))
	return hip + (Quaternion(axis, radians*blend)*bends[0])*leg_length

static func _leg(hip: Vector3, ankle: Vector3, pole: Vector3, a: float, b: float) -> Array:
	var delta = ankle-hip
	var distance = delta.length()
	if distance < EPS:
		delta = Vector3(0,0,-1)
		distance = EPS
	var axis = delta.normalized()
	var reach = clampf(distance, absf(a-b)+0.000001, a+b-0.000001)
	var along = (a*a-b*b+reach*reach)/(2.0*reach)
	var height = sqrt(maxf(0.0, a*a-along*along))
	var bend = pole-hip-axis*((pole-hip).dot(axis))
	if bend.length() < 0.00001:
		bend = Vector3(0,-1,0)-axis*Vector3(0,-1,0).dot(axis)
	if bend.length() < 0.00001:
		bend = Vector3(1,0,0)-axis*axis.x
	return [hip+axis*along+bend.normalized()*height, maxf(0.0,distance-a-b), maxf(0.0,absf(a-b)-distance)]

static func arc(from: Vector3, to: Vector3) -> Quaternion:
	# Godot's vector-to-vector constructor has a near-parallel early-out that is
	# too coarse for micrometre contact anchors. Preserve small rotations.
	var a = from.normalized(); var b = to.normalized()
	var d = clampf(a.dot(b),-1.0,1.0)
	if d < -0.999999:
		var axis = a.cross(Vector3(1,0,0))
		if axis.length_squared() < 0.000001:
			axis = a.cross(Vector3(0,1,0))
		return Quaternion(axis.normalized(),PI)
	var c = a.cross(b)
	return Quaternion(c.x,c.y,c.z,1.0+d).normalized()

static func _orient(q: Quaternion, offset: Vector3, v: Vector3) -> Quaternion:
	var old = q*offset
	if old.length() < EPS or v.length() < EPS:
		return q
	return (arc(old, v)*q).normalized()

func _solve_legs(rotations: Dictionary, anchors: Dictionary, mats: Dictionary, feet: Dictionary, start: Dictionary, end: Dictionary, blend: float) -> Dictionary:
	var errors = {}
	for s in SIDES:
		var hip: Vector3 = mats["thigh_"+s].origin
		var ankle: Vector3 = feet[s].transform.origin
		var solve = _leg(hip, ankle, _pole(start,end,s,hip,ankle,blend), lengths["calf_"+s], lengths["foot_"+s])
		rotations["thigh_"+s] = _orient(rotations["thigh_"+s], offsets["calf_"+s], solve[0]-hip)
		rotations["calf_"+s] = _orient(rotations["calf_"+s], offsets["foot_"+s], ankle-solve[0])
		errors[s] = maxf(solve[1], solve[2])
	return {"pose": rebuild(rotations,anchors), "reach_error": errors}

func _project_reach(rotations: Dictionary, anchors: Dictionary, feet: Dictionary, only_lower: bool = false) -> Dictionary:
	var mats = rebuild(rotations, anchors)
	var correction = Vector3.ZERO
	var horizontal_failure = false
	for _i in range(12):
		var changed = false
		for s in SIDES:
			var d: Vector3 = mats["thigh_"+s].origin-feet[s].transform.origin
			var maximum: float = lengths["calf_"+s]+lengths["foot_"+s]-0.00001
			if d.length() > maximum:
				var shift = d.normalized()*(maximum-d.length())
				if only_lower and d.x*d.x+d.y*d.y < maximum*maximum:
					shift = Vector3(0,0,-maxf(0.0,d.z-sqrt(maximum*maximum-d.x*d.x-d.y*d.y)))
				elif only_lower:
					horizontal_failure = true
				anchors.pelvis += shift
				correction += shift
				mats = rebuild(rotations, anchors)
				changed = true
		if not changed:
			break
	return {"pose": mats, "correction": correction, "horizontal_failure": horizontal_failure}

func make_stop(start: Dictionary, goal: Dictionary, support: String = "", options: Dictionary = {}) -> Dictionary:
	var floors = heights(start)
	if support.is_empty():
		support = "l" if floors.l <= floors.r else "r"
	var bank = {"kind":"stop", "start":start.duplicate(), "goal":goal.duplicate(), "start_z":floors, "goal_z":heights(goal), "support":support, "free":"r" if support=="l" else "l", "first_end":0.46, "second_begin":0.54, "duration":0.5, "lift":0.075*scale, "cruise":false, "root_delay":0.0, "depth":0.0, "peak":0.35, "flight":false, "air_entry":false, "moving":{}}
	bank.merge(options, true)
	for s in SIDES:
		bank.moving[s] = start["foot_"+s].origin.distance_to(goal["foot_"+s].origin) > 0.00001*scale or angle(rotation(start["foot_"+s]),rotation(goal["foot_"+s])) > 0.0001
	return bank

func _foot(bank: Dictionary, side: String, t: float) -> Dictionary:
	var begin: float = 0.0 if side == bank.free else bank.second_begin
	var end: float = bank.first_end if side == bank.free else 1.0
	var u = interval(t, begin, end)
	var k = cruise(u) if bank.cruise else smooth(u)
	var a: Transform3D = bank.start["foot_"+side]
	var b: Transform3D = bank.goal["foot_"+side]
	var p = a.origin.lerp(b.origin, k)
	if bank.moving[side]:
		p.z += bank.lift*pow(sin(PI*u), 2.0)
	var is_loaded = not (bank.moving[side] and u > 0.0 and u < 1.0)
	if side == bank.free and u == 0.0 and bank.start_z[side] > minf(bank.start_z.l,bank.start_z.r)+0.006*scale:
		is_loaded = false
	if u == 1.0 and bank.goal_z[side] > minf(bank.goal_z.l,bank.goal_z.r)+0.006*scale:
		is_loaded = false
	if bank.flight:
		if side == bank.support and not bank.air_entry:
			p.z += 0.02*smooth(interval(t,0.12,0.25))*(1.0-smooth(interval(t,0.8,1.0)))
		if bank.air_entry and t <= 0.0:
			is_loaded = false
	return {"transform":at(rotation(a).slerp(rotation(b),k),p), "u":u, "loaded":is_loaded}

func sample_stop(bank: Dictionary, progress: float) -> Dictionary:
	var t = clampf(progress,0.0,1.0)
	var blend = cruise(t) if bank.cruise else smooth(t)
	var root_blend = cruise(interval(t,bank.root_delay,1.0)) if bank.cruise else blend
	var rotations = {}; var anchors = {}; var feet = {}
	for n in order:
		rotations[n] = rotation(bank.start[n]).slerp(rotation(bank.goal[n]),blend)
		if parents[n] == null or n == "pelvis":
			anchors[n] = bank.start[n].origin.lerp(bank.goal[n].origin,root_blend)
	var planned: float = bank.depth*(smooth(t/bank.peak) if t <= bank.peak else 1.0-smooth((t-bank.peak)/(1.0-bank.peak)))
	anchors.pelvis.z -= planned
	for s in SIDES:
		feet[s] = _foot(bank,s,t)
		var q = rotation(feet[s].transform)
		var k = cruise(feet[s].u) if bank.cruise else smooth(feet[s].u)
		rotations["foot_"+s] = q
		for n in subtrees[s]:
			if n == "foot_"+s:
				continue
			var ar = rotation(bank.start["foot_"+s]).inverse()*rotation(bank.start[n])
			var br = rotation(bank.goal["foot_"+s]).inverse()*rotation(bank.goal[n])
			rotations[n] = q*ar.slerp(br,k)
	var sole_lift = {"l":0.0,"r":0.0}
	if not contact.is_empty():
		var fm = {}
		for s in SIDES:
			for n in subtrees[s]:
				fm[n] = feet[s].transform if n == "foot_"+s else at(rotations[n],fm[parents[n]]*offsets[n])
		var soles = heights(fm,true)
		for s in SIDES:
			var f: Dictionary = feet[s]
			if not f.loaded and f.u > 0.0 and f.u < 1.0:
				var lift = maxf(0.0,0.002*scale*pow(sin(PI*f.u),2.0)-soles[s])
				f.transform.origin.z += lift
				sole_lift[s] = lift
	var mats = rebuild(rotations,anchors)
	var lower = 0.0
	for s in SIDES:
		var hip: Vector3 = mats["thigh_"+s].origin
		var ankle: Vector3 = feet[s].transform.origin
		var radius: float = lengths["calf_"+s]+lengths["foot_"+s]-0.00001
		var h2 = pow(hip.x-ankle.x,2.0)+pow(hip.y-ankle.y,2.0)
		if h2 < radius*radius:
			lower = maxf(lower, hip.z-ankle.z-sqrt(radius*radius-h2))
	anchors.pelvis.z -= lower
	var projection = _project_reach(rotations,anchors,feet)
	var correction: Vector3 = projection.correction
	var result = _solve_legs(rotations,anchors,projection.pose,feet,bank.start,bank.goal,blend)
	mats = result.pose
	var full_lift = {"l":0.0,"r":0.0}; var iterations = 0
	if not floor_geometry.is_empty() and t > 0.0 and t < 1.0:
		for i in range(12):
			var floors = heights(mats)
			var changed = false
			for s in SIDES:
				var f: Dictionary = feet[s]
				if not f.loaded and f.u > 0.0 and f.u < 1.0 and floors[s] < -0.000001:
					var lift = -floors[s]+0.0005*scale*pow(sin(PI*f.u),2.0)
					f.transform.origin.z += lift
					full_lift[s] += lift
					changed = true
			if not changed:
				break
			iterations = i+1
			projection = _project_reach(rotations,anchors,feet)
			correction += projection.correction
			result = _solve_legs(rotations,anchors,projection.pose,feet,bank.start,bank.goal,blend)
			mats = result.pose
	if t <= 0.0:
		mats = bank.start.duplicate()
	elif t >= 1.0:
		mats = bank.goal.duplicate()
	var supports: Array = []; var target_errors = {}; var targets = {}; var stages = {}
	for s in SIDES:
		if feet[s].loaded:
			supports.append(s)
		targets[s] = feet[s].transform.origin
		stages[s] = feet[s].u
		target_errors[s] = mats["foot_"+s].origin.distance_to(targets[s])
	return {"pose":mats, "support":supports, "progress":t, "first_support":bank.support, "foot_stage":stages, "foot_targets":targets, "pelvis_lowering":lower, "planned_pelvis_lowering":planned, "pelvis_reach_correction":correction, "reach_error":result.reach_error, "foot_target_error":target_errors, "swing_sole_clearance_lift":sole_lift, "full_boot_clearance_lift":full_lift, "full_boot_floor_iterations":iterations, "full_boot_z":heights(mats)}

func make_airborne(start: Dictionary, ready: Dictionary, active_support: Array, velocity_z: float = 0.0) -> Dictionary:
	var floors = heights(start)
	var side: String = active_support[0] if not active_support.is_empty() else ("l" if floors.l <= floors.r else "r")
	var bank = {"kind":"airborne", "start":start.duplicate(), "ready":ready.duplicate(), "start_z":floors, "support":side, "free":"r" if side=="l" else "l", "velocity_z":velocity_z, "flight_duration":0.0, "duration":0.5}
	if not active_support.is_empty():
		bank.mode = "grounded_passthrough"
		bank.settle = make_stop(start,ready,side)
		return bank
	var minimum = maxf(0.0,minf(floors.l,floors.r))
	bank.mode = "low_clearance_replant" if minimum <= 0.025 else "airborne_gather"
	if bank.mode == "low_clearance_replant":
		bank.flight_duration = maxf(0.0001,(velocity_z+sqrt(velocity_z*velocity_z+2.0*9.81*minimum))/9.81)
	else:
		bank.support = "l" if start.foot_l.origin.y < start.foot_r.origin.y else "r"
		bank.free = "r" if bank.support == "l" else "l"
		bank.end_rotations = {}; bank.end_anchors = {}; bank.target_feet = {}; bank.clearances = {}
		for n in order:
			bank.end_rotations[n] = rotation(start[n]).slerp(rotation(ready[n]),0.72)
			if parents[n] == null or n == "pelvis":
				bank.end_anchors[n] = start[n].origin
		bank.end_anchors.pelvis.z = ready.pelvis.origin.z-0.065
		for s in SIDES:
			for n in subtrees[s]:
				bank.end_rotations[n] = rotation(ready[n] if s == bank.support else start[n])
			var p: Vector3 = start["foot_"+s].origin
			var desired: float = start.pelvis.origin.y+(-0.145 if s == bank.support else 0.225)
			p.y += clampf(desired-p.y,-0.12,0.12)
			p.z = ready["foot_"+s].origin.z
			bank.target_feet[s] = p
			bank.clearances[s] = 0.0 if s == bank.support else maxf(0.035,floors[s]*0.5)
	var landing = sample_air_flight(bank,1.0).pose
	if bank.mode == "airborne_gather":
		var drop = maxf(0.0,start.pelvis.origin.z-landing.pelvis.origin.z)
		var v = clampf(velocity_z,-1.2,1.2)
		var ballistic = (v+sqrt(v*v+2.0*9.81*drop))/9.81
		var reach_time: float = maxf(landing.foot_l.origin.distance_to(start.foot_l.origin),landing.foot_r.origin.distance_to(start.foot_r.origin))/1.8
		bank.flight_duration = clampf(maxf(0.14,maxf(ballistic,reach_time)),0.14,0.28)
	bank.landing = landing
	bank.settle = make_stop(landing,ready,bank.support)
	bank.duration = bank.flight_duration+0.5
	return bank

func sample_air_flight(bank: Dictionary, u: float) -> Dictionary:
	if u <= 0.0:
		return {"pose":bank.start.duplicate(),"support":[],"full_boot_z":bank.start_z,"reach_error":{"l":0.0,"r":0.0}}
	if bank.mode == "low_clearance_replant":
		var elapsed: float = u*bank.flight_duration
		var dz: float = bank.velocity_z*elapsed-0.5*9.81*elapsed*elapsed
		if u >= 1.0:
			dz = -maxf(0.0,minf(bank.start_z.l,bank.start_z.r))
		var mats: Dictionary = bank.start.duplicate()
		for n in order:
			if n == "pelvis" or is_descendant(n,"pelvis"):
				mats[n].origin.z += dz
		return {"pose":mats,"support":[],"full_boot_z":heights(mats),"reach_error":{"l":0.0,"r":0.0}}
	var k = smooth(u)
	var rotations = {}; var anchors = {}; var feet = {}; var clearances = {}
	for n in order:
		rotations[n] = rotation(bank.start[n]).slerp(bank.end_rotations[n],k)
	for n in bank.end_anchors:
		anchors[n] = bank.start[n].origin.lerp(bank.end_anchors[n],k)
	for s in SIDES:
		feet[s] = {"transform":at(rotations["foot_"+s],bank.start["foot_"+s].origin.lerp(bank.target_feet[s],k))}
		clearances[s] = lerpf(bank.start_z[s],bank.clearances[s],k)
	clearances[bank.free] += 0.018*pow(sin(PI*u),2.0)
	var result = {}; var correction = Vector3.ZERO; var horizontal_failure = false
	for i in range(12):
		var projection = _project_reach(rotations,anchors,feet,true)
		correction += projection.correction
		horizontal_failure = horizontal_failure or projection.horizontal_failure
		result = _solve_legs(rotations,anchors,projection.pose,feet,bank.start,bank.ready,k)
		var floors = heights(result.pose)
		var maximum = 0.0
		for s in SIDES:
			maximum = maxf(maximum,absf(clearances[s]-floors[s]))
		if maximum < 0.0000002:
			break
		for s in SIDES:
			feet[s].transform.origin.z += clearances[s]-floors[s]
	result.support = []
	result.full_boot_z = heights(result.pose)
	result.pelvis_reach_correction = correction
	result.horizontal_reach_fallback = horizontal_failure
	return result

func sample_airborne(bank: Dictionary, progress: float) -> Dictionary:
	var elapsed = clampf(progress,0.0,1.0)*bank.duration
	if bank.flight_duration > 0.0 and elapsed < bank.flight_duration-0.000000000001:
		var result = sample_air_flight(bank,elapsed/bank.flight_duration)
		result.kind = "airborne_brake_gather"
		return result
	var t: float = clampf((elapsed-bank.flight_duration)/0.5,0.0,1.0)
	var result = sample_stop(bank.settle,t)
	var filtered: Array = []
	for s in result.support:
		if result.full_boot_z[s] <= 0.003:
			filtered.append(s)
	result.support = filtered
	result.kind = "grounded_settle_after_airborne_brake"
	return result

func select_contact(gait: Dictionary, side: String, preferred: float) -> int:
	var best = -1; var score = INF
	var count = gait.size()
	for i in gait:
		var key = hash(gait[i])
		var floor_z: Dictionary
		if _contact_cache.has(key):
			floor_z = _contact_cache[key]
		else:
			floor_z = heights(gait[i])
			_contact_cache[key] = floor_z
		if floor_z[side] > 0.006*scale or floor_z[side] > minf(floor_z.l,floor_z.r)+0.006*scale:
			continue
		var d = absf(float(i)-preferred)
		d = minf(d,count-d)
		if d < score:
			best = int(i); score = d
	return best

func _root_delay(start: Dictionary, destination: Dictionary, support: String, distance: float, release: float) -> float:
	var f = Vector3(0,-1,0)
	var delta: Vector3 = start["thigh_"+support].origin-start["foot_"+support].origin
	var radius: float = lengths["calf_"+support]+lengths["foot_"+support]-0.00001
	var axial = delta.dot(f)
	var remaining = -axial+sqrt(maxf(0.0,axial*axial+radius*radius-delta.length_squared()))
	var available = maxf(0.0,remaining-0.02)
	var required = maxf(0.0,(destination.pelvis.origin+f*distance-start.pelvis.origin).dot(f))
	for i in range(101):
		var value = release*i/100.0
		if required*cruise(interval(release,value,1.0)) <= available:
			return value
	return release

func make_restart(start: Dictionary, gait: Dictionary, active_support: Array, source_kind: String, distance: float = 0.6) -> Dictionary:
	var side: String = ""
	var destination: int = -1
	var options = {"cruise":true,"duration":distance*1.05/4.2}
	var branch = ""
	if source_kind == "walk" or active_support.is_empty():
		if not active_support.is_empty():
			side = active_support[0]
			for s in active_support:
				if snappedf(start["foot_"+s].origin.y,0.0001) > snappedf(start["foot_"+side].origin.y,0.0001) or (is_equal_approx(snappedf(start["foot_"+s].origin.y,0.0001),snappedf(start["foot_"+side].origin.y,0.0001)) and s == "l"):
					side = s
		else:
			var incoming = "l" if start.foot_l.origin.y < start.foot_r.origin.y else "r"
			side = "r" if incoming == "l" else "l"
		destination = 16 if side == "l" else 2
		options.merge({"flight":true,"air_entry":active_support.is_empty(),"first_end":1.0,"second_begin":0.0 if active_support.is_empty() else 0.12,"root_delay":0.0},true)
		branch = "walk_origin_short_flight" if source_kind == "walk" else "current_pose_air_restart"
	else:
		side = active_support[0]
		var free = "r" if side == "l" else "l"
		destination = select_contact(gait,free,19.0 if free == "r" else 5.0)
		if destination < 0:
			destination = 16 if side == "l" else 2
		var delay = _root_delay(start,gait[destination],side,distance,0.47)
		var peak = 0.0
		var travel = Vector3(0,-distance,0)
		for i in range(513):
			var t = i/512.0
			var local_root: Vector3 = start.root.origin.lerp(gait[destination].root.origin+travel,cruise(interval(t,delay,1.0)))-travel*t
			var d: Vector3 = local_root-gait[destination].root.origin
			d.z = 0.0
			peak = maxf(peak,d.length()*1.05)
		options.first_end = 0.45; options.second_begin = 0.47
		branch = "low_lag_eased_cruise"
		if peak > 0.10:
			options.first_end = 0.35; options.second_begin = 0.37; options.depth = 0.03
			delay = minf(0.15,_root_delay(start,gait[destination],side,distance,0.37))
			branch = "early_landing_smooth_bend"
		options.root_delay = delay
	var goal = translate(gait[destination],Vector3(0,-distance,0))
	var bank = make_stop(start,goal,side,options)
	bank.kind = "restart"; bank.destination_frame = destination; bank.travel_distance = distance; bank.branch = branch
	return bank
