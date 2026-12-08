class_name SettingsPanel
extends ColorRect
## Reusable settings modal overlay for both MainMenu and in-game Pause Menu.
## Synchronizes live with SettingsManager and persists to user://settings.cfg.

signal closed()

@onready var card: PanelContainer = $CenterContainer/Card
@onready var tooltip_toggle: InkToggle = $CenterContainer/Card/VBox/TooltipRow/TooltipToggle
@onready var ink_panel_toggle: InkToggle = $CenterContainer/Card/VBox/InkPanelRow/InkPanelToggle
@onready var sens_label: Label = $CenterContainer/Card/VBox/SensHeader/SensValue
@onready var sens_slider: HSlider = $CenterContainer/Card/VBox/SensSlider
@onready var fov_label: Label = $CenterContainer/Card/VBox/FovHeader/FovValue
@onready var fov_slider: HSlider = $CenterContainer/Card/VBox/FovSlider
@onready var reset_button: Button = $CenterContainer/Card/VBox/ButtonsRow/ResetButton
@onready var close_button: Button = $CenterContainer/Card/VBox/ButtonsRow/CloseButton

var _syncing_ui: bool = false
var _tween: Tween


func _ready() -> void:
	tooltip_toggle.toggled.connect(_on_tooltip_toggled)
	ink_panel_toggle.toggled.connect(_on_ink_panel_toggled)
	sens_slider.value_changed.connect(_on_sens_changed)
	fov_slider.value_changed.connect(_on_fov_changed)
	reset_button.pressed.connect(_on_reset_pressed)
	close_button.pressed.connect(_on_close_pressed)

	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.settings_changed.connect(_refresh_from_manager)

	_refresh_from_manager()


func open_panel() -> void:
	_refresh_from_manager()
	visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	modulate.a = 0.0
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.96, 0.96)
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, 0.16)
	_tween.tween_property(card, "scale", Vector2.ONE, 0.26)
	tooltip_toggle.call_deferred("grab_focus")


func close_panel() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false
	modulate.a = 1.0
	card.scale = Vector2.ONE
	closed.emit()


func _refresh_from_manager() -> void:
	if not is_node_ready():
		return
	_syncing_ui = true
	var show_tt := false
	var show_ink := true
	var sens := 1.0
	var fov := 80.0
	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		show_tt = sm.show_color_tooltip
		show_ink = sm.show_ink_panel
		sens = sm.mouse_sensitivity_scale
		fov = sm.camera_fov

	tooltip_toggle.button_pressed = show_tt
	ink_panel_toggle.button_pressed = show_ink
	sens_slider.value = sens
	sens_label.text = "%.2f×" % sens
	fov_slider.value = fov
	fov_label.text = "%d°" % roundi(fov)
	_syncing_ui = false


func _on_tooltip_toggled(toggled_on: bool) -> void:
	if _syncing_ui:
		return
	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.show_color_tooltip = toggled_on
		sm.save_settings()


func _on_ink_panel_toggled(toggled_on: bool) -> void:
	if _syncing_ui:
		return
	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.show_ink_panel = toggled_on
		sm.save_settings()


func _on_sens_changed(val: float) -> void:
	sens_label.text = "%.2f×" % val
	if _syncing_ui:
		return
	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.mouse_sensitivity_scale = val
		sm.save_settings()


func _on_fov_changed(val: float) -> void:
	fov_label.text = "%d°" % roundi(val)
	if _syncing_ui:
		return
	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.camera_fov = val
		sm.save_settings()


func _on_reset_pressed() -> void:
	if has_node("/root/SettingsManager"):
		get_node("/root/SettingsManager").reset_to_defaults()
	_refresh_from_manager()


func _on_close_pressed() -> void:
	close_panel()
