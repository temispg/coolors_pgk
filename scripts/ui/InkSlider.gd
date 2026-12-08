@tool
class_name InkSlider
extends HSlider
## HSlider with a vector-drawn grabber (crisp at any scale) and an accent-ink
## fill. The theme draws the track; this script hides the bitmap grabber icons.

@export var accent: Color = UiPalette.INK:
	set(value):
		accent = value
		_apply_fill()
		queue_redraw()

const GRABBER := 22

var _hovered: bool = false
var _dragging: bool = false


func _ready() -> void:
	# Swap the bitmap grabber for an invisible one of the same size (the vector
	# grabber is drawn in _draw). Skipped in the editor so saving the scene
	# doesn't embed the runtime texture.
	if not Engine.is_editor_hint():
		var blank := ImageTexture.create_from_image(Image.create(GRABBER, GRABBER, false, Image.FORMAT_RGBA8))
		for slot in [&"grabber", &"grabber_highlight", &"grabber_disabled"]:
			add_theme_icon_override(slot, blank)
	_apply_fill()
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	if Engine.is_editor_hint():
		return
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	drag_started.connect(_set_dragging.bind(true))
	drag_ended.connect(func(_changed: bool) -> void: _set_dragging(false))
	value_changed.connect(func(_v: float) -> void: queue_redraw())


func _apply_fill() -> void:
	if not is_inside_tree() and not is_node_ready():
		return
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.set_corner_radius_all(3)
	fill.content_margin_top = 3.0
	fill.content_margin_bottom = 3.0
	add_theme_stylebox_override(&"grabber_area", fill)
	add_theme_stylebox_override(&"grabber_area_highlight", fill)


func _set_hovered(on: bool) -> void:
	_hovered = on
	queue_redraw()


func _set_dragging(on: bool) -> void:
	_dragging = on
	queue_redraw()


func _draw() -> void:
	var fill_ratio := clampf(get_as_ratio(), 0.0, 1.0)
	var r := GRABBER * 0.5
	var c := Vector2(fill_ratio * (size.x - GRABBER) + r, size.y * 0.5)
	var active := _hovered or _dragging or has_focus()
	if has_focus():
		draw_arc(c, r + 3.0, 0.0, TAU, 32, UiPalette.CYAN, 2.0, true)
	draw_circle(c, r - 1.5, accent if _dragging else UiPalette.PAPER, true, -1.0, true)
	draw_arc(c, r - 1.5, 0.0, TAU, 32, UiPalette.INK, 2.5 if active else 2.0, true)
	if not _dragging:
		draw_circle(c, 3.0, UiPalette.INK, true, -1.0, true)
