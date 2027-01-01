## Optional near-side discovery. The ground traces certify only existing dry
## walkable terrain, not combat safety. No new collision, reward or quest.
extends Node2D

const BOSS := "熔岩龟王"
const CELL := 32.0
const CONTEXT_CLEARANCE := 112.0
var title := "退路巡守石"
var interaction_label := "查看石刻"
var retreat := Vector2.INF
var viewpoint := Vector2.INF
var trail := PackedVector2Array()
var _sim: EcologySim
var _region_id := ""
var _site_center := Vector2.ZERO


func setup(sim: EcologySim) -> bool:
	_sim = sim
	var anchor: Dictionary = WorldConfig.boss_anchors().get(BOSS, {})
	if anchor.is_empty():
		return false
	_region_id = str(anchor["region_id"])
	var raw: Vector2 = anchor["position"]
	var cc:=Vector2i((raw/CELL).floor())
	_site_center = Vector2(cc)*CELL + Vector2.ONE*16.0
	# Search a bounded southern strip once; old quest-reserved ground can
	# contain real paths, so use authoritative obstacle/liquid checks.
	var grid:=AStarGrid2D.new()
	grid.region=Rect2i(cc+Vector2i(-9,7),Vector2i(19,15))
	grid.cell_size=Vector2(32,32)
	grid.offset=Vector2(16,16)
	grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for y in range(grid.region.position.y,grid.region.end.y):
		for x in range(grid.region.position.x,grid.region.end.x):
			var cell:=Vector2i(x,y)
			grid.set_point_solid(cell,not _dry(Vector2(cell)*CELL+Vector2.ONE*16.0))
	var existing:Array[Vector2]=[]
	for item:Dictionary in CampaignLayout.objects()+OutpostLayout.objects()+LandmarkRegistry.landmarks():
		var at:Vector2=item.get("position",item.get("pos",Vector2.INF))
		if at.distance_to(_site_center)<850.0:existing.append(at)
	for y in [13,14,12,15]:
		for x in [-4,4,-3,3,-5,5,-2,2]:
			var cell:=cc+Vector2i(x,y)
			if grid.is_point_solid(cell):continue
			var point:=Vector2(cell)*CELL+Vector2.ONE*16.0
			if not _quiet_context(point,existing):continue
			for start_y in [21,20,19]:
				for start_x in [0,-1,1,-2,2,-3,3]:
					var s:=cc+Vector2i(start_x,start_y)
					if grid.is_point_solid(s):continue
					var from_path:=grid.get_point_path(s,cell)
					if not _certified(from_path):continue
					for vx in [0,-1,1,-2,2]:
						var v:=cc+Vector2i(vx,8)
						if grid.is_point_solid(v):continue
						var toward:=grid.get_point_path(cell,v)
						if not _certified(toward):continue
						from_path=_soften(from_path)
						toward=_soften(toward)
						position=point
						retreat=from_path[0]
						viewpoint=toward[-1]
						trail=from_path
						for i in range(1,toward.size()):trail.append(toward[i])
						return true
	return false

func _dry(p:Vector2)->bool:
	return not ObstacleField.blocks(p,16.0) and ObstacleField.liquid_kind_at(p)==""

func _segment_clear(a:Vector2,b:Vector2)->bool:
	var steps:=maxi(1,ceili(a.distance_to(b)/8.0))
	for j in range(steps+1):
		if not _dry(a.lerp(b,float(j)/float(steps))):return false
	return true

func _certified(path:PackedVector2Array)->bool:
	if path.size()<2:return false
	for i in range(1,path.size()):
		if not _segment_clear(path[i-1],path[i]):return false
	return true

## Greedily preserve only the direct segments that still pass the actual
## dry-clearance sweep. Resample these for the small uneven ground fragments.
func _soften(path:PackedVector2Array)->PackedVector2Array:
	var result:=PackedVector2Array([path[0]])
	var i:=0
	while i<path.size()-1:
		var j:=path.size()-1
		while j>i+1 and not _segment_clear(path[i],path[j]):j-=1
		var steps:=maxi(1,ceili(path[i].distance_to(path[j])/32.0))
		for k in range(1,steps+1):
			result.append(path[i].lerp(path[j],float(k)/float(steps)))
		i=j
	return result

