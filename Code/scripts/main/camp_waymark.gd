## 营地旧巡路是可选闭环，不建任务，不加碰撞或地图针。
extends Node2D

const SITES := [Vector2(-96, 335), Vector2(-490, 304)]
const TRAIL := [Vector2(0, 208), Vector2(-30, 265), Vector2(-96, 335),
	Vector2(-184, 365), Vector2(-333, 356), Vector2(-490, 304),
	Vector2(-555, 213), Vector2(-575, 90), Vector2(-502, -18), Vector2(-396, 20)]
const TITLES := ["双痕路石", "回风路石"]
var site := 0
var title := ""
var interaction_label := "读石刻"


static func install(parent: Node2D, home: Vector2) -> void:
	for i in range(TRAIL.size() - 1):
		var a: Vector2 = home + TRAIL[i]
		var b: Vector2 = home + TRAIL[i + 1]
		var steps := maxi(1, ceili(a.distance_to(b) / 12.0))
		for j in range(steps + 1):
			var p := a.lerp(b, float(j) / float(steps))
			if ObstacleField.blocks(p, 14.0) or ObstacleField.liquid_kind_at(p) != "" \
					or CampaignLayout.reserved_ground(p) or OutpostLayout.reserved_ground(p):
				return
	var trail := Node2D.new()
	trail.name = "OldPatrolTrail"
	trail.position = home
	trail.z_index = -1
	trail.draw.connect(func() -> void:
		for i in range(TRAIL.size() - 1):
			var a: Vector2 = TRAIL[i]
			var b: Vector2 = TRAIL[i + 1]
			var steps := maxi(1, roundi(a.distance_to(b) / 46.0))
			for j in steps:
				var p := a.lerp(b, (float(j) + 0.4) / float(steps))
				var size := Vector2(6 + (i * 11 + j * 7) % 8, 3 + (i + j) % 4)
				trail.draw_rect(Rect2(p + Vector2(3, 3), size), Color("6c6956"))
				trail.draw_rect(Rect2(p + Vector2(-1, -2), size), Color("a99a71")))
	parent.add_child(trail)
	var script: Script = load("res://scripts/main/camp_waymark.gd")
	for i in SITES.size():
		var mark: Node2D = script.new()
		mark.site = i
		mark.title = TITLES[i]
		mark.name = "CampWaymark%d" % i
		mark.position = home + SITES[i]
		parent.add_child(mark)


func _ready() -> void:
	add_to_group("npcs")


func can_interact() -> bool:
	return not GameState._load_incomplete


func interact() -> void:
	var player := get_tree().get_first_node_in_group("player") as CollisionObject2D
	if player == null or player.global_position.distance_to(global_position) >= 96.0 or not can_interact():
		return
	var query := PhysicsRayQueryParameters2D.create(player.global_position, global_position, 1)
	query.exclude = [player.get_rid()]
	if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
		return
	GameState.read_camp_waymark(site)
	queue_redraw()
	var story := "石上刻着两道归痕：短痕顺原路回营；长痕沿西边碎石，绕到回风路石。"
	if site == 1:
		story = "沿北侧碎石绕过旅舍就能回营。"
		var overlook := get_tree().get_first_node_in_group("wild_den_overlook")
		if overlook != null:
			if overlook.trail_outcrops[0].is_finite():
				story += "从营地%s边走，留意一对灰白断岩。" % overlook.heading_to(WorldConfig.spawn_pos(), overlook.trail_outcrops[0])
			var direction: String = overlook.trail_heading(WorldConfig.spawn_pos())
			story += "风口石洼在营地%s边，要走一阵。看到浅色露岩，就离山猪巢不远了。" % direction if overlook._approach.is_finite() else "风口石洼在营地%s边，要走一阵。" % direction
	EventBus.exploration_read_requested.emit(story)


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(-21, 3), Vector2(17, 3), Vector2(46, 23), Vector2(14, 25)]), Color(0.11, 0.15, 0.13, 0.38))
	draw_colored_polygon(PackedVector2Array([Vector2(-17, -7), Vector2(16, -7), Vector2(23, 8), Vector2(-23, 8)]), Color("767963"))
	draw_colored_polygon(PackedVector2Array([Vector2(-18, -47), Vector2(4, -62), Vector2(19, -52), Vector2(16, -8), Vector2(8, 0), Vector2(-19, -6)]), Color("404f50"))
	draw_colored_polygon(PackedVector2Array([Vector2(-18, -47), Vector2(4, -62), Vector2(11, -51), Vector2(8, -4), Vector2(-19, -6)]), Color("899082"))
	draw_line(Vector2(-15, -47), Vector2(4, -59), Color("d1cb9a"), 3)
	var ink := Color("ffc476") if site == 0 else Color("8adbd4")
	if GameState.camp_waymarks & (1 << site):
		ink = ink.darkened(0.28)
	if site == 0:
		draw_line(Vector2(-9, -38), Vector2(-2, -23), ink, 3)
		draw_line(Vector2(0, -38), Vector2(7, -23), ink, 3)
	else:
		draw_arc(Vector2(0, -31), 9, 0.4, 5.3, 9, ink, 3)
