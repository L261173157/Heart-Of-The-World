extends RefCounted
## Presentation-only forehand retargeting. Controller and live solver stay intact.
## Combat pelvis/upper body share one mature source phase; the current complete
## foot/ball subtrees and root transform are copied exactly from the live solver.
const MotionMath = preload("res://scripts/main/hd2d/rig/live_motion_math.gd")
const CarryPose = preload("res://scripts/main/hd2d/rig/upright_sword_pose.gd")
const ARM := ["upperarm_r", "lowerarm_r", "hand_r"]
const ATTACK_DURATION := 0.52
const HIT_BEGIN := 0.14
const HIT_END := 0.28
const ENTRY_SECONDS := 0.10
const UPPER_EXIT_ANGULAR_SPEED := 1200.0*PI/180.0
const ATTACK_ENTRY_SECONDS := 0.12
const RETURN_SECONDS := 0.60
const RETURN_CARRY_BEGIN := 0.18
const SOURCE_ARM_PATH := "res://assets/hd2d/live_forehand/source_arm_motion.json"
const SOURCE_BODY_DIRECTORY := "res://assets/hd2d/live_compact/"
var math = MotionMath.new()
var carry = CarryPose.new()
var initialized := false
var source_arm_clips: Dictionary = {}
var source_body_clips: Dictionary = {}
var changed_bones: Array = []
var immutable_bones: Array = []
var body_bones: Array = []
var upper_bones: Array = []
var arm_bones: Array = []
var hand_descendants: Array = []
var current_pose: Dictionary = {}
var diagnostics: Dictionary = {}
var remount_report: Dictionary = {}
var _previous_state := "idle"
var _previous_age := 0.0
var _previous_heading := 0.0
var _previous_family := "carry"
var _transition_age := ENTRY_SECONDS
var _transition_duration := ENTRY_SECONDS
var _transition_serial := 0
var _entry_local: Dictionary = {}
var _last_target_local: Dictionary = {}
var _entry_pelvis_offset := Vector3.ZERO
var _previous_base_pelvis := Vector3.ZERO
var _recovery_age := -1.0
var _exit_active := false
var _exit_elapsed := 0.0
var _upper_exit_active := false
var _upper_exit_age := 0.0
var _upper_exit_remaining := 0.0
var _upper_exit_alpha := 1.0
var _upper_exit_handover_error := 0.0
var _body_active := false
var _reach_correction := Vector3.ZERO
var _reach_error := 0.0

func initialize(manifest: Dictionary) -> bool:
	initialized = carry.initialize(manifest)
	if not initialized: return false
	math.initialize(manifest.model)
	if not FileAccess.file_exists(SOURCE_ARM_PATH):
		initialized = false
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(SOURCE_ARM_PATH))
	if not data is Dictionary or not data.has("clips"):
		initialized = false
		return false
	source_arm_clips = data.clips
	for required in ["Sword_Regular_B","Sword_Regular_B_Rec"]:
		if not source_arm_clips.has(required):
			initialized = false
			return false
	for name in ["attack","recovery","guard"]:
		var info: Dictionary = manifest.clips[name].duplicate(true)
		var path := SOURCE_BODY_DIRECTORY.path_join(str(info.file))
		if not FileAccess.file_exists(path):
			initialized = false
			return false
		info.values = FileAccess.get_file_as_bytes(path).to_float32_array()
		if info.values.size() != int(info.frame_count)*math.order.size()*7:
			initialized = false
			return false
		source_body_clips[name] = info
	hand_descendants = carry.hand_descendants.duplicate()
	arm_bones = ARM.duplicate()
	arm_bones.append_array(hand_descendants)
	immutable_bones = ["root"]
	for side in ["l","r"]: immutable_bones.append_array(math.subtrees[side])
	body_bones.clear()
	for n in math.order:
		if n not in immutable_bones: body_bones.append(n)
	upper_bones=body_bones.filter(func(n): return n not in ["pelvis","thigh_l","thigh_r","calf_l","calf_r"])
	changed_bones = arm_bones.duplicate()
	current_pose.clear()
	diagnostics.clear()
	return true

