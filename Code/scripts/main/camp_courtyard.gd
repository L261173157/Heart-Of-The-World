## HD-2D 表现与原有矩形通行范围分离；装饰高度不改变行走平面。
extends Node2D

const DEPTH_ART := preload("res://scripts/main/hd2d/depth_art.gd")
const RELIEF := preload("res://scripts/main/hd2d/courtyard_relief.gd")
const GRASS := preload("res://assets/ts/Terrain/Tileset/Tilemap_color1.png")
const WATER := preload("res://assets/ts/Terrain/Tileset/Water Background color.png")
const HALL := preload("res://assets/ts/structures_baked/ts_house3.png")
const TREE := preload("res://assets/deco/tree.png")
const BUSH := preload("res://assets/deco/bush.png")
const FLOWER := preload("res://assets/deco/grass.png")
const WALLS := [
	Rect2(-336, -236, 672, 24), Rect2(-336, 212, 672, 24),
	Rect2(-336, -212, 24, 424), Rect2(312, -212, 24, 424),
]
# 桥的 80px 缺口真实可走，水面两段各自实体挡路。
const PONDS := [Rect2(-280, 34, 208, 76), Rect2(8, 34, 134, 76)]
const PATHS := [
	Rect2(-52, 112, 88, 100), Rect2(-72, 34, 80, 78),
	Rect2(-210, -42, 426, 76), Rect2(-188, -116, 120, 74),
	Rect2(136, -126, 80, 86),
]
const BEDS := [Rect2(-280, -108, 58, 86), Rect2(230, -78, 54, 108)]
const HALL_FOOT := Vector2(-128, -120)
const HALL_BASE := Rect2(-176, -146, 96, 26)

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	y_sort_enabled = true
	var block := StaticBody2D.new()
	block.name = "CourtyardSolids"
	block.collision_layer = 1
	block.collision_mask = 0
	for bounds: Rect2 in WALLS + PONDS + BEDS + [HALL_BASE]:
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = bounds.size
		shape.shape = box
		shape.position = bounds.get_center()
		block.add_child(shape)
	add_child(block)
	var floor_art := Node2D.new()
	floor_art.name = "GroundArt"
	floor_art.z_index = -1
	# GroundArt is separate so floor never covers players regardless of y-sort.
	add_child(floor_art)
	floor_art.draw.connect(func() -> void: _draw_ground(floor_art))
	floor_art.material = DEPTH_ART.ground_material()
	# 围墙按脚点独立排序，玩家经过南墙内侧时被遮挡而不是踩到墙上。
	for bounds: Rect2 in WALLS:
		var wall := Node2D.new()
		var front := Vector2(bounds.get_center().x, bounds.end.y)
		wall.position = front
		add_child(wall)
		var local := Rect2(bounds.position - front, bounds.size)
		if bounds == WALLS[1]:
			for x: float in [-84.0, 84.0]:
				DEPTH_ART.lantern(wall, Vector2(x, -9))
		wall.draw.connect(func() -> void:
			DEPTH_ART.wall(wall, local, 19.0, Color("7f8c87")))
	for bed: Rect2 in BEDS:
		DEPTH_ART.lantern(self, bed.get_center())
	_prop(HALL, HALL_FOOT)
	for point: Vector2 in [Vector2(-252, -54), Vector2(256, 12)]:
		_prop(TREE, point, 2.0)
	for point: Vector2 in [Vector2(-263, -26), Vector2(-235, -24), Vector2(248, -30), Vector2(268, 24)]:
		_prop(BUSH, point, 1.4)
	for i: int in 34:
		var point := Vector2((i * 199) % 590 - 290, (i * 137) % 380 - 180)
		var in_feature := false
		for rect: Rect2 in PATHS + PONDS + BEDS + [HALL_BASE]:
			if rect.grow(12).has_point(point):
				in_feature = true
				break
		if not in_feature:
			var spr := _prop(FLOWER, point, 0.7)
			spr.z_index = -1

func _prop(tex: Texture2D, point: Vector2, magnification := 1.0) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.position = point
	sprite.offset.y = -float(tex.get_height()) * 0.5
	sprite.scale = Vector2.ONE * magnification
	add_child(sprite)
	if tex == HALL or tex == TREE:
		DEPTH_ART.attach_prop(sprite, tex.get_width() * 0.45, tex.get_height() * 0.47)
	return sprite

