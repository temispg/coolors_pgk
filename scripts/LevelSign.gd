@tool
class_name LevelSign
extends Node3D
## Paper sign in the COOLORS print style: a mono eyebrow, a title, a short body
## and an optional colour recipe drawn with real swatches ("■ + ■ = ■").
## Used for the 1–2 line level intros and for the maze dead-end hints.
## Faces local +Z. `freestanding` adds two posts; otherwise it hangs on a wall.

@export var eyebrow: String = "LEVEL 02":
	set(value):
		eyebrow = value
		_rebuild()

@export var title: String = "Colour Lock":
	set(value):
		title = value
		_rebuild()

@export_multiline var body: String = "":
	set(value):
		body = value
		_rebuild()

## Recipe swatches as flat triplets: inks first, the result last.
## Example: [3,0,0, 0,0,3, 3,0,3] → cyan + yellow = green.
@export var recipe: PackedInt32Array = PackedInt32Array():
	set(value):
		recipe = value
		_rebuild()

## Recipe values are 0–255 instead of tiers.
@export var fine_recipe: bool = false:
	set(value):
		fine_recipe = value
		_rebuild()

@export var board_size: Vector2 = Vector2(3.0, 1.4):
	set(value):
		board_size = value
		_rebuild()

@export var freestanding: bool = true:
	set(value):
		freestanding = value
		_rebuild()


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_node_ready():
		return
	for c in get_children():
		c.free()
	var w := board_size.x
	var h := board_size.y
	var base_y := 1.0 if freestanding else 0.0
	var centre := Vector3(0.0, base_y + h * 0.5, 0.0)

	var ink_mat := StandardMaterial3D.new()
	ink_mat.albedo_color = Color(0.24, 0.235, 0.265)
	ink_mat.roughness = 0.55
	var paper := ColorMath.create_cmy_material(ColorMath.WHITE, false)

	_box("Back", Vector3(w + 0.08, h + 0.08, 0.06), centre + Vector3(0.0, 0.0, -0.04), ink_mat)
	_box("Face", Vector3(w, h, 0.04), centre, paper)
	# C / M / Y strip along the top edge.
	var inks := [UiPalette.CYAN, UiPalette.MAGENTA, UiPalette.YELLOW]
	for i in 3:
		var m := StandardMaterial3D.new()
		m.albedo_color = inks[i]
		m.emission_enabled = true
		m.emission = inks[i]
		m.emission_energy_multiplier = 0.3
		_box("Strip%d" % i, Vector3(w / 3.0, 0.06, 0.045), centre + Vector3(-w / 3.0 + i * w / 3.0, h * 0.5 - 0.03, 0.002), m)
	if freestanding:
		for side in [-1.0, 1.0]:
			_box("Post", Vector3(0.08, base_y, 0.08), Vector3(side * (w * 0.5 - 0.25), base_y * 0.5, -0.04), ink_mat)

	var top := centre.y + h * 0.5 - 0.2
	var x0 := -w * 0.5 + 0.18
	var z := 0.025
	_text(eyebrow, UiPalette.FONT_MONO_CAPS, 26, UiPalette.INK_MUTED, Vector3(x0, top, z))
	_text(title, UiPalette.FONT_DISPLAY_BOLD, 52, UiPalette.INK, Vector3(x0, top - 0.17, z))
	var next_y := top - 0.45
	if body != "":
		var b := _text(body, UiPalette.FONT_BODY, 30, UiPalette.INK_SOFT, Vector3(x0, next_y, z))
		b.width = (w - 0.36) / b.pixel_size
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Rough wrap estimate (≈0.055 m per character at this size).
		var est_lines := maxi(1 + body.count("\n"), ceili(body.length() * 0.064 / (w - 0.36)))
		next_y -= 0.15 * est_lines + 0.08

	var count := recipe.size() / 3
	if count >= 2:
		var sw := 0.3
		var gap := 0.22
		var x := x0
		var y := maxf(next_y - 0.2, centre.y - h * 0.5 + 0.24)
		for i in count:
			var v := Vector3i(recipe[i * 3], recipe[i * 3 + 1], recipe[i * 3 + 2])
			var rgb := ColorMath.ink_to_rgb(v, fine_recipe)
			var m := StandardMaterial3D.new()
			m.albedo_color = rgb
			m.emission_enabled = true
			m.emission = rgb
			m.emission_energy_multiplier = 0.4
			_box("Swatch%d" % i, Vector3(sw, sw, 0.03), Vector3(x + sw * 0.5, y, 0.03), m)
			_box("SwatchEdge%d" % i, Vector3(sw + 0.03, sw + 0.03, 0.02), Vector3(x + sw * 0.5, y, 0.022), ink_mat)
			x += sw
			if i < count - 1:
				var op := "=" if i == count - 2 else "+"
				_text(op, UiPalette.FONT_DISPLAY_BOLD, 40, UiPalette.INK, Vector3(x + gap * 0.5 - 0.04, y + 0.07, z))
				x += gap


func _box(node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	return mi


func _text(text: String, font: Font, size: int, color: Color, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.position = pos
	add_child(l)
	return l
