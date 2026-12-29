extends SceneTree
const ATLAS:=preload("res://data/obstacle_tileset.tres")
const RULES:=preload("res://scripts/main/terrain/obstacle_visual_rules.gd")
var checks:=0
var fails:=0
func _initialize():_run.call_deferred()
func _check(ok:bool,label:String):
	checks+=1
	if not ok:fails+=1;print("FAIL ",label)
func _run():
	var old:TileData=ATLAS.get_source(0).get_tile_data(ObstacleField.KIND_ATLAS["castle"],0)
	var src:=ATLAS.get_source(2) as TileSetAtlasSource
	_check(src!=null,"new atlas source")
	if src==null:quit(1);return
	var variants:={}
	for sd in [BiomeMap.DEFAULT_SEED,42]:
		BiomeMap.configure(sd)
		for site:Dictionary in ObstacleField.dungeons():
			var cc:=Vector2i((Vector2(site["center"])/float(ObstacleField.CELL)).floor())
			var half:=ObstacleField.DUNGEON_HALF
			for y in range(-half.y,half.y+1):
				for x in range(-half.x,half.x+1):
					var cell:=cc+Vector2i(x,y)
					var sample:=ObstacleField.sample_cell(cell)
					var kind:String=sample.get("kind","")
					if ObstacleField.dungeon_sample(cell)=="wall":
						_check(kind=="castle","authoritative castle")
						var result:Dictionary=RULES.appearance(cell,kind)
						var coord:Vector2i=result.atlas
						var td:TileData=src.get_tile_data(coord,0)
						var hero_palette:=1 if site.terrain=="lava" else 0
						_check(result.source==2 and coord.y==hero_palette,"palette at exact wall")
						variants[coord]=true
						_check(td.get_custom_data("kind")=="castle" and td.y_sort_origin==old.y_sort_origin,"kind and sort")
						_check(td.get_collision_polygon_points(0,0)==old.get_collision_polygon_points(0,0),"unchanged tile collision contract")
						_check(td.get_occluder(0).polygon==old.get_occluder(0).polygon,"unchanged occluder")
					else:
						_check(kind!="castle","no castle drawn in gate/inner")
			for x in range(-ObstacleField.DUNGEON_DOOR_HALF,ObstacleField.DUNGEON_DOOR_HALF+1):
				var p:=Vector2(cc+Vector2i(x,half.y))*ObstacleField.CELL+Vector2.ONE*16.0
				_check(not ObstacleField.blocks(p,8.0),"same gate open")
	_check(variants.size()==12,"all 12 roles/color variants used")
	var image:=src.texture.get_image()
	for coord in variants:
		var tile:=image.get_region(src.get_tile_texture_region(coord))
		var used:=tile.get_used_rect()
		_check(used.size.x<=32 and used.size.x>=24 and used.size.y>=40 and used.end.y==64,"opaque wall and same footprint")
	print("=== FORTRESS MASONRY ","PASS" if fails==0 else "FAIL"," (",checks," checks; ",variants.size()," variants) ===")
	quit(int(fails>0))
