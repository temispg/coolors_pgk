@tool
class_name OverprintLogo
extends Control
## The COOLORS wordmark printed as three slightly misregistered C / M / Y passes.
## The passes multiply (see overprint.gdshader), so where all three overlap the
## letters print black and the edges keep thin coloured fringes — the game's
## "C + M + Y = black" rule, used as the logo. Drifts slowly and follows the mouse.

const OVERPRINT_SHADER := preload("res://shaders/overprint.gdshader")

@export var text: String = "COOLORS":
	set(value):
		text = value
		update_minimum_size()
		queue_redraw()

@export_range(16, 200, 1) var font_size: int = 84:
	set(value):
		font_size = value
		update_minimum_size()
		queue_redraw()

## Misregistration amplitude in pixels.
@export_range(0.0, 12.0, 0.1) var drift: float = 2.6:
	set(value):
		drift = value
		update_minimum_size()
		queue_redraw()

@export var animate: bool = true

var _time: float = 0.0
var _pointer: Vector2 = Vector2.ZERO


func _ready() -> void:
	if material == null:
		var mat := ShaderMaterial.new()
		mat.shader = OVERPRINT_SHADER
		material = mat
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not animate or not is_visible_in_tree():
		return
	_time += delta
	if not Engine.is_editor_hint():
		var vp := get_viewport_rect().size
		if vp.x > 0.0 and vp.y > 0.0:
			var target := (get_viewport().get_mouse_position() / vp - Vector2(0.5, 0.5)) * 2.0
			target = target.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))
			_pointer = _pointer.lerp(target, clampf(delta * 3.0, 0.0, 1.0))
	queue_redraw()


func _cap_height() -> float:
	# Unbounded caps sit at ~0.74 em.
	return float(font_size) * 0.74


func _get_minimum_size() -> Vector2:
	var w := UiPalette.FONT_DISPLAY.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pad := drift * 2.0
	return Vector2(w + pad * 2.0, _cap_height() + pad * 2.0)


func _draw() -> void:
	var font: Font = UiPalette.FONT_DISPLAY
	var pad := drift * 2.0
	var baseline := Vector2(pad, pad + _cap_height())
	var t := _time
	var wob := drift * 0.35

	var c_off := Vector2(-1.0, -0.55) * drift + Vector2(sin(t * 0.9), cos(t * 0.7)) * wob + _pointer * drift * 0.4
	var m_off := Vector2(1.0, -0.25) * drift + Vector2(cos(t * 0.8 + 1.3), sin(t * 1.1)) * wob - _pointer * drift * 0.3
	var y_off := Vector2(0.15, 0.9) * drift + Vector2(sin(t * 0.6 + 2.4), cos(t * 0.95 + 0.6)) * wob + _pointer * Vector2(-0.2, 0.3) * drift

	draw_string(font, baseline + y_off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UiPalette.YELLOW)
	draw_string(font, baseline + c_off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UiPalette.CYAN)
	draw_string(font, baseline + m_off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UiPalette.MAGENTA)
