extends RefCounted
## Runtime pose-state solver for the selected compact A rig.
## Input displacement is actual actor motion in canonical world metres (game/1.05).
## Output bones are actor-relative global transforms, ALREADY world-heading oriented.
## This solver never writes controller position, speed, attack duration or damage clocks.
const MotionMath = preload("res://scripts/main/hd2d/rig/live_motion_math.gd")
const WORLD_SCALE = 1.05
const ATTACK_DURATION = 0.52
const GUARD_DURATION = 11.0/30.0
const CONTACT_TOLERANCE = 0.003
var math = MotionMath.new()
var manifest: Dictionary = {}
var clips: Dictionary = {}
var ready_pose: Dictionary = {}
var ready_heights: Dictionary = {}
var current_pose: Dictionary = {}
var support: Array = []
var mode = "uninitialized"
var heading = 0.0
var diagnostics: Dictionary = {}
var initialized = false
var source_kind = "run"
var phase = 0.0
var guard_progress = 0.0
var _bank: Dictionary = {}
var _bank_heading = 0.0
var _bank_elapsed = 0.0
var _bank_displacement = Vector3.ZERO
var _bank_distance = 0.0
var _bank_gait = "run"
var _previous_action = "idle"
var _previous_action_age = 0.0
var _moving = false
var _action_entry: Dictionary = {}
var _action_entry_age = 0.0
var _action_heading = 0.0
var _action_entry_displacement = Vector3.ZERO
var _recovery_age = -1.0
var _last_pelvis_z = 0.0
var _pelvis_velocity_z = 0.0
var _integer_gaits: Dictionary = {}
var _last_support: String = ""
var _full_action_source = false
var _layer_entry: Dictionary = {}
var _layer_elapsed = 0.0
var _recovery_entry: Dictionary = {}
var _recovery_full_source = false
var _upper_return_entry: Dictionary = {}
var _upper_return_age = -1.0

func initialize(path: String = "res://assets/hd2d/live_compact/runtime_model.json") -> bool:
	if not FileAccess.file_exists(path):
		push_error("Live compact runtime model is missing: "+path)
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return false
	manifest = data
	math.initialize(data.model)
	ready_pose = MotionMath.from_portable(data.ready)
	ready_heights = math.heights(ready_pose)
	for name in data.clips:
		var info: Dictionary = data.clips[name].duplicate(true)
		var clip_path = path.get_base_dir().path_join(str(info.file))
		if not FileAccess.file_exists(clip_path):
			push_error("Live compact clip is missing: "+clip_path)
			return false
		var bytes = FileAccess.get_file_as_bytes(clip_path)
		info.values = bytes.to_float32_array()
		if info.values.size() != int(info.frame_count)*math.order.size()*7:
			push_error("Live compact clip has invalid float count: "+name)
			return false
		clips[name] = info
	if clips.has("recovery"):
		clips.attack_recovery = clips.recovery
	for required in ["walk","run","attack","guard"]:
		if not clips.has(required):
			push_error("Missing live clip: "+required)
			return false
	initialized = true
	for gait in ["walk","run"]:
		_integer_gaits[gait] = {}
		for i in int(clips[gait].source_frames):
			_integer_gaits[gait][i] = sample_clip(gait,float(i))
	for gait in ["walk","run"]:
		math.select_contact(_integer_gaits[gait],"l",0.0)
	reset()
	return true

func reset(desired_heading: float = 0.0) -> void:
	current_pose = MotionMath.rotate_pose(ready_pose,desired_heading)
	support = math.loaded(current_pose) if initialized else []
	mode = "ready" if initialized else "uninitialized"
	heading = desired_heading
	source_kind = "run"
	phase = 0.0
	guard_progress = 0.0
	_bank.clear()
	_bank_elapsed = 0.0
	_bank_distance = 0.0
	_bank_displacement = Vector3.ZERO
	_previous_action = "idle"
	_previous_action_age = 0.0
	_moving = false
	_action_entry.clear()
	_recovery_age = -1.0
	_last_pelvis_z = current_pose.pelvis.origin.z if not current_pose.is_empty() else 0.0
	_pelvis_velocity_z = 0.0
	_last_support = ""
	_full_action_source = false
	_layer_entry.clear()
	_layer_elapsed = 0.0
	_recovery_entry.clear()
	_recovery_full_source = false
	_upper_return_entry.clear()
	_upper_return_age = -1.0
	diagnostics = {}

