## Immutable, pre-rendered compact-A trail cells. The atlas is baked using
## the production Player/rig in tools/bake_hero_dash_ghosts.tscn.
## No SubViewport, ViewportTexture, or GPU readback is created at runtime.
extends RefCounted

const ATLAS_PATH := "res://assets/hd2d/live_compact/hero_dash_ghosts.png"
const CELL := 128
const HEADINGS := 8
const PHASES := 3
const ROWS := PHASES * 2
static var _cells: Array[AtlasTexture] = []
static var _attempted := false


static func warm() -> bool:
	if _attempted:
		return _cells.size()==HEADINGS*ROWS
	_attempted=true
	var atlas := load(ATLAS_PATH) as Texture2D if ResourceLoader.exists(ATLAS_PATH) else null
	if atlas==null or atlas.get_size()!=Vector2(CELL*HEADINGS,CELL*ROWS):
		push_warning("Compact A dash trail atlas is missing or has invalid dimensions")
		return false
	for row in ROWS:
		for heading in HEADINGS:
			var cell := AtlasTexture.new()
			cell.atlas=atlas
			cell.region=Rect2(heading*CELL,row*CELL,CELL,CELL)
			cell.filter_clip=true
			_cells.append(cell)
	return true


static func heading_index(direction: Vector2) -> int:
	if not direction.is_finite() or direction.length_squared()<0.000001:
		return 0
	return posmod(roundi(direction.angle()*float(HEADINGS)/TAU),HEADINGS)


static func frame_for(direction: Vector2, elapsed: float, attack: bool, interval: float) -> Texture2D:
	if not warm():
		return null
	var phase := clampi(floori(maxf(0.0,elapsed)/maxf(0.001,interval)+0.0001),0,PHASES-1)
	var row := phase+PHASES*int(attack)
	return _cells[row*HEADINGS+heading_index(direction)]
