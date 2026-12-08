@tool
class_name Reticle
extends Control
## First-person crosshair: an ink ring with a paper halo (readable on the white
## world and on saturated paint) and a centre dot in the flashlight's colour.

@export var color: Color = Color(0, 1, 1, 1):
	set(value):
		color = value
		queue_redraw()

@export var radius: float = 9.0:
	set(value):
		radius = value
		queue_redraw()

var _pulse: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Short scale pulse, e.g. when the flashlight ink or tier changes.
func pulse() -> void:
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_pulse, 1.0, 0.0, 0.28)


func _set_pulse(v: float) -> void:
	_pulse = v
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := radius + 4.0 * _pulse
	var halo := Color(UiPalette.PAPER, 0.75)
	var ink := Color(UiPalette.INK, 0.9)
	# Ring broken into four arcs, like a camera focus mark.
	for q in 4:
		var a0 := q * TAU / 4.0 + 0.32
		var a1 := (q + 1) * TAU / 4.0 - 0.32
		draw_arc(c, r, a0, a1, 10, halo, 4.0, true)
		draw_arc(c, r, a0, a1, 10, ink, 2.0, true)
	draw_circle(c, 4.5, halo, true, -1.0, true)
	draw_circle(c, 3.4, color, true, -1.0, true)
	draw_arc(c, 3.4, 0.0, TAU, 16, ink, 1.0, true)