func _frame_pose(info: Dictionary, index: int) -> Dictionary:
	var rotations = {}; var anchors = {}
	var values: PackedFloat32Array = info.values
	var base = index*math.order.size()*7
	for i in math.order.size():
		var offset = base+i*7
		var n: String = math.order[i]
		rotations[n] = Quaternion(values[offset],values[offset+1],values[offset+2],values[offset+3]).normalized()
		if math.parents[n] == null or n == "pelvis":
			anchors[n] = Vector3(values[offset+4],values[offset+5],values[offset+6])
	return math.rebuild(rotations,anchors)

## Gaits accept source-frame positions; non-loop clips accept normalized phase.
func sample_clip(name: String, position: float) -> Dictionary:
	if not clips.has(name):
		return ready_pose.duplicate()
	var info: Dictionary = clips[name]
	var count: int = info.frame_count
	var looping: bool = info.get("loop",false)
	var x = position
	var coordinates: Array = info.get("sample_source_frames",[]) if looping else info.get("sample_phases",[])
	if looping:
		x = fposmod(x,float(info.source_frames))
	else:
		x = clampf(x,0.0,1.0)
	var index = 0; var weight = 0.0
	if coordinates.size() == count:
		var lo = 0; var hi = count-1
		while hi-lo > 1:
			var middle = (lo+hi)/2
			if float(coordinates[middle]) <= x:
				lo = middle
			else:
				hi = middle
		index = lo
		weight = clampf((x-float(coordinates[lo]))/maxf(0.00000001,float(coordinates[hi])-float(coordinates[lo])),0.0,1.0)
	else:
		var normalized = x/float(info.source_frames) if looping else x
		var f = normalized*(count-1)
		index = mini(count-2,int(floor(f)))
		weight = f-index
	if weight <= 0.00000001:
		return _frame_pose(info,index)
	if weight >= 0.99999999:
		return _frame_pose(info,index+1)
	return math.blend_pose(_frame_pose(info,index),_frame_pose(info,index+1),weight)

func _begin_bank(bank: Dictionary, yaw: float, gait: String = "run") -> void:
	_bank = bank
	_bank_heading = yaw
	_bank_elapsed = 0.0
	_bank_displacement = Vector3.ZERO
	_bank_distance = 0.0
	_bank_gait = gait

func _start_settle(start: Dictionary, yaw: float) -> void:
	var local = MotionMath.rotate_pose(start,-yaw)
	var active = _validated_support(local,support)
	var bank = math.make_airborne(local,ready_pose,active,_pelvis_velocity_z)
	_begin_bank(bank,yaw)
	mode = "settle" if bank.flight_duration == 0.0 else "airborne_brake"

func _validated_support(pose: Dictionary, declared: Array) -> Array:
	var floor_z = math.heights(pose)
	var valid: Array = []
	for s in declared:
		if floor_z[s] <= CONTACT_TOLERANCE:
			valid.append(s)
	return valid

func _start_restart(start: Dictionary, yaw: float, gait: String, speed_game: float) -> void:
	var local = MotionMath.rotate_pose(start,-yaw)
	var active = _validated_support(local,support)
	# Preserve the still-loaded original support during the double-support window.
	if _last_support in active and active.size() == 2 and source_kind != "walk":
		active = [_last_support]
	var bank: Dictionary
	if gait == "run":
		bank = math.make_restart(local,_integer_gaits.run,active,source_kind)
	else:
		# Slow analog starts use measured walk destinations and ACTUAL travel, never
		# the fixed-speed 0.63 game metre full-run prototype.
		var side: String = active[0] if not active.is_empty() else ("l" if local.foot_l.origin.y < local.foot_r.origin.y else "r")
		var free = "r" if side == "l" else "l"
		var destination = math.select_contact(_integer_gaits.walk,free,8.0 if free == "l" else 24.0)
		if destination < 0:
			destination = 8 if free == "l" else 24
		var distance = clampf(speed_game*0.24/WORLD_SCALE,0.035,0.48)
		var goal = MotionMath.translate(_integer_gaits.walk[destination],Vector3(0,-distance,0))
		bank = math.make_stop(local,goal,side,{"cruise":true,"first_end":0.45,"second_begin":0.47,"duration":distance*WORLD_SCALE/maxf(speed_game,0.01)})
		bank.kind = "restart"; bank.destination_frame = destination; bank.travel_distance = distance; bank.branch = "resolved_distance_slow_walk"
		if active.is_empty():
			bank.air_entry = true; bank.flight = true; bank.first_end = 1.0; bank.second_begin = 0.0
	_begin_bank(bank,yaw,gait)
	if gait == "walk":
		source_kind = "walk"
	mode = "restart"

