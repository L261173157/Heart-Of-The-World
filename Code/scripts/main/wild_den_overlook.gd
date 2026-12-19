## 可选的无任务生态观察点。只读取真实巢穴账本，不生成怪物或巢穴。
extends Node2D

const SPECIES := "山猪"
const DIRECTIONS := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]
var title := "风口石洼"
var interaction_label := "观察"
var _sim: EcologySim
var _region_id := ""
var _den_position := Vector2.INF
var _approach := Vector2.INF


func setup(sim: EcologySim) -> bool:
	var home := WorldConfig.spawn_pos()
	var region := sim.region_of_point(home)
	var species := sim.find_species(SPECIES)
	if region == null or species == null:
		return false
	_sim = sim
	_region_id = region.id
	var den := sim.camp_pos(region, species)
	var base_angle := (home - den).angle()
	for distance: float in [210.0, 245.0, 275.0, 175.0]:
		for turn: float in [0.0, 30.0, -30.0, 60.0, -60.0, 100.0, -100.0, 180.0]:
			var p := den + Vector2.from_angle(base_angle + deg_to_rad(turn)) * distance
			if p.distance_to(home) <= WorldConfig.HOME_CAMP_RADIUS + 160.0 \
					or not _fits(p, 50.0) or not _clear_sight(p, den, false):
				continue
			_den_position = den
			position = p
			var direction := p.direction_to(home)
			# 靠近巢才出现的灰白露岩。只在接近线确实干燥、通视时画，不伪造道路。
			for lateral: float in [42.0, -42.0, 18.0, -18.0]:
				var near := p + direction * 130.0 + direction.orthogonal() * lateral
				if _fits(near, 58.0) and _clear_sight(near, p, true):
					_approach = near
					break
			return true
	return false


func _fits(p: Vector2, margin: float) -> bool:
	return BiomeMap.region_id_at(p) == _region_id and not ObstacleField.blocks(p, margin) \
		and ObstacleField.liquid_kind_at(p) == "" and not CampaignLayout.reserved_ground(p) \
		and not OutpostLayout.reserved_ground(p)


func _clear_sight(from: Vector2, to: Vector2, walkable: bool) -> bool:
	var steps := maxi(1, ceili(from.distance_to(to) / 12.0))
	for i in range(steps + 1):
		var p := from.lerp(to, float(i) / float(steps))
		if ObstacleField.blocks(p, 14.0 if walkable else 1.0) \
				or (walkable and (ObstacleField.liquid_kind_at(p) != "" \
					or CampaignLayout.reserved_ground(p) or OutpostLayout.reserved_ground(p))):
			return false
	return true


func _ready() -> void:
	add_to_group("npcs")
	add_to_group("wild_den_overlook")
	_sim.nest_changed.connect(func(region_id: String, species: String, _active: bool, _ransacked: bool) -> void:
		if region_id == _region_id and species == SPECIES:
			queue_redraw())


func current_status() -> String:
	var nest: Dictionary = _sim.nests.get("%s|%s" % [_region_id, SPECIES], {})
	if nest.is_empty():
		return "absent"
	return "occupied" if nest.get("active", false) else "rebuilding"


func trail_heading(from: Vector2) -> String:
	var index := posmod(roundi(from.angle_to_point(global_position) / (TAU / 8.0)), 8)
	return DIRECTIONS[index]


func can_interact() -> bool:
	return visible and _den_position.is_finite() and not GameState._load_incomplete


func interact() -> void:
	var player := get_tree().get_first_node_in_group("player") as CollisionObject2D
	if player == null or not can_interact() or player.global_position.distance_to(global_position) >= 96.0:
		return
	var ray := PhysicsRayQueryParameters2D.create(player.global_position, global_position, 1)
	ray.exclude = [player.get_rid()]
	if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
		return
	match current_status():
		"occupied":
			EventBus.hint_requested.emit("山猪的巢还在用。可以静静观察，也可以绕开；拆巢后，山猪暂时不能在这里繁育。")
		"rebuilding":
			EventBus.hint_requested.emit("巢已被捣毁，这里暂时不能繁育。下次回来，可能会看见重建的巢。")
		_:
			EventBus.hint_requested.emit("石洼旁现在没有记录中的山猪巢。没有巢，不代表附近一定没有山猪。")


func _draw() -> void:
	if not _den_position.is_finite():
		return
	# 低矮露岩独立于战斗和寻路；不加 UI 箭头，不让外观像堵路的实体。
	if _approach.is_finite():
		var a := _approach - position
		_draw_shelf(a, 1.95)
		_draw_shelf(a + Vector2(42, 19), 0.8)
	for p: Vector2 in [Vector2(-30, 1), Vector2(24, 3), Vector2(-18, -21)]:
		_draw_shelf(p, 0.72)
	var step := position.direction_to(_den_position)
	var state := current_status()
	if state == "occupied":
		for i in 5:
			var p := step * (15.0 + 7.0 * i) + step.orthogonal() * (3.0 if i % 2 == 0 else -3.0)
			draw_circle(p, 2.2, Color("79614a"))
			draw_circle(p + step.orthogonal() * 3.0, 1.8, Color("79614a"))
	elif state == "rebuilding":
		for i in 3:
			var p := step * (13.0 + 8.0 * i)
			draw_line(p - Vector2(4, 3), p + Vector2(5, 2), Color("957354"), 3)


func _draw_shelf(at: Vector2, size: float) -> void:
	draw_colored_polygon(_poly(at, size, [Vector2(-22, -5), Vector2(16, -5), Vector2(41, 12), Vector2(4, 12)]), Color(0.07, 0.11, 0.10, 0.34))
	draw_colored_polygon(_poly(at, size, [Vector2(-25, -8), Vector2(-10, -22), Vector2(11, -25), Vector2(23, -16), Vector2(26, -5), Vector2(-15, 3)]), Color("52645d"))
	draw_colored_polygon(_poly(at, size, [Vector2(-25, -8), Vector2(-10, -22), Vector2(11, -25), Vector2(23, -16), Vector2(0, -10)]), Color("a9a98d"))
	draw_line(at + Vector2(-10, -22) * size, at + Vector2(11, -25) * size, Color("dcc7a0"), 2)


func _poly(at: Vector2, size: float, points: Array[Vector2]) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for p in points:
		poly.append(at + p * size)
	return poly
