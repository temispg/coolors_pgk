@tool
class_name ColorLock
extends Node3D
## Colour-lock door for maze levels.
##
## Any flashlight press on the door mixes the ink into the WHOLE door (per-channel
## max, like all CMY mixing in the game: cyan then yellow → green). When the door
## matches the target swatch on its right post it dissolves over OPEN_TIME and the
## passage opens for everyone. Until then it is plain solid wall — never lethal.
## A ResetPlate in front of it wipes it back to white.
##
## The lock's front (approach side, where the swatch and the status sign face)
## is local +Z. `fine` locks use 0–255 channels with a ±tolerance (hard levels).

signal opened()

const OPEN_TIME := 3.0
const POST_W := 0.7
const LINTEL_H := 0.7

@export var target_cmy: Vector3i = Vector3i(3, 0, 0):
	set(value):
		# Clamped to the fine range here: property load order can set this before `fine`.
		target_cmy = ColorMath.clamp_fine(value)
		_refresh()

## 0–255 channels with a tolerance instead of 1/3 · 2/3 · 3/3 tiers.
@export var fine: bool = false:
	set(value):
		fine = value
		_refresh()

@export_range(0, 64) var tolerance: int = 10

## Width of the corridor the lock fills (posts included) and its height.
@export var opening_width: float = 4.0:
	set(value):
		opening_width = maxf(2.0, value)
		_rebuild()

@export var wall_height: float = 4.0:
	set(value):
		wall_height = maxf(2.5, value)
		_rebuild()

@export var thickness: float = 0.5:
	set(value):
		thickness = maxf(0.2, value)
		_rebuild()

var _state: Vector3i = Vector3i.ZERO
var _open: bool = false
var _fade: float = 0.0
var _built: bool = false

var _door_body: StaticBody3D
var _door_shape: CollisionShape3D
var _door_mesh: MeshInstance3D
var _door_mat: StandardMaterial3D
var _swatch_mesh: MeshInstance3D
var _swatch_mat: StandardMaterial3D
var _status: Label3D


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group("ink_targets")
	add_to_group("color_locks")
	if has_node("/root/NetworkManager"):
		get_node("/root/NetworkManager").full_level_reset_requested.connect(_on_full_level_reset)


func _process(delta: float) -> void:
	if not _open or _fade >= 1.0 or Engine.is_editor_hint():
		return
	_fade = minf(1.0, _fade + delta / OPEN_TIME)
	_apply_door_fade()
	if _fade >= 1.0:
		_door_body.collision_layer = 0
		_door_mesh.visible = false
		_set_status("OPEN", UiPalette.GREEN)


# --- Ink target API (see NetworkManager.paint_ink_target) -------------------------

func is_fine() -> bool:
	return fine


func get_ink_state() -> Vector3i:
	return _state


## Result of mixing `incoming` into the door (does not apply it).
func mix_ink(incoming: Vector3i) -> Vector3i:
	var mixed := Vector3i(maxi(_state.x, incoming.x), maxi(_state.y, incoming.y), maxi(_state.z, incoming.z))
	return ColorMath.clamp_fine(mixed) if fine else ColorMath.clamp_cmy(mixed)


func set_ink_state(state: Vector3i) -> void:
	# Once matched the lock stays open: further paint and reset plates are ignored.
	if _open:
		return
	_state = state
	_refresh()
	if progress() == "match" and not _open:
		_begin_open()


## "match" / "over" / "under" against the target swatch.
func progress() -> String:
	return ColorMath.ink_progress(_state, target_cmy, tolerance if fine else 0)


func is_open() -> bool:
	return _open


func get_hover_info(kind: String) -> Dictionary:
	if kind == "swatch":
		return {"title": "Target colour", "cmy": target_cmy, "has_color": true, "fine": fine}
	return {"title": "Colour Lock", "cmy": _state, "has_color": _state != Vector3i.ZERO, "fine": fine}


# --- Building -------------------------------------------------------------------

func _frame_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.235, 0.265)
	m.roughness = 0.55
	return m


