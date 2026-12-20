## Desktop renderer pixel check. No claim about iPhone or traversal.
extends Node2D

var _out := ""
var _fail := 0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(2)
		return
	GameState.save_enabled = false
	var stream := ChunkStreamer.new()
	add_child(stream)
	stream.set_process(false)
	for kind: String in ["dry", "water", "lava"]:
		var origin := _find(kind)
		if origin == Vector2i(-1, -1):
			_check(false, "no sample chunk: " + kind)
			continue
		stream._spawn_sync(origin)
		var camera := Camera2D.new()
		camera.position = Vector2(origin) + Vector2(256, 256)
		add_child(camera)
		camera.make_current()
		camera.reset_smoothing()
		var sprite: Sprite2D = stream._chunks[stream._key(origin)]["sprite"]
		var gloss := sprite.get_node_or_null("WetGlint") as Sprite2D
		if gloss != null:
			(gloss.material as ShaderMaterial).set_shader_parameter("preview_time", 1.0)
		var frame_a := await _frame()
		if gloss != null:
			(gloss.material as ShaderMaterial).set_shader_parameter("preview_time", 3.3)
		var frame_b := await _frame()
		var changed := frame_a.get_data() != frame_b.get_data()
		if kind == "dry":
			_check(gloss == null and not changed, "干地没有额外绘制节点，固定镜头无变化")
		else:
			_check(gloss != null and changed, "实际渲染的 %s 逐像素随时间变化" % kind)
		if not _out.is_empty():
			_check(frame_b.save_png(_out.path_join("%s-native.png" % kind)) == OK, "保存 %s 桌面运行帧" % kind)
		camera.queue_free()
		stream._free_chunk(stream._key(origin))
		await get_tree().process_frame
	print("=== WET GLINT VISUAL %s ===" % ["PASS" if _fail == 0 else "FAIL"])
	get_tree().quit(int(_fail > 0))


func _find(kind: String) -> Vector2i:
	if kind == "dry":
		return Vector2i((WorldConfig.spawn_pos() / 512.0).floor()) * 512
	var family := "snow" if kind == "water" else "lava"
	var center: Vector2 = BiomeMap.patches_of_terrain(family)[0]["center"]
	for y in range(2, 10):
		for x in range(2, 10):
			var origin := Vector2i((center / 512.0).floor() + Vector2(x, y)) * 512
			for point: Vector2 in [Vector2(264, 264), Vector2(88, 88), Vector2(424, 88), Vector2(88, 424), Vector2(424, 424)]:
				if ObstacleField.liquid_kind_at(Vector2(origin) + point) == kind:
					return origin
	return Vector2i(-1, -1)


func _frame() -> Image:
	for i in 3:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _check(ok: bool, message: String) -> void:
	_fail += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", message])
