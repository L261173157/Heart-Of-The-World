## 可选的无任务生态观察点。只读取真实巢穴账本，不生成怪物或巢穴。
extends Node2D

const SPECIES := "山猪"
const CONTEXT_CLEARANCE := 204.0 # 两个 96px 交互圈不叠加，留少量净空。
const DIRECTIONS := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]
var title := "风口石洼"
var interaction_label := "观察"
var _sim: EcologySim
var _region_id := ""
var _den_position := Vector2.INF
var _approach := Vector2.INF
# 稀疏的远行地貌，不画连续线、不改变生态或寻路。
var trail_outcrops: Array[Vector2] = [Vector2.INF, Vector2.INF, Vector2.INF]
# 踩浅的旧猎径，只绘制已验证可通过的干地，不参与导航/碰撞。
var hunting_trail: PackedVector2Array = []


func setup(sim: EcologySim) -> bool:
	var home := WorldConfig.spawn_pos()
	var region := sim.region_of_point(home)
	var species := sim.find_species(SPECIES)
	if region == null or species == null:
		return false
	_sim = sim
	_region_id = region.id
	var den := sim.camp_pos(region, species)
	var occupied_context: Array[Vector2] = []
	for item: Dictionary in CampaignLayout.objects() + OutpostLayout.objects() + LandmarkRegistry.landmarks():
		var anchor: Vector2 = item.get("position", item.get("pos", Vector2.INF))
		if anchor.distance_to(den) < 650.0:
			occupied_context.append(anchor)
	var base_angle := (home - den).angle()
	for distance: float in [210.0, 245.0, 275.0, 175.0, 315.0, 350.0]:
		for turn: float in [0.0, 30.0, -30.0, 60.0, -60.0, 100.0, -100.0, 180.0]:
			var p := den + Vector2.from_angle(base_angle + deg_to_rad(turn)) * distance
			if p.distance_to(home) <= WorldConfig.HOME_CAMP_RADIUS + 160.0 \
					or not _fits(p, 50.0) or not _clear_sight(p, den, false) \
					or not _has_context_clearance(p, occupied_context):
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
			_choose_trail_outcrops(home)
			_choose_hunting_trail()
			return true
	return false


func _has_context_clearance(p: Vector2, anchors: Array[Vector2]) -> bool:
	for anchor: Vector2 in anchors:
		if p.distance_squared_to(anchor) < CONTEXT_CLEARANCE * CONTEXT_CLEARANCE:
			return false
	return true


func _choose_trail_outcrops(home: Vector2) -> void:
	var forward := home.direction_to(position)
	var side := forward.orthogonal()
	# 搜索小范围可站且有净空的地方；某一段不合适就不画，不跨越水体或围墙承诺路线。
	for i in trail_outcrops.size():
		var center := home.lerp(position, 0.22 + 0.24 * i)
		for along: float in [0.0, -144.0, 144.0, -288.0, 288.0]:
			for lateral: float in [66.0, -66.0, 132.0, -132.0, 210.0, -210.0]:
				var at := center + forward * along + side * lateral
				var foot := at - side * signf(lateral) * 72.0
				if at.distance_to(home) > WorldConfig.HOME_CAMP_RADIUS + 160.0 \
						and _fits(at, 76.0) and _fits(foot, 24.0) and _clear_sight(foot, at, true):
					trail_outcrops[i] = at
					break
			if trail_outcrops[i].is_finite():
				break


