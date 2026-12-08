@tool
class_name PrintMarks
extends Control
## Press-sheet decoration drawn in vector ink: registration targets and crop
## marks in the corners. Purely decorative; ignores the mouse.

@export var inset: float = 26.0:
	set(value):
		inset = value
		queue_redraw()

@export var mark_color: Color = Color(0.086, 0.082, 0.102, 0.55):
	set(value):
		mark_color = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var corners := [
		Vector2(inset, inset), Vector2(w - inset, inset),
		Vector2(inset, h - inset), Vector2(w - inset, h - inset),
	]
	for i in corners.size():
		var p: Vector2 = corners[i]
		var sx := 1.0 if i % 2 == 0 else -1.0
		var sy := 1.0 if i < 2 else -1.0
		# Crop marks: two short strokes just outside the "trim".
		draw_line(p + Vector2(-sx * 14.0, 0.0), p + Vector2(-sx * 4.0, 0.0), mark_color, 1.0, true)
		draw_line(p + Vector2(0.0, -sy * 14.0), p + Vector2(0.0, -sy * 4.0), mark_color, 1.0, true)
		# Registration target just inside the trim.
		var t := p + Vector2(sx * 16.0, sy * 16.0)
		draw_arc(t, 5.5, 0.0, TAU, 28, mark_color, 1.0, true)
		draw_line(t + Vector2(-9.0, 0.0), t + Vector2(9.0, 0.0), mark_color, 1.0, true)
		draw_line(t + Vector2(0.0, -9.0), t + Vector2(0.0, 9.0), mark_color, 1.0, true)
