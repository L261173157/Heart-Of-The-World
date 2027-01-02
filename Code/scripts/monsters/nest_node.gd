## 巢穴表现体（StaticBody2D，可被玩家攻击）：物种在区域立足的可视化锚点。
## 捣毁效果走 EcologySim.destroy_nest（单点权威）：该区域该物种繁衍停止 + 全族激怒。
## 美术 v6.1（Enemy Pack）：按区域群系挂动画小屋帧（plains/forest=哥布林小屋、
## swamp=鱼屋、snow/hill/lava=洞穴），碎片色仍取物种 tint 保族别辨识。
class_name NestNode
extends StaticBody2D

const NEST_HP := 4

## 群系 → 巢穴动画帧资源（tools/slice_spritesheets.gd 产，frames_test 守契约）
const NEST_FRAMES := {
	"plains": "res://assets/creatures/frames/nest_hut/nest_hut_frames.res",
	"forest": "res://assets/creatures/frames/nest_hut/nest_hut_frames.res",
	"swamp": "res://assets/creatures/frames/nest_fish_hut/nest_fish_hut_frames.res",
	"snow": "res://assets/creatures/frames/nest_cave/nest_cave_frames.res",
	"hill": "res://assets/creatures/frames/nest_cave/nest_cave_frames.res",
	"lava": "res://assets/creatures/frames/nest_cave/nest_cave_frames.res",
}

var region_id := ""
var species_name := ""
var nest_key := ""
## 碎片/受击闪烁基色（物种 tint，捣毁碎屑的族别辨识）
var _tint := Color(0.35, 0.7, 0.25)

var _hp := NEST_HP
## 捣毁幂等守卫：节点在帧末才释放，同帧多来源命中（重击 AOE + 普攻判定框 +
## 法弹可同帧到达）会重复走完破坏效果（双播报/双倍碎片/双震屏）
var _destroyed := false
var _visual: AnimatedSprite2D


func setup(p_region_id: String, p_species_name: String, tint: Color, at_position: Vector2) -> void:
	region_id = p_region_id
	species_name = p_species_name
	nest_key = "%s|%s" % [p_region_id, p_species_name]
	_tint = tint
	global_position = at_position
	if species_name in ["山猪", "山羊"]:
		queue_redraw()
	else:
		var terrain := ""
		var region: SimRegion = WorldSim.sim.get_region(region_id) if WorldSim.sim != null else null
		if region != null:
			terrain = region.terrain
		var frames_path: String = NEST_FRAMES.get(terrain,
			NEST_FRAMES["plains"])
		_visual = AnimatedSprite2D.new()
		_visual.sprite_frames = load(frames_path) as SpriteFrames
		_visual.scale = Vector2.ONE  # 原生直出（hut 128×113 / fish 75×83 / cave 80×77）
		if _visual.sprite_frames != null and _visual.sprite_frames.has_animation("play"):
			var h := _visual.sprite_frames.get_frame_texture("play", 0).get_height()
			_visual.position = Vector2(0, -h / 2.0)  # 底边贴巢位锚点
		add_child(_visual)
		# 世界先入树再 setup；不能依赖早已执行的 _ready 启动后来创建的精灵。
		if _visual.sprite_frames != null and _visual.sprite_frames.has_animation(&"play"):
			_visual.play(&"play")
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 26.0
	shape.shape = circle
	add_child(shape)
	z_index = -1