func _choose_hunting_trail() -> void:
	hunting_trail.clear()
	var a := trail_outcrops[1]
	var b := trail_outcrops[2]
	if not a.is_finite() or not b.is_finite():
		return
	var side := a.direction_to(b).orthogonal()
	var anchors: Array[Vector2] = []
	for item: Dictionary in CampaignLayout.objects() + OutpostLayout.objects() + LandmarkRegistry.landmarks():
		var at: Vector2 = item.get("position", item.get("pos", Vector2.INF))
		if at.distance_to(a.lerp(b, 0.5)) < a.distance_to(b) * 0.5 + 200.0:
			anchors.append(at)
	# 沿砾滩到石脊的小走廊，左右偏移寻找已经能走的干地，不改实际碰撞。
	# 只向前搜索，最大偏移 224px；所有相邻采样也检查，不从墙角穿过。
	var steps := maxi(1, ceili(a.distance_to(b) / 24.0))
	var layers: Array[Dictionary] = [{0: {"cost": 0.0, "from": 0, "at": a}}]
	for i in range(1, steps + 1):
		var layer := {}
		var center := a.lerp(b, float(i) / float(steps))
		var offsets: Array[int] = []
		if i == steps:
			offsets.append(0)
		else:
			for k in range(-7, 8):
				offsets.append(k)
		for offset in offsets:
			var at := center + side * float(offset * 32)
			if not _trail_ground(at, side):
				continue
			var best := INF
			var prior := 0
			for previous in range(offset - 1, offset + 2):
				if not layers[-1].has(previous):
					continue
				var parent: Dictionary = layers[-1][previous]
				var old: Vector2 = parent.at
				if not _trail_ground(old.lerp(at, 0.5), side):
					continue
				var cost: float = parent.cost + old.distance_to(at) + absf(offset) * 2.0
				if cost < best:
					best = cost
					prior = previous
			if is_finite(best):
				layer[offset] = {"cost": best, "from": prior, "at": at}
		if layer.is_empty():
			return
		layers.append(layer)
	if not layers[-1].has(0):
		return
	var route := PackedVector2Array()
	var k := 0
	for i in range(layers.size() - 1, -1, -1):
		var item: Dictionary = layers[i][k]
		route.append(item.at)
		k = item.from
	route.reverse()
	# 每个保留下来的点还须避开固定交互物件。遇到实物则留下自然间断。
	for at in route:
		var clear := true
		for anchor in anchors:
			if anchor.distance_to(at) < 104.0:
				clear = false
				break
		if clear:
			hunting_trail.append(at)


func _trail_ground(at: Vector2, side: Vector2) -> bool:
	if BiomeMap.region_id_at(at) != _region_id or ObstacleField.blocks(at, 34.0):
		return false
	for offset: float in [-28.0, 0.0, 28.0]:
		if ObstacleField.liquid_kind_at(at + side * offset) != "":
			return false
	return true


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
	if not hunting_trail.is_empty():
		var ground := Node2D.new()
		ground.name = "OldHuntingTrail"
		ground.z_index = -1
		ground.draw.connect(func() -> void: _draw_hunting_trail(ground))
		add_child(ground)
	_sim.nest_changed.connect(func(region_id: String, species: String, _active: bool, _ransacked: bool) -> void:
		if region_id == _region_id and species == SPECIES:
			queue_redraw())


func current_status() -> String:
	var nest: Dictionary = _sim.nests.get("%s|%s" % [_region_id, SPECIES], {})
	if nest.is_empty():
		return "absent"
	return "occupied" if nest.get("active", false) else "rebuilding"


func trail_heading(from: Vector2) -> String:
	return heading_to(from, global_position)


func heading_to(from: Vector2, to: Vector2) -> String:
	var index := posmod(roundi(from.angle_to_point(to) / (TAU / 8.0)), 8)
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
			EventBus.exploration_read_requested.emit("山猪的巢还在用。可以静静观察，也可以绕开；拆巢后，山猪暂时不能在这里繁育。")
		"rebuilding":
			EventBus.exploration_read_requested.emit("巢已被捣毁，这里暂时不能繁育。下次回来，可能会看见重建的巢。")
		_:
			EventBus.exploration_read_requested.emit("石洼旁现在没有记录中的山猪巢。没有巢，不代表附近一定没有山猪。")


func _draw() -> void:
	if not _den_position.is_finite():
		return
	# 低矮露岩独立于战斗和寻路；不加 UI 箭头，不让外观像堵路的实体。
	for i in trail_outcrops.size():
		if trail_outcrops[i].is_finite():
			_draw_trail_outcrop(trail_outcrops[i] - position, i)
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