func remount_model(rig: Node3D) -> Dictionary:
	remount_report = carry.remount_model(rig)
	return remount_report.duplicate(true)

func reset(pose: Dictionary, heading: float = 0.0) -> Dictionary:
	current_pose = carry.adapt(pose,heading) if initialized else pose.duplicate()
	_previous_state = "idle"
	_previous_age = 0.0
	_previous_heading = heading
	_previous_family = "carry"
	_transition_age = ENTRY_SECONDS
	_transition_duration = ENTRY_SECONDS
	_transition_serial = 0
	_entry_local.clear()
	_last_target_local.clear()
	_entry_pelvis_offset = Vector3.ZERO
	_previous_base_pelvis = pose.pelvis.origin
	_recovery_age = -1.0
	_exit_active = false
	_exit_elapsed = 0.0
	_upper_exit_active = false
	_upper_exit_age = 0.0
	_upper_exit_remaining = 0.0
	_upper_exit_alpha = 1.0
	_body_active = false
	_reach_correction = Vector3.ZERO
	_reach_error = 0.0
	changed_bones = arm_bones.duplicate()
	diagnostics = {"family":"carry","motion_family":"carry","carry_weight":1.0,
		"transition_weight":0.0,"changed_bones":changed_bones.duplicate(),
		"immutable_bones":immutable_bones.duplicate(),"transition_serial":0}
	return current_pose.duplicate()

func _quaternion(values: Array) -> Quaternion:
	return Quaternion(values[0],values[1],values[2],values[3]).normalized()

func _source_timing(state: String, age: float) -> Dictionary:
	if state != "attack": return {}
	if age <= .08: return {"clip":"Sword_Regular_B","phase":.45}
	if age > .34: return {"clip":"Sword_Regular_B_Rec","phase":.45*clampf((age-.34)/.18,0.0,1.0)}
	var knots := [[.08,.45],[.14,.472],[.15,.475],[.17,.478],[.22,.53],[.34,1.0]]
	for i in knots.size()-1:
		if age <= knots[i+1][0]:
			return {"clip":"Sword_Regular_B","phase":lerpf(knots[i][1],knots[i+1][1],(age-knots[i][0])/(knots[i+1][0]-knots[i][0]))}
	return {"clip":"Sword_Regular_B","phase":1.0}

func _raw_rotations(clip: String, phase: float) -> Dictionary:
	var rows: Array = source_arm_clips[clip].rows
	var x := clampf(phase,0.0,1.0)*float(rows.size()-1)
	var index := mini(rows.size()-2,int(floor(x)))
	var weight := x-float(index)
	var out := {}
	for n in ["clavicle_r","upperarm_r","lowerarm_r","hand_r"]:
		out[n] = _quaternion(rows[index]["global"][n]).slerp(_quaternion(rows[index+1]["global"][n]),weight)
	return out

func _body_frame(info: Dictionary, index: int) -> Dictionary:
	var rotations := {};var anchors := {}
	var values: PackedFloat32Array = info.values
	var offset: int = index*math.order.size()*7
	for i in math.order.size():
		var n: String = math.order[i]
		var j: int = offset+i*7
		rotations[n] = Quaternion(values[j],values[j+1],values[j+2],values[j+3]).normalized()
		if math.parents[n] == null or n == "pelvis": anchors[n] = Vector3(values[j+4],values[j+5],values[j+6])
	return math.rebuild(rotations,anchors)

func _body_sample(kind: String, phase: float) -> Dictionary:
	var info: Dictionary = source_body_clips[kind]
	var xs: Array = info.sample_phases
	var x := clampf(phase,0.0,1.0)
	var lo := 0;var hi := xs.size()-1
	while hi-lo > 1:
		var mid := (lo+hi)/2
		if float(xs[mid]) <= x: lo=mid
		else: hi=mid
	var weight := clampf((x-float(xs[lo]))/maxf(.00000001,float(xs[hi])-float(xs[lo])),0.0,1.0)
	return math.blend_pose(_body_frame(info,lo),_body_frame(info,hi),weight)

