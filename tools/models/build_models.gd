extends SceneTree
## Bakes the COOLORS models from code:
##   • assets/models/figure/figure.scn         — the player character (team sketch:
##     round head with two black eyes, big rounded torso, slab arms, two short legs)
##   • assets/models/paintlight/paintlight.scn — the "PaintLight" flashlight
##   • assets/models/materials/*.tres
##
## PaintLight: a classic low-poly flashlight (10-sided faceted body, conical
## collar, wide head with a rim, faceted reflector, top button), all dark grey.
## The reflector ("Lens"), the ink nub and the three intensity LEDs light up in
## the selected ink at runtime (scripts/PaintLight.gd).
##
## Figure: every part is tagged with meta "zone" = head | torso | legs | eye; the
## head/torso/legs parts get the CMY zone materials at runtime
## (scripts/CharacterModel.gd). Proportions follow the sketch and line up with
## the BodyZone hitboxes (legs 0–0.60 m, torso 0.60–1.36 m, head above).
##
## Re-run after changes:
##   Godot --headless --path . --script res://tools/models/build_models.gd
##
## Conventions: metres; the light points along −Z; the origin sits in the middle
## of the grip so a hand (or the camera pivot) can hold it there.

const DIR_FIGURE := "res://assets/models/figure/"
const DIR_LIGHT := "res://assets/models/paintlight/"
const DIR_MAT := "res://assets/models/materials/"
const SIDES := 10

var mats: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for d in [DIR_FIGURE, DIR_LIGHT, DIR_MAT]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	_make_materials()
	var ok := _save_scene(_build_paintlight(), DIR_LIGHT + "paintlight.scn")
	ok = _save_scene(_build_figure(), DIR_FIGURE + "figure.scn") and ok
	print("[build_models] done, ok=", ok)
	quit(0 if ok else 1)