func _draw() -> void:
	if species_name == "山羊":
		_draw_goat_bedding()
		return
	if species_name != "山猪":
		return
	# 山猪的浅窝：被拱松的泥、枯枝和卧席，不是通用的小屋。
	# 图形只随已存在的 NestNode 出现；捣毁/重建仍走原模拟信号。
	draw_set_transform(Vector2(5, 7), 0.0, Vector2(1.0, 0.51))
	draw_circle(Vector2.ZERO, 42.0, Color(0.08, 0.10, 0.07, 0.32))
	draw_set_transform(Vector2.ZERO)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(nest_key) & 0x7fffffff
	var soil := PackedVector2Array([Vector2(-42, 4), Vector2(-37, -9), Vector2(-26, -17),
		Vector2(-12, -20), Vector2(8, -24), Vector2(29, -15), Vector2(40, -3),
		Vector2(38, 8), Vector2(16, 16), Vector2(-14, 17)])
	draw_colored_polygon(soil, Color("65513a"))
	# 暖色上沿与前侧被踏实的深色泥；地面中心保留实际巢位。
	draw_colored_polygon(PackedVector2Array([Vector2(-37,-9),Vector2(-26,-17),Vector2(-12,-20),
		Vector2(8,-24),Vector2(29,-15),Vector2(40,-3),Vector2(19,-6),Vector2(8,-12),
		Vector2(-9,-10),Vector2(-24,-4)]),Color("b0956a"))
	draw_colored_polygon(PackedVector2Array([Vector2(-27,1),Vector2(-15,-8),Vector2(4,-11),
		Vector2(22,-6),Vector2(29,3),Vector2(18,11),Vector2(-8,12),Vector2(-23,8)]),Color("383b2c"))
	draw_colored_polygon(PackedVector2Array([Vector2(-22,5),Vector2(-9,-2),Vector2(12,-4),
		Vector2(23,3),Vector2(17,9),Vector2(-10,10)]),Color("80734b"))
	# 只在地面泥形内放细碎像素，边缘枝叶不参与实际碰撞。
	for i in 42:
		var p := Vector2(rng.randi_range(-39,39),rng.randi_range(-22,15))
		if not Geometry2D.is_point_in_polygon(p,soil): continue
		if absf(p.x)<22 and p.y>-8 and p.y<11: continue
		draw_rect(Rect2(p,Vector2(rng.randi_range(2,5),rng.randi_range(1,2))),
			Color("c1a479") if i%3==0 else Color("524431"))
	for i in 18:
		var p := Vector2(rng.randi_range(-17,17),rng.randi_range(0,8))
		var q := p+Vector2(rng.randi_range(-4,7),rng.randi_range(-3,2))
		draw_line(p,q,Color("c4ae6b") if i%3==0 else Color("927f49"),1.5)
	# 卧窝后沿松枝搭成天然遮蔽，低草和灌木保持柔软、不像堵路实体。
	for base: Vector2 in [Vector2(-30,-13),Vector2(-18,-21),Vector2(5,-25),Vector2(23,-17)]:
		draw_colored_polygon(PackedVector2Array([base+Vector2(-8,4),base+Vector2(-11,-2),
			base+Vector2(-5,-12),base+Vector2(1,-7),base+Vector2(7,-13),
			base+Vector2(11,1),base+Vector2(6,6)]),Color("40543b"))
		draw_colored_polygon(PackedVector2Array([base+Vector2(-11,-2),base+Vector2(-5,-12),
			base+Vector2(1,-7),base+Vector2(7,-13),base+Vector2(5,-1)]),Color("71824a"))
		draw_line(base+Vector2(-7,4),base+Vector2(4,-7),Color("806747"),2)
	for edge: Vector2 in [Vector2(-39,0),Vector2(-31,9),Vector2(35,7)]:
		draw_line(edge,edge+Vector2(-4,-8),Color("6b793f"),2)
		draw_line(edge,edge+Vector2(4,-11),Color("9a9c58"),2)
		draw_line(edge,edge+Vector2(7,-4),Color("6b793f"),2)


## 山羊栖息点：林缘露岩、干草卧床与采食痕迹。只显示已有的真实生态巢位。
## 石面很低，不改变原 26px 可受击、身体不阻挡的语义。
func _draw_goat_bedding() -> void:
	var rng:=RandomNumberGenerator.new()
	rng.seed=hash(nest_key)&0x7fffffff
	draw_set_transform(Vector2(4,7),0.0,Vector2(1.0,0.48))
	draw_circle(Vector2.ZERO,39.0,Color(0.06,0.10,0.08,0.32))
	draw_set_transform(Vector2.ZERO)
	var bed:=PackedVector2Array([Vector2(-37,-4),Vector2(-22,-18),Vector2(8,-22),Vector2(31,-13),Vector2(37,3),Vector2(20,15),Vector2(-16,14),Vector2(-35,7)])
	draw_colored_polygon(bed,Color("645b40"))
	draw_colored_polygon(PackedVector2Array([Vector2(-27,-3),Vector2(-13,-11),Vector2(9,-12),Vector2(24,-5),Vector2(24,6),Vector2(4,11),Vector2(-21,8)]),Color("94845c"))
	for i in 40:
		var at:=Vector2(rng.randi_range(-31,31),rng.randi_range(-16,13))
		if not Geometry2D.is_point_in_polygon(at,bed):continue
		draw_line(at,at+Vector2(rng.randi_range(2,6),rng.randi_range(-2,2)),Color("c1b37e") if i%3==0 else Color("76694b"),1.4)
	# Three different moss-edged low stone shelves, no humanoid hut.
	for i in 3:
		var at:=Vector2(-27+24*i,-14-4*sin(float(i)*1.9))
		var k:=0.9 if i==1 else 0.68
		draw_colored_polygon(PackedVector2Array([at+Vector2(-14,-1)*k,at+Vector2(-8,-13)*k,at+Vector2(11,-14)*k,at+Vector2(17,-3)*k,at+Vector2(9,5)*k,at+Vector2(-11,5)*k]),Color("55635d"))
		draw_colored_polygon(PackedVector2Array([at+Vector2(-14,-1)*k,at+Vector2(-8,-13)*k,at+Vector2(11,-14)*k,at+Vector2(17,-3)*k,at+Vector2(1,0)*k]),Color("a3a597"))
		draw_line(at+Vector2(-7,-12)*k,at+Vector2(11,-13)*k,Color("d2c5a9"),1.8)
		draw_line(at+Vector2(-10,2)*k,at+Vector2(2,3)*k,Color("72864d"),2.0)
	# Cropped grass and alternating cloven marks distinguish forage from a pig den.
	for side in [-1,1]:
		for i in 4:
			var at:=Vector2(side*(26+i*3),3+i*4)
			draw_line(at,at+Vector2(side*3,-5-(i%2)*2),Color("788b43"),2)
	for i in 3:
		var at:=Vector2(-7+7*i,13+3*i)
		for side in [-1,1]:
			draw_rect(Rect2(at+Vector2(side*2,0),Vector2(2,3)),Color("564b38"))