## Existing planted source supplies its mature 28-degree soft-capped torso and
## matching pelvis/left arm. Remove only the old mounting's 12/8-degree sword
## corrections. Apply the SAME source upright rotation to the clean raw arm.
func _coherent_source(clip: String, phase: float, heading: float) -> Dictionary:
	var p := clampf(phase,0.0,1.0)
	var sampled: Dictionary
	if clip == "Sword_Regular_B":
		var old_age := .14+(p-.20)*(.14/.42) if p <= .62 else .28+(p-.62)*(.06/.38)
		sampled = _body_sample("attack",old_age/ATTACK_DURATION)
	elif p <= .45:
		sampled = _body_sample("attack",(.34+p*.18/.45)/ATTACK_DURATION)
	else:
		sampled = _body_sample("recovery",(p-.45)/.55)
	var clean := _raw_rotations(clip,p)
	if clip == "Sword_Regular_B_Rec" and p < .08:
		var finish := _raw_rotations("Sword_Regular_B",1.0)
		for n in clean: clean[n] = finish[n].slerp(clean[n],MotionMath.smooth(p/.08))
	var upright: Quaternion = (MotionMath.rotation(sampled.clavicle_r)*clean.clavicle_r.inverse()).normalized()
	var rotations := {};var anchors := {}
	for n in math.order:
		rotations[n] = (upright*clean[n]).normalized() if n in ARM else MotionMath.rotation(sampled[n])
		if math.parents[n] == null or n == "pelvis": anchors[n] = sampled[n].origin
	var out: Dictionary = math.rebuild(rotations,anchors)
	return MotionMath.rotate_pose(out,heading)

## Use the mature guard's joint shape as the exit goal, rather than pursuing
## the legacy action-layer's temporary opposite-heading quaternion mixture.
func _guard_carry(base: Dictionary,heading: float,progress: float) -> Dictionary:
	var source:=_body_sample("guard",progress)
	var out:=base.duplicate()
	for n in math.order:
		if n not in upper_bones: continue
		var parent: String=math.parents[n]
		out[n]=MotionMath.at(MotionMath.rotation(out[parent])*_local(source,n),out[parent]*math.offsets[n])
	return carry.adapt(out,heading)

func _local(pose: Dictionary, n: String) -> Quaternion:
	return (MotionMath.rotation(pose[math.parents[n]]).inverse()*MotionMath.rotation(pose[n])).normalized()

func _preserve_grip(base: Dictionary, output: Dictionary) -> Dictionary:
	var delta: Transform3D = output.hand_r*base.hand_r.affine_inverse()
	for n in hand_descendants: output[n] = delta*base[n]
	return output

func _blend_targets(a: Dictionary,b: Dictionary,weight: float,selected: Array) -> Dictionary:
	if weight <= 0.0: return a.duplicate()
	if weight >= 1.0: return b.duplicate()
	var out := a.duplicate()
	for n in math.order:
		if n not in selected: continue
		var parent: String = math.parents[n]
		var q := _local(a,n).slerp(_local(b,n),weight)
		out[n] = MotionMath.at(MotionMath.rotation(out[parent])*q,out[parent]*math.offsets[n])
	if "pelvis" in selected: out.pelvis.origin = a.pelvis.origin.lerp(b.pelvis.origin,weight)
	# Rebuild children once if the free pelvis anchor was interpolated.
	if "pelvis" in selected:
		for n in math.order:
			if n == "pelvis" or n not in selected: continue
			out[n].origin = out[math.parents[n]]*math.offsets[n]
	return out

func _begin(target: Dictionary,selected: Array,duration: float) -> void:
	_entry_local.clear();_last_target_local.clear()
	_transition_age=0.0;_transition_duration=duration;_transition_serial+=1
	# The source bank already handles world foot contact and actor motion.
	# Decay only our prior display offset; never world-lock the pelvis again.
	_entry_pelvis_offset=current_pose.pelvis.origin-_previous_base_pelvis
	for n in selected:
		var parent: String = math.parents[n]
		var source_parent: Dictionary = current_pose if parent in selected else target
		_entry_local[n]=(MotionMath.rotation(source_parent[parent]).inverse()*MotionMath.rotation(current_pose[n])).normalized()
		var to := _local(target,n)
		if _entry_local[n].dot(to)<0.0: to=-to
		_last_target_local[n]=to

