## Presentation heights share the same footprints as the courtyard art.
## They do not move either the CharacterBody2D or the authoritative walkable floor.
extends RefCounted

const BRIDGE := Rect2(-72, 34, 80, 80)
const STAIR_ORIGINS := [Vector2(-172, -58), Vector2(144, -60)]
const MAX_LIFT := 8.0


static func projected_height(point: Vector2) -> float:
	if BRIDGE.has_point(point):
		var run := point.y - BRIDGE.position.y
		return minf(minf(run, BRIDGE.size.y - run), 12.0) / 12.0 * MAX_LIFT
	for edge: Vector2 in STAIR_ORIGINS:
		var offset := point - edge
		if offset.x >= 4 and offset.x < 64 and offset.y >= 0 and offset.y < 15:
			return minf(offset.y, 15 - offset.y) / 7.5 * 5.0
	return 0.0
