@tool
class_name InkToggle
extends Button
## Pill switch drawn in vector ink (stays crisp at any window scale).
## Behaves like any toggle Button: use `button_pressed` and the `toggled` signal.

@export var accent: Color = UiPalette.INK:
	set(value):
		accent = value
		queue_redraw()

const PILL := Vector2(48.0, 26.0)

var _knob_t: float = 0.0
var _tween: Tween


func _ready() -> void:
	text = ""
	toggle_mode = true
	flat = true
	focus_mode = Control.FOCUS_ALL
	theme_type_variation = &"MenuItem"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Button ignores _get_minimum_size(); reserve the pill's footprint explicitly.
	custom_minimum_size = PILL + Vector2(6.0, 6.0)
	_knob_t = 1.0 if button_pressed else 0.0
	toggled.connect(_on_toggled)


func _on_toggled(on: bool) -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		_knob_t = 1.0 if on else 0.0
		queue_redraw()
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_knob, _knob_t, 1.0 if on else 0.0, 0.2)


func _set_knob(v: float) -> void:
	_knob_t = v
	queue_redraw()


func _draw() -> void:
	var origin := (size - PILL) * 0.5
	var r := PILL.y * 0.5
	var on_t := clampf(_knob_t, 0.0, 1.0)
	var track := UiPalette.PAPER_DEEP.lerp(accent, on_t)

	if has_focus():
		_draw_pill(origin - Vector2(3.0, 3.0), PILL + Vector2(6.0, 6.0), UiPalette.CYAN, false, 2.0)
	_draw_pill(origin, PILL, track, true, 0.0)
	_draw_pill(origin, PILL, UiPalette.INK, false, 2.0)

	var knob_x := lerpf(origin.x + r, origin.x + PILL.x - r, _knob_t)
	var knob_c := Vector2(knob_x, origin.y + r)
	draw_circle(knob_c, r - 5.0, UiPalette.INK.lerp(UiPalette.PAPER, on_t), true, -1.0, true)

	if disabled:
		_draw_pill(origin, PILL, Color(UiPalette.PAPER, 0.55), true, 0.0)


func _draw_pill(pos: Vector2, sz: Vector2, col: Color, filled: bool, width: float) -> void:
	var r := sz.y * 0.5
	var pts := PackedVector2Array()
	var steps := 14
	for i in steps + 1:
		var a := PI * 0.5 + PI * float(i) / float(steps)
		pts.append(Vector2(pos.x + r, pos.y + r) + Vector2(cos(a), sin(a)) * r)
	for i in steps + 1:
		var a := -PI * 0.5 + PI * float(i) / float(steps)
		pts.append(Vector2(pos.x + sz.x - r, pos.y + r) + Vector2(cos(a), sin(a)) * r)
	if filled:
		draw_colored_polygon(pts, col)
	else:
		pts.append(pts[0])
		draw_polyline(pts, col, width, true)