func _interpolate(base: Dictionary,target: Dictionary,weight: float,selected: Array) -> Dictionary:
	if weight >= 1.0 or _entry_local.is_empty(): return target.duplicate()
	var out:=base.duplicate()
	for n in math.order:
		if n not in selected: continue
		var parent: String=math.parents[n]
		var to:=_local(target,n)
		if _last_target_local[n].dot(to)<0.0: to=-to
		_last_target_local[n]=to
		var q: Quaternion=_entry_local[n].slerpni(to,weight).normalized()
		out[n]=MotionMath.at(MotionMath.rotation(out[parent])*q,out[parent]*math.offsets[n])
		if n=="pelvis": out[n].origin=target[n].origin+_entry_pelvis_offset*(1.0-weight)
	return out

## Follow source joint-local shapes from the actual current pose. A single
## shared interpolation fraction is bounded by the resulting GLOBAL angular
## movement, avoiding both independent world-rotation joint distortion and the
## static-entry parent/child catch-up multiplication. Core source attacks are
## never filtered. Lower-body exit remains independently bounded.
func _upper_exit_trial(previous: Dictionary,target: Dictionary,out: Dictionary,alpha: float) -> Dictionary:
	var rotations: Dictionary={}
	var maximum:=0.0
	for n in math.order:
		if n not in upper_bones: continue
		var parent: String=math.parents[n]
		var parent_q: Quaternion=rotations[parent] if rotations.has(parent) else MotionMath.rotation(out[parent])
		var rotation: Quaternion=(parent_q*_local(previous,n).slerp(_local(target,n),alpha)).normalized()
		rotations[n]=rotation
		maximum=maxf(maximum,MotionMath.angle(MotionMath.rotation(previous[n]),rotation))
	return {"rotations":rotations,"maximum":maximum}

func _follow_upper_exit(previous: Dictionary,target: Dictionary,out: Dictionary,dt: float,event: bool) -> Dictionary:
	if event:
		# _interpolate already captured exact GLOBAL current orientation, including
		# compensation for a changed authoritative pelvis parent on this event.
		_upper_exit_alpha=0.0
		_upper_exit_remaining=0.0
		for n in upper_bones:
			_upper_exit_remaining=maxf(_upper_exit_remaining,MotionMath.angle(MotionMath.rotation(out[n]),MotionMath.rotation(target[n])))
		return out
	var zero:=_upper_exit_trial(previous,target,out,0.0)
	var allowance:=maxf(UPPER_EXIT_ANGULAR_SPEED*dt,float(zero.maximum))
	var chosen:=_upper_exit_trial(previous,target,out,1.0)
	_upper_exit_alpha=1.0
	if float(chosen.maximum)>allowance:
		var lo:=0.0;var hi:=1.0
		for i in 12:
			var middle:float=(lo+hi)*.5
			var trial:=_upper_exit_trial(previous,target,out,middle)
			if float(trial.maximum)<=allowance: lo=middle
			else: hi=middle
		_upper_exit_alpha=lo;chosen=_upper_exit_trial(previous,target,out,lo)
	_upper_exit_remaining=0.0
	for n in math.order:
		if n not in upper_bones: continue
		var rotation: Quaternion=chosen.rotations[n]
		out[n]=MotionMath.at(rotation,out[math.parents[n]]*math.offsets[n])
		_upper_exit_remaining=maxf(_upper_exit_remaining,MotionMath.angle(rotation,MotionMath.rotation(target[n])))
	return out

