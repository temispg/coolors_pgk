extends SceneTree
## Dev helper: prints the structure of an imported model scene.
## Godot --headless --path . --script res://tools/models/inspect_model.gd -- res://path/to/model.glb

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("usage: --script res://tools/models/inspect_model.gd -- res://path/to/model.glb")
		quit(1)
		return
	var path := args[0]
	var packed: PackedScene = load(path)
	var root := packed.instantiate()
	get_root().add_child(root)
	_print_tree(root, 0)
	for skel in root.find_children("*", "Skeleton3D", true, false):
		var s := skel as Skeleton3D
		print("Skeleton ", s.name, " bones=", s.get_bone_count(), " xform=", s.transform)
		for bn in ["pelvis", "spine_01", "spine_02", "neck_01", "head", "clavicle.r", "upperarm.r", "lowerarm.r", "hand.r", "upperarm.l", "thigh.l", "calf.l", "foot.l"]:
			var i := s.find_bone(bn)
			if i >= 0:
				var g := s.get_bone_global_rest(i)
				print("  %-12s pos=%s  x=%s y=%s z=%s" % [bn, g.origin.snapped(Vector3.ONE * 0.001), g.basis.x.snapped(Vector3.ONE * 0.01), g.basis.y.snapped(Vector3.ONE * 0.01), g.basis.z.snapped(Vector3.ONE * 0.01)])
	for ap in root.find_children("*", "AnimationPlayer", true, false):
		var a := ap as AnimationPlayer
		for n in a.get_animation_list():
			var anim := a.get_animation(n)
			print("  anim ", n, " len=", snappedf(anim.length, 0.01), " loop=", anim.loop_mode, " tracks=", anim.get_track_count())
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		print("Mesh ", m.name, " surfaces=", m.mesh.get_surface_count(), " skin=", m.skin != null, " skeleton=", m.skeleton)
		for si in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(si)
			var arr := m.mesh.surface_get_arrays(si)
			print("   surf ", si, " mat=", mat.resource_name if mat else "-", " albedo=", (mat as BaseMaterial3D).albedo_color if mat is BaseMaterial3D else "-", " verts=", (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), " idx=", (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if arr[Mesh.ARRAY_INDEX] != null else 0, " bones/v=", (arr[Mesh.ARRAY_BONES] as PackedInt32Array).size() / max(1, (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
	quit(0)


func _print_tree(n: Node, d: int) -> void:
	var extra := ""
	if n is Node3D:
		extra = " pos=%s rot=%s scale=%s" % [(n as Node3D).position.snapped(Vector3.ONE * 0.001), (n as Node3D).rotation_degrees.snapped(Vector3.ONE * 0.1), (n as Node3D).scale.snapped(Vector3.ONE * 0.01)]
	print("  ".repeat(d), n.name, " <", n.get_class(), ">", extra)
	if d < 4:
		for c in n.get_children():
			_print_tree(c, d + 1)
