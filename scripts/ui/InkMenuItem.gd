@tool
class_name InkMenuItem
extends Button
## Large typographic main-menu entry: a mono index number, a display-font title
## and a caption. On hover / keyboard focus a slanted highlighter stroke in the
## entry's accent ink sweeps in behind the title (like a flashlight paint pass).

signal highlight_changed(item: InkMenuItem, highlighted: bool)

@export var index_text: String = "01":
	set(value):
		index_text = value
		queue_redraw()

@export var title: String = "Play":
	set(value):
		title = value
		_fit_size()
		queue_redraw()

@export var caption: String = "":
	set(value):
		caption = value
		queue_redraw()

@export var accent: Color = UiPalette.CYAN:
	set(value):
		accent = value
		queue_redraw()

@export_range(12, 64, 1) var title_size: int = 30:
	set(value):
		title_size = value
		_fit_size()
		queue_redraw()

## Hide the caption when something else occupies the space to the right.
@export var show_caption: bool = true:
	set(value):
		show_caption = value
		queue_redraw()

## Keeps the highlighter on while this entry's panel is open elsewhere.
var active: bool = false:
	set(value):
		if active == value:
			return
		active = value
		if is_node_ready():
			_refresh_highlight()

const INDEX_SIZE := 13
const CAPTION_SIZE := 14
const TITLE_X := 46.0
const STROKE_PAD := 12.0
const SHIFT := 10.0

var _t: float = 0.0
var _tween: Tween
var _hovered: bool = false


func _ready() -> void:
	text = ""
	flat = true
	focus_mode = Control.FOCUS_ALL
	theme_type_variation = &"MenuItem"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_fit_size()
	if Engine.is_editor_hint():
		return
	mouse_entered.connect(_on_mouse_hover.bind(true))
	mouse_exited.connect(_on_mouse_hover.bind(false))
	focus_entered.connect(_refresh_highlight)
	focus_exited.connect(_refresh_highlight)


func _on_mouse_hover(inside: bool) -> void:
	_hovered = inside
	_refresh_highlight()


## Button ignores _get_minimum_size(), so the drawn layout is reserved via
## custom_minimum_size instead.
func _fit_size() -> void:
	var w := UiPalette.FONT_DISPLAY_BOLD.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	custom_minimum_size = Vector2(TITLE_X + w + STROKE_PAD * 2.0 + SHIFT, maxf(52.0, title_size * 1.9))


func is_highlighted() -> bool:
	return (_hovered or has_focus() or active) and not disabled


func _refresh_highlight() -> void:
	var on := is_highlighted()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_t, _t, 1.0 if on else 0.0, 0.22 if on else 0.16)
	highlight_changed.emit(self, on)


func _set_t(value: float) -> void:
	_t = value
	queue_redraw()


func _draw() -> void:
	var title_font: Font = UiPalette.FONT_DISPLAY_BOLD
	var mono: Font = UiPalette.FONT_MONO_CAPS
	var body: Font = UiPalette.FONT_BODY
	var h := size.y
	var cap_h := title_size * 0.74
	var baseline := (h + cap_h) * 0.5
	var is_down := get_draw_mode() == DRAW_PRESSED or get_draw_mode() == DRAW_HOVER_PRESSED
	var shift := SHIFT * _t
	var title_w := title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x

	var ink := UiPalette.INK
	var dim := 0.35 if disabled else 1.0

	# Index number, with a short rule that grows on highlight.
	var idx_col := UiPalette.INK_MUTED.lerp(ink, _t)
	idx_col.a *= dim
	draw_string(mono, Vector2(0.0, baseline - cap_h * 0.5 + INDEX_SIZE * 0.36), index_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, INDEX_SIZE, idx_col)
	var rule_y := baseline - cap_h * 0.5
	draw_line(Vector2(24.0, rule_y), Vector2(24.0 + 12.0 * _t, rule_y), idx_col, 2.0)

	# Highlighter stroke — a slanted marker pass in the accent ink.
	if _t > 0.001:
		var x0 := TITLE_X - STROKE_PAD + shift
		var w := (title_w + STROKE_PAD * 2.0) * _t
		var top := baseline - cap_h - 9.0
		var bottom := baseline + 9.0
		var skew := 7.0
		var col := ink if is_down else accent
		draw_colored_polygon(PackedVector2Array([
			Vector2(x0 + skew, top), Vector2(x0 + w + skew, top),
			Vector2(x0 + w - skew, bottom), Vector2(x0 - skew, bottom),
		]), col)

	var title_col := (UiPalette.PAPER if is_down else ink)
	title_col.a *= dim
	draw_string(title_font, Vector2(TITLE_X + shift, baseline), title,
		HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, title_col)

	# Caption slides out to the right of the title.
	if show_caption and caption != "" and _t > 0.01:
		var cap_col := UiPalette.INK_SOFT
		cap_col.a = _t * dim
		var cx := TITLE_X + shift + title_w + STROKE_PAD + 18.0 + 8.0 * (1.0 - _t)
		draw_string(body, Vector2(cx, baseline - cap_h * 0.5 + CAPTION_SIZE * 0.36), caption,
			HORIZONTAL_ALIGNMENT_LEFT, -1, CAPTION_SIZE, cap_col)