## Lock complete original foot transforms, including toe orientation. Only hip/
## knee articulation is solved; no floor offset, controller move or foot slide.
func _lock_feet(base: Dictionary,desired: Dictionary) -> Dictionary:
	var rotations: Dictionary={};var anchors: Dictionary={};var feet: Dictionary={}
	for n in math.order:
		rotations[n]=MotionMath.rotation(base[n] if n in immutable_bones else desired[n])
		if math.parents[n]==null: anchors[n]=base[n].origin
		elif n=="pelvis": anchors[n]=desired[n].origin
	for side in ["l","r"]: feet[side]={"transform":base["foot_"+side]}
	var projected: Dictionary=math._project_reach(rotations,anchors,feet)
	var solved: Dictionary=math._solve_legs(rotations,anchors,projected.pose,feet,base,base,0.0)
	_reach_correction=projected.correction
	_reach_error=maxf(solved.reach_error.l,solved.reach_error.r)
	var out: Dictionary=solved.pose
	for n in immutable_bones: out[n]=base[n]
	return _preserve_grip(base,out)

func step(pose: Dictionary,heading: float,state: String,state_age: float,delta: float,solver_result: Dictionary={}) -> Dictionary:
	if not initialized or pose.is_empty(): return pose.duplicate()
	if current_pose.is_empty(): reset(pose,heading)
	var dt:=maxf(0.0,delta) if is_finite(delta) else 0.0
	var age:=maxf(0.0,state_age) if is_finite(state_age) else 0.0
	var mode:=str(solver_result.get("mode",""))
	var family: String="attack" if state=="attack" else ("recovery" if mode.begins_with("attack_recovery") else "carry")
	var combo:=state=="attack" and _previous_state=="attack" and age+.05<_previous_age
	var turned:=absf(wrapf(heading-_previous_heading,-PI,PI))>.001
	# Heading is a goal, not permission to rotate the displayed previous pose.
	# The source solver already preserves current-pose turn continuity. Replan
	# only active body presentation; pure carry follows its actual chest pose.
	var heading_replan:=turned and (family!="carry" or _exit_active)
	var changed:=state!=_previous_state or family!=_previous_family or combo or heading_replan
	if family=="recovery":
		_recovery_age=float(solver_result.get("recovery_age",0.0 if _previous_family!=family else _recovery_age+dt))
		if _recovery_age<0.0: _recovery_age=RETURN_SECONDS
	else: _recovery_age=-1.0
	# An interrupted action gets one bounded body exit. Further carry-state
	# changes may replan the arm, but cannot extend that lower-body exemption.
	if family != "carry":
		_exit_active=false
		_exit_elapsed=0.0
		_upper_exit_active=false
		_upper_exit_age=0.0
	elif _previous_family != "carry":
		_exit_active=true
		_exit_elapsed=0.0
		_upper_exit_active=true
		_upper_exit_age=0.0
	else:
		if _exit_active:
			_exit_elapsed+=dt
			if _exit_elapsed>=ENTRY_SECONDS: _exit_active=false
		if _upper_exit_active: _upper_exit_age+=dt
	_body_active=family!="carry" or _exit_active
	changed_bones=body_bones.duplicate() if _body_active else (upper_bones.duplicate() if _upper_exit_active else arm_bones.duplicate())
	var target: Dictionary
	var authoritative_carry: Dictionary={}
	var timing:=_source_timing(state,age)
	var carry_weight:=1.0 if family=="carry" else 0.0
	if family=="attack": target=_coherent_source(timing.clip,timing.phase,heading)
	elif family=="recovery":
		timing={"clip":"Sword_Regular_B_Rec","phase":.45+.55*clampf(_recovery_age/RETURN_SECONDS,0.0,1.0)}
		target=_coherent_source(timing.clip,timing.phase,heading)
		carry_weight=MotionMath.smooth((_recovery_age-RETURN_CARRY_BEGIN)/(RETURN_SECONDS-RETURN_CARRY_BEGIN))
	else:
		target=carry.adapt(pose,heading)
		authoritative_carry=target
		var guard_progress:float=clampf(float(solver_result.get("guard_progress",0.0)),0.0,1.0)
		if _upper_exit_active and guard_progress>0.0: target=_guard_carry(pose,heading,guard_progress)
	if _body_active:
		target.root=pose.root
		target.pelvis.origin=pose.pelvis.origin
		for n in immutable_bones: target[n]=pose[n]
		if family=="recovery" and carry_weight>0.0: target=_blend_targets(target,carry.adapt(pose,heading),carry_weight,body_bones)
		target=_preserve_grip(pose,target)
	if changed:
		var duration:=minf(ATTACK_ENTRY_SECONDS,maxf(0.0,HIT_BEGIN-age)) if family=="attack" else ENTRY_SECONDS
		if _exit_active: duration=minf(duration,maxf(0.0,ENTRY_SECONDS-_exit_elapsed))
		_begin(target,changed_bones,duration)
	else:
		_transition_age+=dt
	var u:=clampf(_transition_age/maxf(.000001,_transition_duration),0.0,1.0)
	var weight:=u*u*(3.0-2.0*u) if family=="attack" else MotionMath.smooth(u)
	if family=="attack" and age>=HIT_BEGIN: weight=1.0
	if not _exit_active and family=="carry" and _previous_family=="carry" and _transition_age>=_transition_duration: weight=1.0
	var previous_display:=current_pose
	var upper_exit_this_frame:=_upper_exit_active
	current_pose=_interpolate(pose,target,weight,changed_bones)
	if _upper_exit_active:
		current_pose=_follow_upper_exit(previous_display,target,current_pose,dt,changed)
		_upper_exit_handover_error=0.0
		for n in upper_bones:
			if n in hand_descendants: continue
			_upper_exit_handover_error=maxf(_upper_exit_handover_error,MotionMath.angle(MotionMath.rotation(target[n]),MotionMath.rotation(authoritative_carry[n])))
		# Do not finish on a clean guard goal and then jump back into the legacy
		# temporary layer mixture. Wait until the actual source has also settled.
		if _upper_exit_alpha>=1.0 and not _exit_active and _upper_exit_handover_error<.002:
			_upper_exit_active=false
	_reach_correction=Vector3.ZERO;_reach_error=0.0
	if _body_active: current_pose=_lock_feet(pose,current_pose)
	else: current_pose=_preserve_grip(pose,current_pose)
	_previous_base_pelvis=pose.pelvis.origin
	_previous_state=state;_previous_age=age;_previous_heading=heading;_previous_family=family
	diagnostics={"family":"exit_blend" if _exit_active else ("upper_exit_blend" if upper_exit_this_frame else family),"motion_family":family,
		"source_mode":mode,"state_age":age,"source_timing":timing,"carry_weight":carry_weight,
		"transition_weight":1.0-weight,"transition_age":_transition_age,"transition_duration":_transition_duration,
		"transition_serial":_transition_serial,"combo_replanned":combo,"heading_replanned":heading_replan,
		"recovery_age":_recovery_age,"exit_age":_exit_elapsed,"upper_exit_age":_upper_exit_age,
		"upper_exit_remaining_degrees":rad_to_deg(_upper_exit_remaining),
		"upper_exit_handover_error_degrees":rad_to_deg(_upper_exit_handover_error),"upper_exit_common_alpha":_upper_exit_alpha,
		"upper_exit_max_degrees_per_second":rad_to_deg(UPPER_EXIT_ANGULAR_SPEED),"changed_bones":changed_bones.duplicate(),"immutable_bones":immutable_bones.duplicate(),
		"pelvis_reach_correction_m":[_reach_correction.x,_reach_correction.y,_reach_correction.z],
		"leg_reach_error_m":_reach_error,"body_foot_lock_active":_body_active,
		"pelvis_translation_policy":"current_authoritative_anchor_plus_decaying_display_offset",
		"source_arm_space":"clean_raw_arm_with_matched_source_upright_rotation",
		"source_strike_exact":false,"coherent_source_body":family in ["attack","recovery"] and weight>=1.0 and carry_weight<=0.0,
		"damage_window_unchanged":[HIT_BEGIN,HIT_END],"attack_duration_unchanged":ATTACK_DURATION,
		"scope":"Display-only synchronized source body; exact authoritative root and foot subtrees, immutable bone lengths; controller and solver untouched."}
	return current_pose.duplicate()