func _sample_active_bank(delta: float, displacement: Vector3) -> Dictionary:
	_bank_elapsed += delta
	_bank_displacement += displacement
	_bank_distance += Vector2(displacement.x,displacement.y).length()
	var progress: float
	var result: Dictionary
	mode = "restart" if _bank.kind == "restart" else ("airborne_brake" if _bank_elapsed < _bank.flight_duration else "settle")
	if _bank.kind == "restart":
		progress = clampf(_bank_distance/_bank.travel_distance,0.0,1.0)
		result = math.sample_stop(_bank,progress)
	else:
		progress = clampf(_bank_elapsed/_bank.duration,0.0,1.0)
		result = math.sample_airborne(_bank,progress)
	result.pose = MotionMath.translate(MotionMath.rotate_pose(result.pose,_bank_heading),-_bank_displacement)
	result.bank_progress = progress
	result.bank_kind = _bank.kind
	if _bank.has("branch"):
		result.branch = _bank.branch
	if progress >= 1.0:
		if _bank.kind == "restart":
			var excess: float = maxf(0.0,_bank_distance-_bank.travel_distance)
			var stride: float = clips[_bank_gait].get("stride_game_m",clips[_bank_gait].get("game_stride_m",1.0))
			phase = float(_bank.destination_frame)+excess*WORLD_SCALE/stride*float(clips[_bank_gait].source_frames)
			result.pose = MotionMath.rotate_pose(sample_clip(_bank_gait,phase),_bank_heading)
			result.full_boot_z = math.heights(result.pose)
			result.support = _source_support(_bank_gait,phase,result.full_boot_z)
			source_kind = _bank_gait
			mode = "locomotion"
		else:
			mode = "ready"
		_bank = {}
	return result

func _support_from_floors(floors: Dictionary) -> Array:
	var result: Array = []
	for s in ["l","r"]:
		if floors[s] <= CONTACT_TOLERANCE:
			result.append(s)
	return result

func _source_semantic(kind: String, frame: float, side: String) -> Dictionary:
	# Exact frozen CompactGaitContact.semantic law; geometric height is a separate
	# necessary condition. A skimming swing toe is not an extra loaded support.
	var count = 28.0 if kind == "run" else 32.0
	var local = fposmod(frame-(0.0 if side == "l" else count/2.0),count)
	if kind == "run":
		if local >= 2.0 and local <= 5.0: return {"stage":"core","weight":1.0}
		if local > 1.0 and local < 2.0: return {"stage":"landing","weight":MotionMath.smooth(local-1.0)}
		if local > 5.0 and local < 6.0: return {"stage":"toeoff","weight":1.0-MotionMath.smooth(local-5.0)}
		return {"stage":"flight_or_swing","weight":0.0}
	if local >= 4.0 and local <= 18.0: return {"stage":"core","weight":1.0}
	if local < 4.0: return {"stage":"heel_landing","weight":MotionMath.smooth(local/4.0)}
	if local > 18.0 and local < 21.0: return {"stage":"toeoff","weight":1.0-MotionMath.smooth((local-18.0)/3.0)}
	return {"stage":"swing","weight":0.0}

func _source_support(kind: String, frame: float, floors: Dictionary) -> Array:
	var eligible = _support_from_floors(floors)
	if eligible.is_empty(): return []
	var selected: String = eligible[0]
	for s in eligible:
		var weight: float = _source_semantic(kind,frame,s).weight
		var previous: float = _source_semantic(kind,frame,selected).weight
		if weight > previous or (is_equal_approx(weight,previous) and floors[s] < floors[selected]): selected = s
	return [selected]

func _overlay_upper(base: Dictionary, action_pose: Dictionary, amount: float) -> Dictionary:
	# Upper-body source rotations remain hierarchical. Pelvis/legs, world anchors
	# and actual movement remain the contact-aware locomotion solution.
	var out: Dictionary = base.duplicate()
	for n in math.order:
		if n in ["root","pelvis"] or n.begins_with("thigh_") or n.begins_with("calf_") or n.begins_with("foot_") or n.begins_with("ball_"):
			continue
		if math.is_descendant(n,"thigh_l") or math.is_descendant(n,"thigh_r"):
			continue
		var p = math.parents[n]
		if p == null:
			continue
		var current_local = MotionMath.rotation(base[p]).inverse()*MotionMath.rotation(base[n])
		var action_local = MotionMath.rotation(action_pose[p]).inverse()*MotionMath.rotation(action_pose[n])
		var q = MotionMath.rotation(out[p])*current_local.slerp(action_local,amount)
		out[n] = MotionMath.at(q,out[p]*math.offsets[n])
	return out