func _std(mat_name: String, albedo: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	return m


func _make_materials() -> void:
	mats["body"] = _std("light_body_dark_grey", Color(0.2, 0.2, 0.215), 0.55, 0.15)
	mats["collar"] = _std("light_collar_dark_grey", Color(0.27, 0.27, 0.285), 0.4, 0.35)
	mats["head"] = _std("light_head_dark_grey", Color(0.17, 0.17, 0.185), 0.5, 0.2)
	mats["figure"] = _std("figure_white", Color(0.97, 0.97, 0.97), 0.9)
	mats["eye"] = _std("figure_eye_black", Color(0.04, 0.04, 0.05), 0.25)
	for key in mats.keys():
		var path: String = DIR_MAT + str((mats[key] as Resource).resource_name) + ".tres"
		ResourceSaver.save(mats[key], path, ResourceSaver.FLAG_CHANGE_PATH)


func _mesh(parent: Node, node_name: String, mesh: Mesh, mat_key: String, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	if mat_key != "":
		mi.set_surface_override_material(0, mats[mat_key])
	parent.add_child(mi)
	return mi


func _own_all(root: Node, node: Node) -> void:
	for c in node.get_children():
		c.owner = root
		_own_all(root, c)


func _save_scene(root: Node, path: String) -> bool:
	_own_all(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK:
		push_error("pack failed for %s: %d" % [path, err])
		return false
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("save failed for %s: %d" % [path, err])
		return false
	print("[build_models] saved ", path)
	return true


func _build_paintlight() -> Node3D:
	var root := Node3D.new()
	root.name = "PaintLight"
	root.set_script(load("res://scripts/PaintLight.gd"))

	# Authored along +Y (tail −Y, lens +Y), turned to face −Z, and shifted so the
	# grip centre (y = −0.06) lands on the origin.
	var body := Node3D.new()
	body.name = "Body"
	body.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	body.position = Vector3(0.0, 0.0, -0.06)
	root.add_child(body)

	# Grip: flat tail cap + long thin faceted tube.
	_mesh(body, "Grip", ProcMesh.lathe(PackedVector2Array([
		Vector2(0.0, -0.135), Vector2(0.021, -0.135), Vector2(0.021, -0.135),
		Vector2(0.0255, -0.131), Vector2(0.0255, -0.131), Vector2(0.0255, 0.02),
	]), SIDES, Vector2.ONE, true), "body")

	# Collar: the cone between the grip and the head.
	_mesh(body, "Collar", ProcMesh.lathe(PackedVector2Array([
		Vector2(0.0255, 0.018), Vector2(0.0275, 0.022), Vector2(0.0275, 0.022),
		Vector2(0.045, 0.058), Vector2(0.045, 0.058), Vector2(0.0465, 0.062),
	]), SIDES, Vector2.ONE, true), "collar")

	# Head with a slightly wider front rim, open at the front.
	_mesh(body, "Head", ProcMesh.lathe(PackedVector2Array([
		Vector2(0.0465, 0.06), Vector2(0.0475, 0.064), Vector2(0.0475, 0.064),
		Vector2(0.0475, 0.112), Vector2(0.0475, 0.112), Vector2(0.0498, 0.115),
		Vector2(0.0498, 0.115), Vector2(0.0498, 0.121), Vector2(0.0498, 0.121),
		Vector2(0.0432, 0.121),
	]), SIDES, Vector2.ONE, true), "head")

	# Faceted reflector cone + bulb disc: the glowing "lens" (runtime ink material).
	# Profile runs rim → centre so the faces look into the cup (towards +Y).
	_mesh(body, "Lens", ProcMesh.lathe(PackedVector2Array([
		Vector2(0.0434, 0.1205), Vector2(0.016, 0.1005), Vector2(0.016, 0.1005),
		Vector2(0.0, 0.1005),
	]), SIDES, Vector2.ONE, true), "")

	# Power button on top of the grip, just behind the collar (+Z = top in Body space).
	_mesh(body, "Button", ProcMesh.rounded_box(Vector3(0.014, 0.02, 0.009), 0.0035, 2), "collar",
		Vector3(0.0, 0.002, 0.0262))
	# Ink indicator nub behind the button: glows in the active ink (runtime material),
	# readable from the first-person view and by the partner.
	_mesh(body, "InkNub", ProcMesh.rounded_box(Vector3(0.0145, 0.026, 0.01), 0.0045, 3), "",
		Vector3(0.0, -0.03, 0.0262))
	# Intensity LEDs (tail → front = 1/3, 2/3, 3/3): lit ones glow in the ink.
	for i in 3:
		_mesh(body, "Led%d" % (i + 1), ProcMesh.ellipsoid(Vector3(0.0042, 0.0042, 0.003), 12, 6), "",
			Vector3(0.0, -0.084 + i * 0.013, 0.0256))

	var nozzle := Marker3D.new()
	nozzle.name = "Nozzle"
	nozzle.position = Vector3(0.0, 0.0, -0.185)
	root.add_child(nozzle)
	return root


# --- Figure (player character from the team sketch) ---------------------------------

func _part(parent: Node, node_name: String, mesh: Mesh, mat_key: String, zone: String, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := _mesh(parent, node_name, mesh, mat_key, pos)
	mi.set_meta("zone", zone)
	return mi


func _pivot(parent: Node, node_name: String, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n


func _build_figure() -> Node3D:
	var root := Node3D.new()
	root.name = "Figure"
	root.set_script(load("res://scripts/CharacterModel.gd"))

	# Legs: two short rounded slabs hanging from the hips (0 → 0.60 m).
	var hips := _pivot(root, "Hips", Vector3(0.0, 0.6, 0.0))
	for side in [-1.0, 1.0]:
		var s := "L" if side < 0.0 else "R"
		var hip := _pivot(hips, "Hip" + s, Vector3(side * 0.13, 0.0, 0.0))
		_part(hip, "Leg" + s, ProcMesh.rounded_box(Vector3(0.235, 0.595, 0.25), 0.075, 6), "figure", "legs",
			Vector3(0.0, -0.3, 0.0))

	# Torso: big rounded block (0.60 → 1.37 m). Arms: slabs beside it with a small gap.
	var spine := _pivot(hips, "Spine", Vector3.ZERO)
	_part(spine, "Torso", ProcMesh.rounded_box(Vector3(0.52, 0.77, 0.34), 0.085, 7), "figure", "torso",
		Vector3(0.0, 0.385, 0.0))
	var neck := Marker3D.new()
	neck.name = "NeckTip"
	neck.position = Vector3(0.0, 0.775, 0.0)
	spine.add_child(neck)
	for side in [-1.0, 1.0]:
		var s := "L" if side < 0.0 else "R"
		var shoulder := _pivot(spine, "Shoulder" + s, Vector3(side * 0.385, 0.765, 0.0))
		_part(shoulder, "Arm" + s, ProcMesh.rounded_box(Vector3(0.215, 0.72, 0.24), 0.07, 6), "figure", "torso",
			Vector3(0.0, -0.355, 0.0))
		if side > 0.0:
			# The PaintLight sits at the end of the right arm, pointing along it.
			_pivot(shoulder, "LightMount", Vector3(0.0, -0.66, 0.0), Vector3(-PI * 0.5, 0.0, 0.0))

	# Head: a ball resting on the torso, two small black eyes up front.
	var head := _pivot(root, "HeadVisual", Vector3(0.0, 1.375, 0.0))
	_part(head, "HeadBall", ProcMesh.ellipsoid(Vector3(0.19, 0.19, 0.19), 32, 16), "figure", "head",
		Vector3(0.0, 0.185, 0.0))
	for side in [-1.0, 1.0]:
		var s := "L" if side < 0.0 else "R"
		_part(head, "Eye" + s, ProcMesh.ellipsoid(Vector3(0.016, 0.026, 0.012), 14, 8), "eye", "eye",
			Vector3(side * 0.045, 0.235, -0.172))
	return root