func _box(parent: Node, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _shape(body: StaticBody3D, size: Vector3, pos: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)
	return cs


func _rebuild() -> void:
	if not is_node_ready():
		return
	for c in get_children():
		c.free()
	var w := opening_width
	var h := wall_height
	var d := thickness
	var door_w := w - POST_W * 2.0
	var door_h := h - LINTEL_H
	var frame_mat := _frame_material()

	# Posts + lintel: permanent solid frame.
	var frame_body := StaticBody3D.new()
	frame_body.name = "Frame"
	frame_body.collision_layer = 1
	frame_body.collision_mask = 0
	add_child(frame_body)
	for side in [-1.0, 1.0]:
		var px: float = side * (w - POST_W) * 0.5
		_box(frame_body, "Post" + ("L" if side < 0.0 else "R"), Vector3(POST_W, h, d + 0.12), Vector3(px, h * 0.5, 0.0), frame_mat)
		_shape(frame_body, Vector3(POST_W, h, d + 0.12), Vector3(px, h * 0.5, 0.0))
	_box(frame_body, "Lintel", Vector3(w, LINTEL_H, d + 0.12), Vector3(0.0, door_h + LINTEL_H * 0.5, 0.0), frame_mat)
	_shape(frame_body, Vector3(w, LINTEL_H, d + 0.12), Vector3(0.0, door_h + LINTEL_H * 0.5, 0.0))

	# Door: the paintable lock itself.
	_door_body = StaticBody3D.new()
	_door_body.name = "Door"
	_door_body.collision_layer = 1
	_door_body.collision_mask = 0
	_door_body.set_meta("ink_owner", self)
	_door_body.set_meta("hover_owner", self)
	_door_body.set_meta("hover_kind", "door")
	add_child(_door_body)
	_door_mat = StandardMaterial3D.new()
	_door_mesh = _box(_door_body, "DoorMesh", Vector3(door_w, door_h, d), Vector3(0.0, door_h * 0.5, 0.0), _door_mat)
	_door_shape = _shape(_door_body, Vector3(door_w, door_h, d), Vector3(0.0, door_h * 0.5, 0.0))

	# Target swatch on the right post (as seen from the approach side), eye level.
	var post_x := (w - POST_W) * 0.5
	var face_z := (d + 0.12) * 0.5
	var white := ColorMath.create_cmy_material(ColorMath.WHITE, false)
	_box(self, "SwatchFrame", Vector3(0.62, 0.62, 0.04), Vector3(post_x, 1.6, face_z + 0.02), white)
	_swatch_mat = StandardMaterial3D.new()
	_swatch_mesh = _box(self, "Swatch", Vector3(0.5, 0.5, 0.05), Vector3(post_x, 1.6, face_z + 0.04), _swatch_mat)
	var swatch_body := StaticBody3D.new()
	swatch_body.name = "SwatchBody"
	swatch_body.collision_layer = 1
	swatch_body.collision_mask = 0
	swatch_body.set_meta("hover_owner", self)
	swatch_body.set_meta("hover_kind", "swatch")
	add_child(swatch_body)
	_shape(swatch_body, Vector3(0.62, 0.62, 0.08), Vector3(post_x, 1.6, face_z + 0.04))
	var target_label := _label("TARGET", 30, Color(0.95, 0.93, 0.9), UiPalette.FONT_MONO_CAPS)
	target_label.position = Vector3(post_x, 2.05, face_z + 0.02)
	add_child(target_label)

	# Status sign on the lintel: general feedback only (no per-channel hints).
	_status = _label("PAINT TO MATCH THE TARGET", 40, Color(0.95, 0.93, 0.9), UiPalette.FONT_MONO_CAPS)
	_status.position = Vector3(0.0, door_h + LINTEL_H * 0.5, face_z + 0.01)
	add_child(_status)

	_built = true
	_refresh()


func _label(text: String, size: int, color: Color, font: Font) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = 0
	l.double_sided = false
	l.shaded = false
	return l


func _refresh() -> void:
	if not _built:
		return
	var rgb := ColorMath.ink_to_rgb(_state, fine)
	_apply_paint_material(_door_mat, rgb, _state == Vector3i.ZERO)
	_apply_paint_material(_swatch_mat, ColorMath.ink_to_rgb(target_cmy, fine), false)
	if _open:
		return
	match progress():
		"match":
			_set_status("MATCH — OPENING", UiPalette.GREEN.lightened(0.3))
		"over":
			_set_status("TOO MUCH INK — USE THE RESET PLATE", UiPalette.RED.lightened(0.35))
		_:
			if _state == Vector3i.ZERO:
				_set_status("PAINT TO MATCH THE TARGET", Color(0.95, 0.93, 0.9))
			else:
				_set_status("NOT ENOUGH INK YET", Color(1.0, 0.86, 0.35))


func _apply_paint_material(mat: StandardMaterial3D, rgb: Color, is_white: bool) -> void:
	mat.albedo_color = rgb
	mat.roughness = 0.9
	mat.metallic = 0.0
	mat.emission_enabled = true
	mat.emission = rgb
	mat.emission_energy_multiplier = 0.25 if is_white else 0.4


func _set_status(text: String, color: Color) -> void:
	if _status != null:
		_status.text = text
		_status.modulate = color


func _begin_open() -> void:
	_open = true
	_fade = 0.0
	_door_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_refresh()
	_set_status("MATCH — OPENING", UiPalette.GREEN.lightened(0.3))
	opened.emit()


func _apply_door_fade() -> void:
	var c := _door_mat.albedo_color
	c.a = 1.0 - _fade
	_door_mat.albedo_color = c
	_door_mat.emission_energy_multiplier = 0.4 + 1.6 * sin(_fade * PI)
	_door_mesh.scale = Vector3(1.0, 1.0, 1.0 - 0.6 * _fade)


func _close_instantly() -> void:
	_open = false
	_fade = 0.0
	_state = Vector3i.ZERO
	_door_body.collision_layer = 1
	_door_mesh.visible = true
	_door_mesh.scale = Vector3.ONE
	_door_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	_refresh()


func _on_full_level_reset(_reason: String) -> void:
	_close_instantly()
