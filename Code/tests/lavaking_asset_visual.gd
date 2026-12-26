extends Node
var _out := ""
func _ready():
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): _out = arg.trim_prefix("--out=")
	_run.call_deferred()
func _run():
	var asset := load("res://assets/hd2d/enemies/lavaking/lavaking.glb") as PackedScene
	if asset == null:
		get_tree().quit(1);return
	var model := asset.instantiate() as Node3D
	var sk := model.find_children("*", "Skeleton3D", true, false)
	var ap := model.find_children("*", "AnimationPlayer", true, false)
	print("SKELETONS ", sk.size(), " AP ", ap.size())
	if sk.size()!=1 or ap.size()!=1:
		get_tree().quit(1);return
	var skeleton := sk[0] as Skeleton3D
	var anim := ap[0] as AnimationPlayer
	print("BONES ",skeleton.get_bone_count()," CLIPS ",anim.get_animation_list())
	if skeleton.get_bone_count()!=15 or anim.get_animation_list().size()!=11:
		get_tree().quit(1);return
	var vp := SubViewport.new()
	vp.size=Vector2i(128,128); vp.transparent_bg=true; vp.own_world_3d=true;vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(vp);vp.add_child(model)
	var env := WorldEnvironment.new()
	var res := Environment.new()
	res.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;res.ambient_light_color=Color("b9d3e2");res.ambient_light_energy=0.66
	env.environment=res;vp.add_child(env)
	var light:=DirectionalLight3D.new()
	light.rotation_degrees=Vector3(-45,-35,0); light.light_color=Color("ffcf93");light.light_energy=1.1;vp.add_child(light)
	var cam:=Camera3D.new();cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=5.8;vp.add_child(cam)
	cam.look_at_from_position(Vector3(0,5.8,8.15),Vector3.ZERO);cam.current=true
	cam.position += cam.basis.y * 0.8
	var picture := TextureRect.new(); picture.texture=vp.get_texture(); picture.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST;picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;picture.size=Vector2(384,384);add_child(picture)
	var fails:=0
	var count:=0
	for name in ["idle","walk","stomp_windup","stomp","sweep_windup","sweep","eruption_windup","eruption","phase_change","hurt","die"]:
		if not anim.has_animation(name):fails+=1;continue
		for heading in range(8):
			model.rotation.y=float(heading)*TAU/8.0
			for fraction in [0.0,0.33,0.66,0.99]:
				anim.play(name)
				anim.seek(anim.get_animation(name).length*fraction,true)
				anim.pause()
				await get_tree().process_frame
				if DisplayServer.get_name()!="headless":
					await RenderingServer.frame_post_draw
					var img:=vp.get_texture().get_image()
					var rect:=img.get_used_rect()
					if rect.size.x<15 or rect.size.y<15 or rect.position.x<2 or rect.position.y<2 or rect.end.x>126 or rect.end.y>126:
						fails+=1;print("FAIL clip ",name," ",heading," ",fraction," ",rect)
					if not _out.is_empty() and (heading==1 or heading==5) and fraction in [0.0,0.66]:
						img.save_png(_out.path_join("%s-%d-%d.png"%[name,heading,roundi(fraction*100)]))
				count+=1
	print("LAVA KING ASSET ", "STRUCTURE" if DisplayServer.get_name()=="headless" else "GRAPHICS", " SAMPLES ",count," FAILURES ",fails)
	get_tree().quit(int(fails!=0))
