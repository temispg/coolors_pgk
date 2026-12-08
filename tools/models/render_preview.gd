extends SceneTree
## Dev helper: renders preview PNGs of the player figure without the editor.
## Needs a rendering window (not --headless):
##   Godot --path . --script res://tools/models/render_preview.gd --window-position -4000,-4000 -- <out_dir>

const FIGURE := preload("res://assets/models/figure/figure.scn")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	get_root().size = Vector2i(900, 700)

	var world := Node3D.new()
	get_root().add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.93, 0.93, 0.95)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.75, 0.8)
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8, 8)
	floor_mesh.mesh = plane
	world.add_child(floor_mesh)

	var colours := [
		[Vector3i(0, 0, 0), Vector3i(0, 0, 0), Vector3i(0, 0, 0)],
		[Vector3i(3, 0, 0), Vector3i(0, 2, 0), Vector3i(0, 0, 3)],
	]
	var figures: Array = []
	for i in colours.size():
		var f := FIGURE.instantiate()
		world.add_child(f)
		f.position = Vector3(-0.75 + i * 1.5, 0.0, 0.0)
		f.rotation.y = PI + (0.5 if i == 0 else -0.5)
		var mats := []
		for c in colours[i]:
			mats.append(ColorMath.create_cmy_material(c, false))
		f.set_zone_materials(mats[0], mats[1], mats[2])
		f.set_ink(ColorMath.to_rgb(Vector3i(0, 0, 3)), 2, 2)
		figures.append(f)

	var cam := Camera3D.new()
	world.add_child(cam)
	cam.position = Vector3(0.0, 1.25, 4.2)
	cam.look_at(Vector3(0.0, 0.95, 0.0))
	cam.fov = 45.0
	cam.current = true

	for frame in 40:
		for f in figures:
			f.animate(1.0 / 60.0, Vector3.ZERO, true, -0.1, false)
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out_dir.path_join("figure_front.png"))

	# Walking pose from the side.
	cam.position = Vector3(4.2, 1.2, 0.0)
	cam.look_at(Vector3(0.0, 0.95, 0.0))
	for frame in 25:
		for f in figures:
			f.animate(1.0 / 60.0, Vector3(0.0, 0.0, -5.0), true, 0.0, true)
		await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out_dir.path_join("figure_walk.png"))
	quit(0)
