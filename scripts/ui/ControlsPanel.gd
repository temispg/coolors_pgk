class_name ControlsPanel
extends ColorRect
## "Controls" overlay opened from the pause menu: every binding grouped by what
## it does, drawn as keycaps. Key names are read from the project's InputMap, so
## the guide stays correct if bindings change.

signal closed()

## Layout: columns → sections → rows. A row lists InputMap actions (StringName)
## or literal key labels (String) for inputs that aren't actions.
const COLUMNS := [
	[
		["MOVEMENT", [
			["Move", [&"move_forward", &"move_left", &"move_back", &"move_right"]],
			["Jump", [&"jump"]],
			["Look around", ["MOUSE"]],
		]],
		["GAME", [
			["Reset my colours", [&"reset_colors"]],
			["Pause menu", [&"toggle_pause"]],
		]],
	],
	[
		["FLASHLIGHT", [
			["Paint (hold)", [&"fire_flashlight"]],
			["Choose ink", [&"select_cyan", &"select_magenta", &"select_yellow"]],
			["Cycle ink", [&"cycle_color_prev", &"cycle_color_next"]],
			["Intensity", [&"intensity_up", &"intensity_down", &"cycle_intensity"]],
			["Fine tune · Hard", ["SHIFT", "WHEEL"]],
		]],
	],
]

## Keycaps for these actions are tinted with their ink.
const ACTION_INK := {
	&"select_cyan": 0,
	&"select_magenta": 1,
	&"select_yellow": 2,
}

@onready var card: PanelContainer = $CenterContainer/Card
@onready var columns_box: HBoxContainer = $CenterContainer/Card/VBox/Columns
@onready var back_button: Button = $CenterContainer/Card/VBox/ButtonsRow/BackButton

var _tween: Tween


func _ready() -> void:
	back_button.pressed.connect(close_panel)
	_build()


func open_panel() -> void:
	visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	modulate.a = 0.0
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.96, 0.96)
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, 0.16)
	_tween.tween_property(card, "scale", Vector2.ONE, 0.26)
	back_button.call_deferred("grab_focus")


func close_panel() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false
	modulate.a = 1.0
	card.scale = Vector2.ONE
	closed.emit()


# --- Building -------------------------------------------------------------------

func _build() -> void:
	for child in columns_box.get_children():
		child.queue_free()
	for column_def in COLUMNS:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 16)
		columns_box.add_child(column)
		for section_def in column_def:
			var section := VBoxContainer.new()
			section.add_theme_constant_override("separation", 7)
			column.add_child(section)
			var eyebrow := Label.new()
			eyebrow.theme_type_variation = &"Eyebrow"
			eyebrow.text = section_def[0]
			section.add_child(eyebrow)
			for row_def in section_def[1]:
				section.add_child(_make_row(row_def[0], row_def[1]))


func _make_row(action_text: String, inputs: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var label := Label.new()
	label.text = action_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 15)
	row.add_child(label)

	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 5)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(keys)

	var seen: Array[String] = []
	for input in inputs:
		var ink := -1
		var labels: Array[String] = []
		if typeof(input) == TYPE_STRING_NAME:
			labels = _labels_for_action(input)
			ink = int(ACTION_INK.get(input, -1))
		else:
			labels = [str(input)]
		for key_text in labels:
			if seen.has(key_text):
				continue
			seen.append(key_text)
			keys.add_child(_make_keycap(key_text, ink))
	return row


func _make_keycap(key_text: String, ink: int) -> Label:
	var cap := Label.new()
	cap.theme_type_variation = &"Keycap"
	cap.text = key_text
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.custom_minimum_size = Vector2(26.0, 0.0)
	if ink >= 0:
		var sb := StyleBoxFlat.new()
		sb.bg_color = UiPalette.tint(UiPalette.ink_for_channel(ink), 1)
		sb.border_color = UiPalette.INK
		sb.border_width_left = 1
		sb.border_width_top = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 3
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 8.0
		sb.content_margin_right = 8.0
		sb.content_margin_top = 3.0
		sb.content_margin_bottom = 4.0
		cap.add_theme_stylebox_override("normal", sb)
	return cap


static func _labels_for_action(action: StringName) -> Array[String]:
	var out: Array[String] = []
	if not InputMap.has_action(action):
		return out
	for event in InputMap.action_get_events(action):
		var text := ""
		if event is InputEventKey:
			var key := event as InputEventKey
			var code := key.keycode
			if code == KEY_NONE:
				code = DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode)
			text = OS.get_keycode_string(code).to_upper()
			if text == "ESCAPE":
				text = "ESC"
		elif event is InputEventMouseButton:
			match (event as InputEventMouseButton).button_index:
				MOUSE_BUTTON_LEFT:
					text = "LMB"
				MOUSE_BUTTON_RIGHT:
					text = "RMB"
				MOUSE_BUTTON_MIDDLE:
					text = "MMB"
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
					text = "WHEEL"
				_:
					text = "MOUSE %d" % (event as InputEventMouseButton).button_index
		if text != "" and not out.has(text):
			out.append(text)
	return out
