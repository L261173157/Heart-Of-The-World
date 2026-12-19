## Projected visual relief only: never owns a body, changes sorting pivots, or redefines routes.
extends RefCounted

const STONE_LANTERN := "res://assets/hd2d/stone_lantern.png"
const SUN_VECTOR := Vector2(0.78, 0.38)
const SHADE := Color(0.115, 0.18, 0.30, 0.23)
const GROUND_SHADER := preload("res://scripts/main/hd2d/ground_light.gdshader")
const PROP_SHADER := preload("res://scripts/main/hd2d/prop_light.gdshader")
static var _ground_material: ShaderMaterial
static var _prop_material: ShaderMaterial


static func ground_material() -> ShaderMaterial:
	if _ground_material == null:
		_ground_material = ShaderMaterial.new()
		_ground_material.shader = GROUND_SHADER
	return _ground_material


static func prop_material() -> ShaderMaterial:
	if _prop_material == null:
		_prop_material = ShaderMaterial.new()
		_prop_material.shader = PROP_SHADER
	return _prop_material


static func shade_cast(canvas: CanvasItem, foot: Vector2, width: float, height: float, strength := 1.0) -> void:
	var travel := SUN_VECTOR * height
	var w := Vector2(width * 0.5, 0)
	var color := SHADE
	color.a *= strength
	canvas.draw_colored_polygon(PackedVector2Array([
		foot - w, foot + w, foot + travel + w * 0.56,
		foot + travel - w * 0.56]), color)
	canvas.draw_set_transform(foot, 0.0, Vector2(width / 14.0, 0.55))
	color.a *= 0.85
	canvas.draw_circle(Vector2.ZERO, 7.0, color)
	canvas.draw_set_transform(Vector2.ZERO)


static func wall(canvas: CanvasItem, foot: Rect2, height: float, tone: Color) -> void:
	var top := Rect2(foot.position - Vector2(0, height), foot.size)
	var end := foot.end
	shade_cast(canvas, Vector2(foot.get_center().x, end.y), foot.size.x, height * 1.35)
	canvas.draw_rect(Rect2(Vector2(foot.position.x, end.y - height), Vector2(foot.size.x, height)), tone.darkened(0.4))
	canvas.draw_rect(top, tone)
	canvas.draw_rect(Rect2(top.position, Vector2(top.size.x, minf(top.size.y, 2))), tone.lightened(0.31))
	for i: int in range(8, int(foot.size.x), 16):
		canvas.draw_rect(Rect2(Vector2(foot.position.x + i, end.y - height + 2),
			Vector2(1, maxf(1, height - 3))), tone.darkened(0.27))


static func attach_prop(sprite: Sprite2D, width: float, height: float, foot := Vector2.ZERO) -> void:
	sprite.material = prop_material()
	var shade_node := Node2D.new()
	shade_node.name = "HD2DPropShadow"
	shade_node.z_index = -1
	sprite.add_child(shade_node)
	shade_node.draw.connect(func() -> void:
		shade_cast(shade_node, foot, width, height))


## Lamps are attached to existing solid beds or wall sections; never placed in gates.
static func lantern(host: Node2D, point: Vector2) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = "HD2DStoneLantern"
	sprite.texture = load(STONE_LANTERN) as Texture2D
	sprite.position = point
	sprite.offset = Vector2(0, -33)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.scale = Vector2(0.74, 0.74)
	host.add_child(sprite)
	attach_prop(sprite, 24.0, 22.0)
	return sprite