func _draw_ground(canvas: Node2D) -> void:
	var ground := Rect2(-336, -236, 672, 472)
	canvas.draw_rect(ground.grow(1100), Color("202b2a"))
	canvas.draw_rect(ground.grow(10), Color("273b35"))
	for y: int in range(-236, 236, 32):
		for x: int in range(-336, 336, 32):
			var size := Vector2(32, minf(32, 236 - y))
			canvas.draw_texture_rect_region(GRASS, Rect2(Vector2(x, y), size),
				Rect2(Vector2(64, 64), size * 2), Color("a9c87c"))
	for path: Rect2 in PATHS:
		_pavers(canvas, path)
	for bed: Rect2 in BEDS:
		canvas.draw_rect(bed, Color("354d39"))
		canvas.draw_rect(bed.grow(-5), Color("677542"))
		for i: int in range(6, int(bed.size.y - 6), 9):
			var p := bed.position + Vector2(9 + (i * 13) % int(bed.size.x - 18), i)
			canvas.draw_rect(Rect2(p, Vector2(4, 4)), Color("e9c179") if i % 2 == 0 else Color("e19382"))
	for pond: Rect2 in PONDS:
		canvas.draw_rect(pond.grow(3), Color("56736c"))
		for y: int in range(0, int(pond.size.y), 24):
			for x: int in range(0, int(pond.size.x), 24):
				var patch := Vector2(minf(24, pond.size.x - x), minf(24, pond.size.y - y))
				canvas.draw_texture_rect_region(WATER, Rect2(pond.position + Vector2(x, y), patch),
					Rect2(Vector2.ZERO, patch), Color("789cba"))
		canvas.draw_rect(Rect2(pond.position, Vector2(pond.size.x, 7)), Color("344e61"))
		canvas.draw_rect(Rect2(pond.position + Vector2(0, 1), Vector2(pond.size.x, 2)), Color("9da88c"))
		canvas.draw_rect(Rect2(pond.position + Vector2(2, pond.size.y - 4), Vector2(pond.size.x - 4, 2)),
			Color("b4cfbc"))
		for i: int in range(13, int(pond.size.x) - 12, 29):
			canvas.draw_rect(Rect2(pond.position + Vector2(i, 16 + (i * 3) % 46), Vector2(11, 2)), Color("aecdc9"))
	# 桥板外沿和岸下阴影在原 80px 缺口内/临水区，绝不引入额外可行面。
	canvas.draw_rect(Rect2(-74, 38, 84, 73), Color("293b4b"))
	for i: int in 8:
		var pos := RELIEF.BRIDGE.position + Vector2(0, i * 10)
		var lift := RELIEF.projected_height(pos + Vector2(40.0, 5.0))
		pos.y -= lift
		canvas.draw_rect(Rect2(pos + Vector2(0, 7), Vector2(80, lift + 3.0)), Color("655548"))
		canvas.draw_rect(Rect2(pos, Vector2(80, 10)), Color("bc9b68") if i % 2 == 0 else Color("ab8958"))
		canvas.draw_rect(Rect2(pos + Vector2(2, 1), Vector2(76, 1)), Color("d8b77a"))
		canvas.draw_rect(Rect2(pos + Vector2(2, 8), Vector2(76, 2)), Color("705745"))
	for lip: Vector2 in RELIEF.STAIR_ORIGINS:
		for i: int in 3:
			var step := Rect2(lip + Vector2(i * 2, i * 5), Vector2(68 - i * 4, 5))
			canvas.draw_rect(step, Color("dbc59d") if i == 0 else Color("9d8c74"))
	# 南侧出口用与围墙共位的木门；金色灯点在移动端仍可读。
	for x: int in [-34, 34]:
		canvas.draw_rect(Rect2(x - 5, 192, 10, 18), Color("554138"))
		canvas.draw_rect(Rect2(x - 3, 191, 6, 8), Color("f3c47c"))

func _pavers(canvas: Node2D, path: Rect2) -> void:
	canvas.draw_rect(path, Color("807f65"))
	for y: int in range(0, int(path.size.y), 16):
		for x: int in range(0, int(path.size.x), 24):
			var cell := Vector2(minf(23, path.size.x - x - 1), minf(15, path.size.y - y - 1))
			var tone := (floori(x / 24.0) + floori(y / 16.0) * 3) % 5
			canvas.draw_rect(Rect2(path.position + Vector2(x, y) + Vector2.ONE, cell),
				Color("b9ad8b").lerp(Color("dbca9f"), float(tone) / 5.0))