func step(delta: float, actor_delta_canonical: Vector3, desired_heading: float, action: String = "idle", action_age: float = 0.0, speed_game: float = 0.0) -> Dictionary:
	if not initialized:
		return {"pose":{},"support":[],"mode":"uninitialized","heading":0.0,"diagnostics":{}}
	var started = Time.get_ticks_usec()
	var dt = maxf(0.0,delta)
	var displacement = actor_delta_canonical if actor_delta_canonical.is_finite() else Vector3.ZERO
	var distance = Vector2(displacement.x,displacement.y).length()
	var actual_speed = distance*WORLD_SCALE/maxf(dt,0.000001)
	if speed_game <= 0.0:
		speed_game = actual_speed
	var moving_now = distance > 0.0000001
	var desired_gait = "run" if speed_game > 2.0 else "walk"
	var yaw = desired_heading if is_finite(desired_heading) else heading
	var turned = absf(wrapf(yaw-heading,-PI,PI)) > 0.001
	var changed_action = action != _previous_action or (action == "attack" and action_age+0.05 < _previous_action_age)
	var old_pose = current_pose.duplicate()
	# This shifted current pose is the exact previous visible WORLD pose relative
	# to the new actor origin. New banks never discard its root offset or foot yaw.
	var at_new_origin = MotionMath.translate(current_pose,-displacement)
	var result: Dictionary = {}
	var previous_guard_progress = guard_progress
	if action == "guard":
		guard_progress = minf(1.0,guard_progress+dt/GUARD_DURATION)
	else:
		guard_progress = maxf(0.0,guard_progress-dt/GUARD_DURATION)
	if (previous_guard_progress > 0.0 and guard_progress <= 0.0) or (_previous_action == "attack" and action in ["dash","hurt"]):
		_upper_return_entry = current_pose.duplicate()
		_upper_return_age = 0.0
	if changed_action and action in ["attack","guard"] and not (action == "guard" and mode == "guard_release"):
		_upper_return_age = -1.0
		_layer_entry = current_pose.duplicate()
		_layer_elapsed = 0.0
		_full_action_source = not moving_now and _bank.is_empty() and mode == "ready"
	_layer_elapsed += dt
	if moving_now or not _bank.is_empty():
		_full_action_source = false
	if changed_action and action == "attack":
		_action_entry = at_new_origin.duplicate()
		_action_entry_age = action_age
		_action_heading = yaw
		_action_entry_displacement = Vector3.ZERO
		_recovery_age = -1.0
		guard_progress = 0.0
	elif _previous_action == "attack" and action == "idle":
		_recovery_age = 0.0
		_recovery_entry = current_pose.duplicate()
		_recovery_full_source = _full_action_source and not moving_now and _bank.is_empty() and _previous_action_age >= 0.50
	elif action in ["guard","dash","hurt"]:
		# A newer explicit action replaces the old recovery. It must never resume
		# behind a later guard release.
		_recovery_age = -1.0
		_recovery_full_source = false
	if changed_action and action in ["attack","guard"] and not moving_now and _bank.is_empty() and mode not in ["ready","guard_release"]:
		_start_settle(current_pose,yaw)
	if _previous_action == "attack" and action == "idle" and not moving_now and _bank.is_empty() and not _recovery_full_source:
		_start_settle(current_pose,yaw)
	if moving_now:
		if not _moving or turned or (_bank.is_empty() and desired_gait != source_kind):
			_start_restart(current_pose,yaw,desired_gait,speed_game)
			result = _sample_active_bank(dt,displacement)
		else:
			if not _bank.is_empty():
				result = _sample_active_bank(dt,displacement)
			else:
				var stride: float = clips[desired_gait].get("stride_game_m",clips[desired_gait].get("game_stride_m",1.0))
				phase = fposmod(phase+distance*WORLD_SCALE/stride*float(clips[desired_gait].source_frames),float(clips[desired_gait].source_frames))
				var pose = MotionMath.rotate_pose(sample_clip(desired_gait,phase),yaw)
				var floors = math.heights(pose)
				result = {"pose":pose,"support":_source_support(desired_gait,phase,floors),"full_boot_z":floors}
				mode = "locomotion"
				source_kind = desired_gait
	else:
		if _moving or turned:
			_start_settle(current_pose,yaw)
		if not _bank.is_empty():
			result = _sample_active_bank(dt,displacement)
		else:
			var pose = MotionMath.rotate_pose(ready_pose,yaw)
			result = {"pose":pose,"support":_support_from_floors(ready_heights),"full_boot_z":ready_heights}
			mode = "ready"
	current_pose = result.pose
	if turned or not _bank.is_empty():
		_full_action_source = false
	support = result.get("support",[]).duplicate()
	var pose_floor_changed = false
	if result.has("first_support") and result.first_support in support:
		_last_support = result.first_support
	elif not support.is_empty():
		_last_support = support[0]
	if action == "attack":
		var attack_pose = MotionMath.rotate_pose(sample_clip("attack",clampf(action_age/ATTACK_DURATION,0.0,1.0)),yaw)
		var layer_pose = math.blend_pose(_layer_entry,attack_pose,MotionMath.smooth(_layer_elapsed/0.10)) if not _layer_entry.is_empty() else attack_pose
		current_pose = attack_pose if _full_action_source else _overlay_upper(current_pose,layer_pose,1.0)
		pose_floor_changed = _full_action_source
		mode = "attack_moving" if moving_now else ("attack_settling" if not _bank.is_empty() else "attack")
	elif guard_progress > 0.0:
		var guard_pose = MotionMath.rotate_pose(sample_clip("guard",guard_progress),yaw)
		var layer_pose = math.blend_pose(_layer_entry,guard_pose,MotionMath.smooth(_layer_elapsed/0.10)) if not _layer_entry.is_empty() else guard_pose
		current_pose = guard_pose if _full_action_source else _overlay_upper(current_pose,layer_pose,1.0)
		pose_floor_changed = _full_action_source
		mode = "guard_moving" if moving_now else ("guard" if action == "guard" else "guard_release")
	elif _recovery_age >= 0.0 and clips.has("attack_recovery"):
		_recovery_age += dt
		var target = MotionMath.rotate_pose(sample_clip("attack_recovery",clampf(_recovery_age/0.60,0.0,1.0)),yaw)
		if moving_now or not _bank.is_empty():
			_recovery_full_source = false
		if _recovery_full_source:
			# Pure stationary source cut/recovery remains the complete sampled pose.
			current_pose = target
			pose_floor_changed = true
		else:
			var recovery_layer = math.blend_pose(_recovery_entry,target,MotionMath.smooth(_recovery_age/0.10))
			current_pose = _overlay_upper(current_pose,recovery_layer,1.0)
		mode = "attack_recovery_moving" if moving_now else ("attack_recovery_settling" if not _bank.is_empty() else "attack_recovery")
		if _recovery_age >= 0.60:
			_recovery_age = -1.0
			if moving_now:
				_upper_return_entry = current_pose.duplicate()
				_upper_return_age = 0.0
	else:
		_recovery_age = -1.0
	if action != "attack" and guard_progress <= 0.0 and _upper_return_age >= 0.0:
		current_pose = _overlay_upper(current_pose,_upper_return_entry,1.0-MotionMath.smooth(_upper_return_age/0.10))
		_upper_return_age += dt
		if _upper_return_age >= 0.10:
			_upper_return_age = -1.0
	if action in ["dash","hurt"]:
		while mode.begins_with("dash_") or mode.begins_with("hurt_"):
			mode = mode.substr(mode.find("_")+1)
		mode = action+"_"+mode
	heading = yaw
	_moving = moving_now
	_previous_action = action
	_previous_action_age = action_age
	if dt > 0.0:
		_pelvis_velocity_z = (current_pose.pelvis.origin.z-_last_pelvis_z)/dt
	_last_pelvis_z = current_pose.pelvis.origin.z
	var max_step = 0.0
	for n in math.order:
		max_step = maxf(max_step,current_pose[n].origin.distance_to(old_pose[n].origin))
	var final_floors = math.heights(current_pose) if pose_floor_changed else result.get("full_boot_z",ready_heights)
	var final_support: Array = []
	for s in support:
		if final_floors[s] <= CONTACT_TOLERANCE:
			final_support.append(s)
	support = final_support
	diagnostics = result.duplicate()
	diagnostics.erase("pose")
	diagnostics.merge({"mode":mode,"source_kind":source_kind,"source_frame":phase,"source_semantics":{"l":_source_semantic(source_kind,phase,"l"),"r":_source_semantic(source_kind,phase,"r")},"source_semantics_scope":"source clip only; transition support comes from current bank", "heading":heading,"guard_progress":guard_progress,"actor_delta":displacement,"actual_speed_game":actual_speed,"pose_max_local_step_m":max_step,"root_offset_m":current_pose.root.origin.length(),"full_boot_z":final_floors,"solve_us":Time.get_ticks_usec()-started,"runtime_scope":"current-pose C0 replanning; no C1 or arbitrary-input visual acceptance claimed"},true)
	return {"pose":current_pose,"support":support,"mode":mode,"heading":heading,"diagnostics":diagnostics}