func _quiet_context(p:Vector2,existing:Array[Vector2])->bool:
	if p.distance_to(_site_center)<380.0:return false
	for at in existing:
		if p.distance_to(at)<CONTEXT_CLEARANCE:return false
	return true

func _ready()->void:
	add_to_group("npcs")
	add_to_group("fortress_watchstone")
	var ground:=Node2D.new()
	ground.name="OldAshStoneRoute"
	ground.z_index=-1
	add_child(ground)
	ground.draw.connect(func()->void:
		# Short uneven patches and sparse pale fragments, no arrows or floating
		# UI objective. Leave the genuine existing road visible beneath.
		for i in range(1,trail.size()):
			var a:=trail[i-1]-position
			var b:=trail[i]-position
			var side:=a.direction_to(b).orthogonal()
			var w0:=10.0+2.0*sin(i*1.91)
			var w1:=10.0+2.0*sin((i+1)*1.91)
			ground.draw_colored_polygon(PackedVector2Array([a+side*w0,b+side*w1,b-side*w1,a-side*w0]),Color(0.65,0.53,0.42,0.27))
			if i%2==0:
				var p:=a.lerp(b,0.64)+side*9.0
				ground.draw_rect(Rect2(p+Vector2(2,3),Vector2(7,4)),Color("554651"))
				ground.draw_rect(Rect2(p,Vector2(7,4)),Color("c3aa8d"))
	)

func current_status()->String:
	if _sim==null:return "unknown"
	for inst:MonsterInstance in _sim.instances.values():
		if inst.is_alive and inst.species.species_name==BOSS and inst.region_id==_region_id:
			return "alive"
	return "absent"

func can_interact()->bool:
	return not GameState._load_incomplete and _sim!=null

func observation_text()->String:
	var record:="巡守刻下旧退路：沿浅色碎石脊可退往南侧。"
	match current_status():
		"alive":
			return record+"\n龟王仍在这片区域活动。看见地上预警圈就退开。"
		"absent":
			return record+"\n这片区域现无存活龟王；以后仍可能复生。"
	return record+"\n现在还无法确认龟王的踪迹。"

func interact()->void:
	var player:=get_tree().get_first_node_in_group("player") as CollisionObject2D
	if player==null or not can_interact() or player.global_position.distance_to(global_position)>=96.0:return
	var q:=PhysicsRayQueryParameters2D.create(player.global_position,global_position,1)
	q.exclude=[player.get_rid()]
	if not get_world_2d().direct_space_state.intersect_ray(q).is_empty():return
	EventBus.exploration_read_requested.emit(observation_text())

func _draw()->void:
	# Original angular ash-colored fallen slab, small warm etching, projected
	# dark foot shadow: visibly a landmark, not an invisible collidable wall.
	draw_colored_polygon(PackedVector2Array([Vector2(-25,0),Vector2(16,-4),Vector2(43,14),Vector2(-4,19)]),Color(0.14,0.14,0.20,0.36))
	draw_colored_polygon(PackedVector2Array([Vector2(-22,-8),Vector2(-18,-32),Vector2(6,-43),Vector2(21,-29),Vector2(18,0),Vector2(-13,4)]),Color("514650"))
	draw_colored_polygon(PackedVector2Array([Vector2(-18,-30),Vector2(6,-40),Vector2(16,-28),Vector2(12,-5),Vector2(-15,-3)]),Color("988177"))
	draw_line(Vector2(-16,-30),Vector2(6,-39),Color("d8b495"),2)
	draw_line(Vector2(-9,-23),Vector2(8,-21),Color("5b4650"),2)
	draw_line(Vector2(-8,-16),Vector2(6,-15),Color("e0c29c"),2)
	draw_line(Vector2(-5,-11),Vector2(5,-10),Color("e0c29c"),2)
	draw_rect(Rect2(27,-4,10,4),Color("b8a38f"))
