extends Node
## Autoload singleton managing persistent user settings (user://settings.cfg).
## Includes the Color Hover Tooltip toggle (disabled by default), the Flashlight Ink panel
## toggle (enabled by default), mouse sensitivity, and FOV.

const SETTINGS_PATH := "user://settings.cfg"
const SECTION_GAMEPLAY := "gameplay"

signal settings_changed()
signal color_tooltip_changed(enabled: bool)
signal ink_panel_changed(enabled: bool)
signal mouse_sensitivity_changed(multiplier: float)
signal fov_changed(fov_deg: float)

## Off by default: colour recipes are part of the puzzle; players can opt in.
var show_color_tooltip: bool = false:
	set(value):
		if show_color_tooltip == value:
			return
		show_color_tooltip = value
		color_tooltip_changed.emit(show_color_tooltip)
		settings_changed.emit()

## Bottom-centre HUD panel showing the selected flashlight ink and intensity.
var show_ink_panel: bool = true:
	set(value):
		if show_ink_panel == value:
			return
		show_ink_panel = value
		ink_panel_changed.emit(show_ink_panel)
		settings_changed.emit()

var mouse_sensitivity_scale: float = 1.0:
	set(value):
		var clamped := clampf(value, 0.25, 2.5)
		if is_equal_approx(mouse_sensitivity_scale, clamped):
			return
		mouse_sensitivity_scale = clamped
		mouse_sensitivity_changed.emit(mouse_sensitivity_scale)
		settings_changed.emit()

var camera_fov: float = 80.0:
	set(value):
		var clamped := clampf(value, 65.0, 105.0)
		if is_equal_approx(camera_fov, clamped):
			return
		camera_fov = clamped
		fov_changed.emit(camera_fov)
		settings_changed.emit()


func _ready() -> void:
	load_settings()


func load_settings(path: String = SETTINGS_PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	show_color_tooltip = bool(cfg.get_value(SECTION_GAMEPLAY, "show_color_tooltip", false))
	show_ink_panel = bool(cfg.get_value(SECTION_GAMEPLAY, "show_ink_panel", true))
	mouse_sensitivity_scale = float(cfg.get_value(SECTION_GAMEPLAY, "mouse_sensitivity_scale", 1.0))
	camera_fov = float(cfg.get_value(SECTION_GAMEPLAY, "camera_fov", 80.0))


func save_settings(path: String = SETTINGS_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_GAMEPLAY, "show_color_tooltip", show_color_tooltip)
	cfg.set_value(SECTION_GAMEPLAY, "show_ink_panel", show_ink_panel)
	cfg.set_value(SECTION_GAMEPLAY, "mouse_sensitivity_scale", mouse_sensitivity_scale)
	cfg.set_value(SECTION_GAMEPLAY, "camera_fov", camera_fov)
	return cfg.save(path)


func reset_to_defaults() -> void:
	show_color_tooltip = false
	show_ink_panel = true
	mouse_sensitivity_scale = 1.0
	camera_fov = 80.0
	save_settings()