func _draw_hunting_trail(ground: Node2D) -> void:
	var direction := trail_outcrops[1].direction_to(trail_outcrops[2])
	var normal := direction.orthogonal()
	# 连续但自然不齐的磨浅草皮，边缘浅薄，不画重复圆点。
	for i in range(1, hunting_trail.size()):
		var a := hunting_trail[i - 1] - position
		var b := hunting_trail[i] - position
		if a.distance_to(b) > 42.0:
			continue # 固定场景物件在这段，勿在其上连接
		for layer in 2:
			var width_a := 18.0 + 4.0 * sin((i - 1) * 1.47) - layer * 6.0
			var width_b := 18.0 + 4.0 * sin(i * 1.47) - layer * 6.0
			var shift_a := normal * (3.0 * sin((i - 1) * 2.1))
			var shift_b := normal * (3.0 * sin(i * 2.1))
			var poly := PackedVector2Array([a + shift_a + normal * width_a, b + shift_b + normal * width_b,
				b + shift_b - normal * width_b, a + shift_a - normal * width_a])
			ground.draw_colored_polygon(poly, Color(0.72, 0.64, 0.40, 0.18 if layer == 0 else 0.13))
		if i % 2 == 0:
			for j in 3:
				var offset := direction * (sin(i * 1.8 + j * 3.2) * 9.0) + normal * (cos(i * 2.3 + j * 1.5) * 12.0)
				ground.draw_rect(Rect2(a + offset, Vector2(3.0 + (j % 2), 2.0)), Color(0.30, 0.34, 0.21, 0.37))


func _draw_trail_outcrop(at: Vector2, shape: int) -> void:
	# 长形薄边+冷投影；岩层裸露在地面，刻意不像可破坏的大块障碍。
	match shape:
		0: # 双断岩
			_draw_shelf(at + Vector2(-27, 4), 1.42)
			_draw_shelf(at + Vector2(22, -12), 1.12)
			_draw_shelf(at + Vector2(36, 15), 0.42)
		1: # 弧砾滩
			for n in range(5):
				var angle := 0.30 + n * 0.58
				var offset := Vector2(cos(angle) * 52.0, sin(angle) * 23.0)
				_draw_shelf(at + offset, 0.38 + 0.10 * (n % 3))
			_draw_shelf(at + Vector2(9, 5), 0.83)
		2: # 沿坡的长石脊
			_draw_shelf(at + Vector2(-36, -3), 0.83)
			_draw_shelf(at + Vector2(-1, -9), 1.32)
			_draw_shelf(at + Vector2(38, -13), 0.95)
			_draw_shelf(at + Vector2(55, 9), 0.34)


func _draw_shelf(at: Vector2, size: float) -> void:
	draw_colored_polygon(_poly(at, size, [Vector2(-22, -5), Vector2(16, -5), Vector2(41, 12), Vector2(4, 12)]), Color(0.07, 0.11, 0.10, 0.34))
	draw_colored_polygon(_poly(at, size, [Vector2(-25, -8), Vector2(-10, -22), Vector2(11, -25), Vector2(23, -16), Vector2(26, -5), Vector2(-15, 3)]), Color("52645d"))
	draw_colored_polygon(_poly(at, size, [Vector2(-25, -8), Vector2(-10, -22), Vector2(11, -25), Vector2(23, -16), Vector2(0, -10)]), Color("a9a98d"))
	draw_line(at + Vector2(-10, -22) * size, at + Vector2(11, -25) * size, Color("dcc7a0"), 2)
	# 保留同一轮廓，在光面分出薄层节理和泥苔裂隙，让路标不似单色几何块。
	draw_colored_polygon(_poly(at, size, [Vector2(-25,-8),Vector2(-12,-15),Vector2(2,-15),Vector2(0,-10),Vector2(-10,-8)]),Color("939b82"))
	draw_colored_polygon(_poly(at, size, [Vector2(-15,3),Vector2(2,-2),Vector2(26,-5),Vector2(20,1),Vector2(4,5)]),Color("45544e"))
	draw_line(at+Vector2(-15,-19)*size,at+Vector2(-5,-13)*size,Color("d2c7a6"),maxf(1.0,1.4*size))
	draw_line(at+Vector2(5,-23)*size,at+Vector2(15,-16)*size,Color("7d8875"),maxf(1.0,1.2*size))
	draw_line(at+Vector2(-11,-4)*size,at+Vector2(2,-5)*size,Color("788474"),maxf(1.0,1.1*size))
	for i in 3:
		var p:=at+Vector2(-19+9*i,2+sin(i*2.5)*3)*size
		draw_rect(Rect2(p,Vector2(4,2)*size),Color("82915e"))



func _poly(at: Vector2, size: float, points: Array[Vector2]) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for p in points:
		poly.append(at + p * size)
	return poly
