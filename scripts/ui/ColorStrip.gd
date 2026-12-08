@tool
class_name ColorStrip
extends Control
## Printer's colour-control strip: the game's 1/3 · 2/3 · 3/3 tiers for each
## ink, then the two-ink overprints and the black that kills you.

@export var cell: float = 14.0:
	set(value):
		cell = value
		update_minimum_size()
		queue_redraw()

@export var gap: float = 2.0:
	set(value):
		gap = value
		update_minimum_size()
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _colors() -> Array[Color]:
	var out: Array[Color] = []
	for ink in [UiPalette.CYAN, UiPalette.MAGENTA, UiPalette.YELLOW]:
		for tier in [1, 2, 3]:
			out.append(UiPalette.tint(ink, tier))
	out.append(UiPalette.BLUE)
	out.append(UiPalette.RED)
	out.append(UiPalette.GREEN)
	out.append(UiPalette.INK)
	return out


func _get_minimum_size() -> Vector2:
	var n := _colors().size()
	# Extra gaps between the three tier groups and the overprint group.
	return Vector2(n * cell + (n - 1) * gap + 3.0 * cell * 0.5, cell)


func _draw() -> void:
	var x := 0.0
	var cols := _colors()
	for i in cols.size():
		if i > 0 and i % 3 == 0 and i <= 9:
			x += cell * 0.5
		var r := Rect2(x, 0.0, cell, cell)
		draw_rect(r, cols[i])
		x += cell + gap
	draw_rect(Rect2(Vector2.ZERO, Vector2(x - gap, cell)), Color(0.086, 0.082, 0.102, 0.25), false, 1.0)