## Optional, local information from an existing ecology node.
## No marker, quest, loot, map knowledge grant or mutation.
func can_observe() -> bool:
	return species_name == "山羊" and not _destroyed and is_visible_in_tree() \
		and not is_queued_for_deletion() and not GameState._load_incomplete \
		and WorldSim.sim != null and bool(WorldSim.sim.nests.get(nest_key, {}).get("active", false))


func observe() -> void:
	if not can_observe() or get_tree().paused or GameState.dialogue_open:return
	var player:=get_tree().get_first_node_in_group("player") as Player
	if player==null or player._is_dead or player.global_position.distance_to(global_position)>=96.0:return
	var ray:=PhysicsRayQueryParameters2D.create(player.global_position,global_position,1)
	ray.exclude=[player.get_rid()]
	ray.hit_from_inside=true
	if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():return
	EventBus.exploration_read_requested.emit("石边的草已经被踏平，泥上留着分趾的蹄印。这里是山羊使用的卧床；附近未必就有山羊。保留卧床，它们才能在此繁育。")


func _ready() -> void:
	# 独立碰撞层 4（不是怪物层 2）：巢穴可被攻击（攻击判定 mask 含 4），
	# 但不再阻挡怪物与玩家的身体——怪物不顶自家巢滑动绕行、法弹不被巢吸弹
	collision_layer = 4
	collision_mask = 0
	add_to_group("nests")


func take_damage(_amount: float, _from_position := Vector2.INF, _heavy := false,
		_knock := 1.0, _effective := false) -> void:
	if _destroyed:
		return
	_hp -= 1
	if _visual != null:
		var flash := create_tween()
		_visual.modulate = Color(1.0, 0.5, 0.5)
		flash.tween_property(_visual, "modulate", Color.WHITE, 0.15)
	elif species_name in ["山猪", "山羊"]:
		self_modulate = Color(1.0, 0.5, 0.5)
		create_tween().tween_property(self, "self_modulate", Color.WHITE, 0.15)
	if _hp > 0:
		return
	_destroyed = true
	# 捣毁：模拟层单点权威 + 播报 + 碎裂（WorldSim 已停时的残余攻击判空防崩）
	if WorldSim.sim != null:
		var active_before: bool = bool(WorldSim.sim.nests.get(nest_key, {}).get("active", false))
		GameState.begin_world_reward()
		WorldSim.sim.destroy_nest(region_id, species_name)
		if active_before and not bool(WorldSim.sim.nests.get(nest_key, {}).get("active", false)):
			EventBus.nest_ransacked_at.emit(species_name, region_id, global_position)
		GameState.end_world_reward()
	EventBus.world_event.emit("💥 %s 的巢穴在%s被捣毁！%s群情激愤——当地自然繁衍暂缓，存活族群仍会活动" % [
		species_name, _region_display(), species_name])
	EventBus.camera_shake_requested.emit(4.0)
	_burst()
	queue_free()


func _region_display() -> String:
	var region: SimRegion = WorldSim.sim.get_region(region_id) if WorldSim.sim != null else null
	return region.display_name if region != null else region_id


func _burst() -> void:
	# 巢穴碎片池化复用（巢体自身随即销毁，碎片经 VfxPool 跨巢共享；见 VfxPool 约定）
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(nest_key)
	var parent := get_parent()
	for i in 8:
		var shard := VfxPool.take("nest_shard") as Polygon2D
		if shard == null:
			shard = Polygon2D.new()
			shard.z_index = 20
			parent.add_child(shard)
		elif shard.get_parent() != parent:
			shard.get_parent().remove_child(shard)
			parent.add_child(shard)
		shard.polygon = PackedVector2Array([
			Vector2(-3, -3), Vector2(3, -3), Vector2(3, 3), Vector2(-3, 3),
		])
		shard.color = _tint.darkened(rng.randf_range(0.0, 0.3))
		shard.modulate.a = 1.0
		shard.global_position = global_position
		var dir := Vector2.RIGHT.rotated(rng.randf() * TAU)
		var tween := shard.create_tween()
		shard.set_meta("vfx_tween", tween)
		tween.set_parallel(true)
		tween.tween_property(shard, "global_position",
			global_position + dir * rng.randf_range(20.0, 50.0), 0.4).set_ease(Tween.EASE_OUT)
		tween.tween_property(shard, "modulate:a", 0.0, 0.4).set_delay(0.1)
		tween.chain().tween_callback(func() -> void: VfxPool.release(shard, "nest_shard"))
