@tool
class_name BodyFigure
extends Control
## Tiny paper-doll of the player's three body zones (head, torso, legs), each
## filled with the zone's real in-world colour. Flashes a zone when it changes.

@export var head_color: Color = Color.WHITE:
	set(value):
		if value != head_color:
			_flash(0)
		head_color = value
		queue_redraw()

@export var torso_color: Color = Color.WHITE:
	set(value):
		if value != torso_color:
			_flash(1)
		torso_color = value
		queue_redraw()

@export var legs_color: Color = Color.WHITE:
	set(value):
		if value != legs_color:
			_flash(2)
		legs_color = value
		queue_redraw()

var _flash_t: Array[float] = [0.0, 0.0, 0.0]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _get_minimum_size() -> Vector2:
	return Vector2(44.0, 82.0)


func _flash(zone: int) -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		return
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_flash.bind(zone), 1.0, 0.0, 0.5)


func _set_flash(v: float, zone: int) -> void:
	_flash_t[zone] = v
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var cx := w * 0.5
	var outline := Color(UiPalette.PAPER, 0.85)
	# Head
	var head_r := 9.0 + 2.0 * _flash_t[0]
	var head_c := Vector2(cx, 11.0)
	draw_circle(head_c, head_r, head_color, true, -1.0, true)
	draw_arc(head_c, head_r, 0.0, TAU, 32, outline, 1.5, true)
	# Torso
	var grow1 := 2.0 * _flash_t[1]
	var torso := Rect2(cx - 13.0 - grow1, 23.0 - grow1, 26.0 + grow1 * 2.0, 28.0 + grow1 * 2.0)
	draw_rect(torso, torso_color)
	draw_rect(torso, outline, false, 1.5)
	# Legs (two columns, one zone)
	var grow2 := 2.0 * _flash_t[2]
	var leg_l := Rect2(cx - 12.0 - grow2, 54.0, 10.0 + grow2, 26.0 + grow2)
	var leg_r := Rect2(cx + 2.0, 54.0, 10.0 + grow2, 26.0 + grow2)
	for leg in [leg_l, leg_r]:
		draw_rect(leg, legs_color)
		draw_rect(leg, outline, false, 1.5)
