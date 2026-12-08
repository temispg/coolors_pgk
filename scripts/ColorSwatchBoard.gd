@tool
class_name ColorSwatchBoard
extends Node3D
## Reference CMY swatch wall for Station A in Test_Sandbox.
## Displays 1/3, 2/3, 3/3 Cyan, Magenta, Yellow swatches plus key mixed shades and lethal Black.


func _ready() -> void:
	_build_board()


func _build_board() -> void:
	for child in get_children():
		child.queue_free()

	var swatches := [
		# Row 0: Cyan 1/3, 2/3, 3/3
		{"cmy": Vector3i(1, 0, 0), "title": "Cyan 1/3\n(1,0,0)"},
		{"cmy": Vector3i(2, 0, 0), "title": "Cyan 2/3\n(2,0,0)"},
		{"cmy": Vector3i(3, 0, 0), "title": "Cyan 3/3\n(3,0,0)"},
		# Row 1: Magenta 1/3, 2/3, 3/3
		{"cmy": Vector3i(0, 1, 0), "title": "Magenta 1/3\n(0,1,0)"},
		{"cmy": Vector3i(0, 2, 0), "title": "Magenta 2/3\n(0,2,0)"},
		{"cmy": Vector3i(0, 3, 0), "title": "Magenta 3/3\n(0,3,0)"},
		# Row 2: Yellow 1/3, 2/3, 3/3
		{"cmy": Vector3i(0, 0, 1), "title": "Yellow 1/3\n(0,0,1)"},
		{"cmy": Vector3i(0, 0, 2), "title": "Yellow 2/3\n(0,0,2)"},
		{"cmy": Vector3i(0, 0, 3), "title": "Yellow 3/3\n(0,0,3)"},
		# Row 3: Mixed shades
		{"cmy": Vector3i(3, 0, 3), "title": "Green\n(3,0,3)"},
		{"cmy": Vector3i(3, 3, 0), "title": "Blue\n(3,3,0)"},
		{"cmy": Vector3i(0, 3, 3), "title": "Red\n(0,3,3)"},
		# Row 4: Intermediate mixes + Lethal Black
		{"cmy": Vector3i(1, 2, 0), "title": "Mid-Blue\n(1,2,0)"},
		{"cmy": Vector3i(1, 1, 2), "title": "Muted Gold\n(1,1,2)"},
		{"cmy": Vector3i(3, 3, 3), "title": "BLACK (LETHAL)\n(3,3,3)"},
	]

	var cols := 3
	var cell_w := 1.45
	var cell_h := 0.85

	# Backing frame
	var back := MeshInstance3D.new()
	var back_mesh := BoxMesh.new()
	back_mesh.size = Vector3(cols * cell_w + 0.5, 5 * cell_h + 0.8, 0.16)
	back.mesh = back_mesh
	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = Color(0.88, 0.88, 0.9, 1.0)
	back_mat.roughness = 0.95
	back.material_override = back_mat
	back.position = Vector3(0.0, 2.35, -0.1)
	add_child(back)

	var header := Label3D.new()
	header.text = "CMY REFERENCE SWATCHES (1/3, 2/3, 3/3 & MIXES)"
	header.position = Vector3(0.0, 4.75, 0.05)
	header.pixel_size = 0.006
	header.font_size = 34
	header.modulate = Color(0.08, 0.08, 0.1, 1.0)
	header.outline_size = 6
	header.outline_modulate = Color(1, 1, 1, 0.9)
	add_child(header)

	for i in range(swatches.size()):
		@warning_ignore("integer_division")
		var row: int = i / cols
		var col: int = i % cols
		var item: Dictionary = swatches[i]
		var cmy: Vector3i = item["cmy"]

		var tile := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(1.22, 0.66, 0.12)
		tile.mesh = mesh
		tile.material_override = ColorMath.create_cmy_material(cmy, false)

		var x := (col - 1) * cell_w
		var y := 4.05 - row * cell_h
		tile.position = Vector3(x, y, 0.02)
		add_child(tile)

		var lbl := Label3D.new()
		lbl.text = item["title"]
		lbl.position = Vector3(x, y, 0.1)
		lbl.pixel_size = 0.0045
		lbl.font_size = 28
		var rgb := ColorMath.to_rgb(cmy)
		var luma := rgb.r * 0.299 + rgb.g * 0.587 + rgb.b * 0.114
		lbl.modulate = Color(1, 1, 1) if luma < 0.45 else Color(0.06, 0.06, 0.08)
		add_child(lbl)
