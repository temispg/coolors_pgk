class_name GameHUD
extends CanvasLayer
## In-game HUD in the COOLORS "ink on glass" style. Kept deliberately sparse
## while playing: reticle, the local player's Head/Torso/Legs CMY state
## (paper-doll), the optional Flashlight Ink panel (Settings toggle), the
## optional CMY hover tooltip, and status banners. Level / session info and the
## Controls guide live in the Esc pause menu.
## Note: no on-screen colour-reset button; players reset their own colours with
## the "reset_colors" key (Enter), listed in the pause menu's Controls guide.

@onready var reticle: Reticle = $CrosshairContainer/Reticle
@onready var tooltip_panel: PanelContainer = $CrosshairContainer/ColorTooltipPanel
@onready var tooltip_swatch: ColorRect = $CrosshairContainer/ColorTooltipPanel/VBox/HeaderRow/Swatch
@onready var tooltip_title: Label = $CrosshairContainer/ColorTooltipPanel/VBox/HeaderRow/TitleLabel
@onready var tooltip_tuple: Label = $CrosshairContainer/ColorTooltipPanel/VBox/HeaderRow/TupleLabel
@onready var tooltip_components_row: HBoxContainer = $CrosshairContainer/ColorTooltipPanel/VBox/ComponentsRow
@onready var tooltip_c_badge: Label = $CrosshairContainer/ColorTooltipPanel/VBox/ComponentsRow/CyanVal
@onready var tooltip_m_badge: Label = $CrosshairContainer/ColorTooltipPanel/VBox/ComponentsRow/MagentaVal
@onready var tooltip_y_badge: Label = $CrosshairContainer/ColorTooltipPanel/VBox/ComponentsRow/YellowVal
@onready var tooltip_formula_label: Label = $CrosshairContainer/ColorTooltipPanel/VBox/FormulaLabel

@onready var banner_row: HBoxContainer = $BannerRow
@onready var banner_panel: PanelContainer = $BannerRow/BannerPanel
@onready var banner_label: Label = $BannerRow/BannerPanel/BannerLabel
@onready var level_kicker: Label = $PauseOverlay/CenterBox/Panel/VBox/LevelKicker
@onready var level_name_label: Label = $PauseOverlay/CenterBox/Panel/VBox/LevelNameLabel
@onready var session_dot: ColorRect = $PauseOverlay/CenterBox/Panel/VBox/SessionRow/SessionDot
@onready var status_label: Label = $PauseOverlay/CenterBox/Panel/VBox/SessionRow/StatusLabel

@onready var body_figure: BodyFigure = $BodyPanel/HBox/Figure
@onready var head_label: Label = $BodyPanel/HBox/Rows/HeadRow/ValueLabel
@onready var head_tuple: Label = $BodyPanel/HBox/Rows/HeadRow/Tuple
@onready var torso_label: Label = $BodyPanel/HBox/Rows/TorsoRow/ValueLabel
@onready var torso_tuple: Label = $BodyPanel/HBox/Rows/TorsoRow/Tuple
@onready var legs_label: Label = $BodyPanel/HBox/Rows/LegsRow/ValueLabel
@onready var legs_tuple: Label = $BodyPanel/HBox/Rows/LegsRow/Tuple

@onready var flashlight_panel: PanelContainer = $FlashlightPanel
@onready var cyan_btn: PanelContainer = $FlashlightPanel/VBox/ChannelsRow/CyanChip
@onready var magenta_btn: PanelContainer = $FlashlightPanel/VBox/ChannelsRow/MagentaChip
@onready var yellow_btn: PanelContainer = $FlashlightPanel/VBox/ChannelsRow/YellowChip
@onready var tier_1_chip: PanelContainer = $FlashlightPanel/VBox/TiersRow/Tier1Chip
@onready var tier_2_chip: PanelContainer = $FlashlightPanel/VBox/TiersRow/Tier2Chip
@onready var tier_3_chip: PanelContainer = $FlashlightPanel/VBox/TiersRow/Tier3Chip
@onready var preview_label: Label = $FlashlightPanel/VBox/HeaderRow/PreviewLabel

@onready var pause_overlay: ColorRect = $PauseOverlay
@onready var pause_card: PanelContainer = $PauseOverlay/CenterBox/Panel
@onready var resume_button: Button = $PauseOverlay/CenterBox/Panel/VBox/ResumeButton
@onready var controls_button: Button = $PauseOverlay/CenterBox/Panel/VBox/MenuRow/ControlsButton
@onready var settings_button: Button = $PauseOverlay/CenterBox/Panel/VBox/MenuRow/SettingsButton
@onready var menu_button: Button = $PauseOverlay/CenterBox/Panel/VBox/MainMenuButton
@onready var settings_panel: SettingsPanel = $SettingsPanel
@onready var complete_overlay: ColorRect = $CompleteOverlay
@onready var complete_card: PanelContainer = $CompleteOverlay/CenterBox/Card
@onready var complete_level_name: Label = $CompleteOverlay/CenterBox/Card/VBox/LevelName
## ControlsPanel (scripts/ui/ControlsPanel.gd); untyped to avoid a hard class_name dependency.
@onready var controls_panel = $ControlsPanel

const BANNER_TOP := 24.0
## How long "Level Completed" stays before returning to the main menu.
const COMPLETE_HOLD := 1.8

var _local_player: PlayerController = null
var _banner_tween: Tween = null
var _pause_tween: Tween = null
var _paused: bool = false
var _current_hover_info: Dictionary = {}
var _last_channel: int = -1
var _last_intensity: int = -1
var _completing: bool = false
var _level_title: String = ""


func _ready() -> void:
	banner_panel.visible = false
	complete_overlay.visible = false
	pause_overlay.visible = false
	tooltip_panel.visible = false
	settings_panel.visible = false
	controls_panel.visible = false

	resume_button.pressed.connect(_on_resume_pressed)
	controls_button.pressed.connect(_on_controls_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	menu_button.pressed.connect(_on_main_menu_pressed)
	settings_panel.closed.connect(_on_settings_closed)
	controls_panel.closed.connect(_on_controls_closed)

	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.status_banner_requested.connect(show_banner)
		nm.level_completed.connect(show_level_completed)
		nm.player_connected.connect(_on_network_changed)
		nm.player_disconnected.connect(_on_network_changed)

	if has_node("/root/SettingsManager"):
		var sm := get_node("/root/SettingsManager")
		sm.color_tooltip_changed.connect(_on_color_tooltip_setting_changed)
		sm.ink_panel_changed.connect(_on_ink_panel_setting_changed)

	_style_tooltip_swatch()
	_on_ink_panel_setting_changed(_is_ink_panel_enabled())
	_on_flashlight_changed(ColorMath.CHANNEL_CYAN, 3)
	_update_network_status()


## Shown in the pause menu header. Splits titles like
## "COOLORS — Level 01: Chromatic Divide" into kicker "LEVEL 01" + name
## "Chromatic Divide", and "COOLORS — Test Sandbox (Mechanic Showcase & QA Arena)"
## into kicker "MECHANIC SHOWCASE & QA ARENA" + name "Test Sandbox".
func set_level_title(title_text: String) -> void:
	if not is_node_ready():
		return
	_level_title = title_text
	var parsed := LevelCatalog.parse_title(title_text)
	var kicker: String = parsed["kicker"]
	level_kicker.text = "PAUSED  ·  %s" % kicker.to_upper() if kicker != "" else "PAUSED"
	level_name_label.text = parsed["name"]


func bind_local_player(player: PlayerController) -> void:
	_local_player = player
	if not player.zone_colors_changed.is_connected(_on_zone_colors_changed):
		player.zone_colors_changed.connect(_on_zone_colors_changed)
	if not player.flashlight_changed.is_connected(_on_flashlight_changed):
		player.flashlight_changed.connect(_on_flashlight_changed)
	if not player.aim_hover_changed.is_connected(_on_aim_hover_changed):
		player.aim_hover_changed.connect(_on_aim_hover_changed)

	_on_zone_colors_changed(player.head_cmy, player.torso_cmy, player.legs_cmy)
	_on_flashlight_changed(player.selected_channel, player.selected_intensity)
	_update_network_status()


func _unhandled_input(event: InputEvent) -> void:
	if _completing:
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_pause"):
		if settings_panel.visible:
			settings_panel.close_panel()
		elif controls_panel.visible:
			controls_panel.close_panel()
		else:
			set_pause_visible(not _paused)
		get_viewport().set_input_as_handled()


func set_pause_visible(visible_state: bool) -> void:
	_paused = visible_state
	pause_overlay.visible = _paused
	pause_card.visible = _paused
	if not _paused:
		settings_panel.visible = false
		controls_panel.visible = false
	if _local_player != null and is_instance_valid(_local_player):
		_local_player.set_input_paused(_paused)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _paused else Input.MOUSE_MODE_CAPTURED

	if _paused:
		if _pause_tween != null and _pause_tween.is_valid():
			_pause_tween.kill()
		pause_overlay.modulate.a = 0.0
		pause_card.pivot_offset = pause_card.size * 0.5
		pause_card.scale = Vector2(0.96, 0.96)
		_pause_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_pause_tween.tween_property(pause_overlay, "modulate:a", 1.0, 0.14)
		_pause_tween.tween_property(pause_card, "scale", Vector2.ONE, 0.24)
		resume_button.call_deferred("grab_focus")


## Everyone reached the finish: show "Level Completed", then go to the main menu.
func show_level_completed() -> void:
	if _completing or not is_node_ready():
		return
	_completing = true
	set_pause_visible(false)
	settings_panel.visible = false
	controls_panel.visible = false
	if _local_player != null and is_instance_valid(_local_player):
		_local_player.set_input_paused(true)
	var parsed := LevelCatalog.parse_title(_level_title)
	var kicker := str(parsed["kicker"])
	complete_level_name.text = ("%s  ·  %s" % [kicker, parsed["name"]] if kicker != "" else str(parsed["name"])).to_upper()
	complete_overlay.visible = true
	complete_overlay.modulate.a = 0.0
	complete_card.pivot_offset = complete_card.size * 0.5
	complete_card.scale = Vector2(0.9, 0.9)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(complete_overlay, "modulate:a", 1.0, 0.2)
	tw.tween_property(complete_card, "scale", Vector2.ONE, 0.35)
	tw.chain().tween_interval(COMPLETE_HOLD)
	tw.chain().tween_callback(_finish_level)


func _finish_level() -> void:
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.return_to_main_menu()


func show_banner(message: String, accent: Color = Color(0.15, 0.8, 0.95)) -> void:
	if not is_node_ready():
		return
	banner_label.text = message
	banner_label.modulate = Color.WHITE

	var sb := StyleBoxFlat.new()
	sb.bg_color = UiPalette.HUD_BG
	sb.set_corner_radius_all(6)
	sb.border_width_left = 6
	sb.border_color = accent
	sb.content_margin_left = 22.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	banner_panel.add_theme_stylebox_override("panel", sb)

	banner_panel.visible = true
	banner_row.modulate.a = 0.0
	banner_row.position.y = BANNER_TOP - 14.0
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(banner_row, "modulate:a", 1.0, 0.2)
	_banner_tween.tween_property(banner_row, "position:y", BANNER_TOP, 0.28)
	_banner_tween.set_parallel(false)
	_banner_tween.tween_interval(2.6)
	_banner_tween.tween_property(banner_row, "modulate:a", 0.0, 0.5)
	_banner_tween.tween_callback(func() -> void: banner_panel.visible = false)


func _is_tooltip_enabled() -> bool:
	if has_node("/root/SettingsManager"):
		return bool(get_node("/root/SettingsManager").show_color_tooltip)
	return true


func _on_color_tooltip_setting_changed(_enabled: bool) -> void:
	_refresh_hover_tooltip()


func _is_ink_panel_enabled() -> bool:
	if has_node("/root/SettingsManager"):
		return bool(get_node("/root/SettingsManager").show_ink_panel)
	return true


func _on_ink_panel_setting_changed(enabled: bool) -> void:
	if is_node_ready():
		flashlight_panel.visible = enabled


func _on_aim_hover_changed(info: Dictionary) -> void:
	_current_hover_info = info
	_refresh_hover_tooltip()


func _refresh_hover_tooltip() -> void:
	if not is_node_ready():
		return
	if not _is_tooltip_enabled() or _current_hover_info.is_empty():
		tooltip_panel.visible = false
		return

	var title: String = str(_current_hover_info.get("title", ""))
	var cmy: Vector3i = _current_hover_info.get("cmy", ColorMath.WHITE)
	var has_color: bool = bool(_current_hover_info.get("has_color", false))

	tooltip_panel.visible = true
	tooltip_swatch.color = ColorMath.to_rgb(cmy)
	tooltip_title.text = title
	tooltip_tuple.text = ColorMath.short_tuple(cmy)

	var fine_info := bool(_current_hover_info.get("fine", false))
	if fine_info:
		tooltip_swatch.color = ColorMath.to_rgb_fine(cmy)
		tooltip_tuple.text = "(%d,%d,%d)" % [cmy.x, cmy.y, cmy.z]
	if has_color:
		tooltip_components_row.visible = true
		tooltip_formula_label.visible = true
		if fine_info:
			tooltip_c_badge.text = "C: %d" % cmy.x
			tooltip_m_badge.text = "M: %d" % cmy.y
			tooltip_y_badge.text = "Y: %d" % cmy.z
		else:
			tooltip_c_badge.text = "C: %d/3" % cmy.x
			tooltip_m_badge.text = "M: %d/3" % cmy.y
			tooltip_y_badge.text = "Y: %d/3" % cmy.z

		var off := Color(UiPalette.HUD_TEXT, 0.32)
		tooltip_c_badge.modulate = Color(0.35, 0.9, 1.0) if cmy.x > 0 else off
		tooltip_m_badge.modulate = Color(1.0, 0.45, 0.85) if cmy.y > 0 else off
		tooltip_y_badge.modulate = Color(1.0, 0.88, 0.3) if cmy.z > 0 else off
		tooltip_formula_label.text = "values 0–255 · ±10 counts" if fine_info else ColorMath.format_components(cmy)
	else:
		tooltip_components_row.visible = false
		tooltip_formula_label.visible = false

	# Keep tooltip centered horizontally beneath the reticle after text resize.
	tooltip_panel.reset_size()
	tooltip_panel.position = Vector2(-tooltip_panel.size.x * 0.5, 26.0)


func _style_tooltip_swatch() -> void:
	# A thin paper outline keeps white/black swatches readable on the ink panel.
	var parent := tooltip_swatch.get_parent()
	if parent.has_node("SwatchFrame"):
		return
	var frame := Panel.new()
	frame.name = "SwatchFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.set_border_width_all(1)
	sb.border_color = Color(UiPalette.HUD_TEXT, 0.6)
	frame.add_theme_stylebox_override("panel", sb)
	tooltip_swatch.add_child(frame)
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)


# --- Body zones ---------------------------------------------------------------

func _on_zone_colors_changed(head: Vector3i, torso: Vector3i, legs: Vector3i) -> void:
	if not is_node_ready():
		return
	body_figure.head_color = ColorMath.to_rgb(head)
	body_figure.torso_color = ColorMath.to_rgb(torso)
	body_figure.legs_color = ColorMath.to_rgb(legs)
	_set_zone_row(head_label, head_tuple, head)
	_set_zone_row(torso_label, torso_tuple, torso)
	_set_zone_row(legs_label, legs_tuple, legs)


func _set_zone_row(name_label: Label, tuple_label: Label, cmy: Vector3i) -> void:
	name_label.text = _zone_name(cmy)
	tuple_label.text = "%d·%d·%d" % [cmy.x, cmy.y, cmy.z]
	name_label.add_theme_color_override("font_color", UiPalette.RED.lightened(0.25) if ColorMath.is_black(cmy) else UiPalette.HUD_TEXT)


## Short human name for a zone colour: "White", "Cyan 2/3", "Green", "C1 · M2".
static func _zone_name(cmy: Vector3i) -> String:
	var c := ColorMath.clamp_cmy(cmy)
	if c == ColorMath.WHITE:
		return "White"
	if c == ColorMath.BLACK:
		return "BLACK"
	var described := ColorMath.describe(c)
	var short_name := described.substr(ColorMath.short_tuple(c).length() + 1)
	if short_name != "Mix":
		return short_name
	var parts: Array[String] = []
	if c.x > 0:
		parts.append("C%d" % c.x)
	if c.y > 0:
		parts.append("M%d" % c.y)
	if c.z > 0:
		parts.append("Y%d" % c.z)
	return " · ".join(parts)


# --- Flashlight ---------------------------------------------------------------

func _on_flashlight_changed(channel: int, intensity: int) -> void:
	if not is_node_ready():
		return
	var cmy := ColorMath.from_channel(channel, intensity)
	var rgb := ColorMath.to_rgb(cmy)
	var fine := _local_player != null and is_instance_valid(_local_player) and _local_player.fine_mode
	var fine_value: int = _local_player.selected_fine if fine else -1
	if fine:
		rgb = _local_player.get_selected_rgb()
	reticle.color = rgb
	var pulse_key := fine_value if fine else intensity
	if _last_channel != -1 and (channel != _last_channel or pulse_key != _last_intensity):
		reticle.pulse()
	_last_channel = channel
	_last_intensity = pulse_key

	if fine:
		# Hard levels: 0–255 read-out instead of the 1/3 · 2/3 · 3/3 tiers.
		preview_label.text = "%s · %d / 255" % [ColorMath.channel_name(channel), fine_value]
	else:
		preview_label.text = "%s %s · %s" % [
			ColorMath.channel_name(channel),
			ColorMath.intensity_label(intensity),
			ColorMath.short_tuple(cmy)
		]
	tier_1_chip.get_parent().visible = not fine
	# Without the tier row the panel is one row shorter.
	flashlight_panel.offset_top = -84.0 if fine else -118.0

	_style_channel_chip(cyan_btn, channel == ColorMath.CHANNEL_CYAN, ColorMath.to_rgb(ColorMath.CYAN))
	_style_channel_chip(magenta_btn, channel == ColorMath.CHANNEL_MAGENTA, ColorMath.to_rgb(ColorMath.MAGENTA))
	_style_channel_chip(yellow_btn, channel == ColorMath.CHANNEL_YELLOW, ColorMath.to_rgb(ColorMath.YELLOW))

	_style_tier_chip(tier_1_chip, intensity == 1, ColorMath.to_rgb(ColorMath.from_channel(channel, 1)))
	_style_tier_chip(tier_2_chip, intensity == 2, ColorMath.to_rgb(ColorMath.from_channel(channel, 2)))
	_style_tier_chip(tier_3_chip, intensity == 3, ColorMath.to_rgb(ColorMath.from_channel(channel, 3)))


func _chip_box(bg: Color, border: Color, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	return sb


func _style_channel_chip(chip: PanelContainer, active: bool, ink: Color) -> void:
	var label := chip.get_node("Label") as Label
	if active:
		chip.add_theme_stylebox_override("panel", _chip_box(ink, ink, 0))
		label.add_theme_color_override("font_color", UiPalette.INK)
	else:
		chip.add_theme_stylebox_override("panel", _chip_box(Color(ink, 0.08), Color(ink, 0.45), 1))
		label.add_theme_color_override("font_color", Color(ink.lerp(Color.WHITE, 0.35), 0.85))


func _style_tier_chip(chip: PanelContainer, active: bool, tint: Color) -> void:
	var label := chip.get_node("Label") as Label
	if active:
		chip.add_theme_stylebox_override("panel", _chip_box(tint, UiPalette.HUD_TEXT, 2))
		label.add_theme_color_override("font_color", UiPalette.INK)
	else:
		chip.add_theme_stylebox_override("panel", _chip_box(Color(tint, 0.22), Color(0, 0, 0, 0), 0))
		label.add_theme_color_override("font_color", UiPalette.HUD_MUTED)


# --- Network / status -----------------------------------------------------------

func _on_network_changed(_peer_id: int) -> void:
	_update_network_status()


func _update_network_status() -> void:
	if not is_node_ready():
		return
	if not has_node("/root/NetworkManager"):
		status_label.text = "LOCAL SESSION"
		session_dot.color = UiPalette.CYAN
		return
	var nm := get_node("/root/NetworkManager")
	var count: int = maxi(1, nm.connected_peers.size())
	if nm.is_offline_test_mode:
		status_label.text = "SOLO PREVIEW"
		session_dot.color = UiPalette.CYAN
	elif nm.is_host():
		status_label.text = "HOST · %s:%d · %d/2 PLAYERS" % [nm.get_local_lan_ip(), nm.DEFAULT_PORT, count]
		# Yellow while waiting for the partner, green once the room is full.
		session_dot.color = UiPalette.GREEN if count >= 2 else UiPalette.YELLOW
	else:
		status_label.text = "CONNECTED · %d/2 PLAYERS" % count
		session_dot.color = UiPalette.GREEN


# --- Pause menu -----------------------------------------------------------------

func _on_resume_pressed() -> void:
	set_pause_visible(false)


func _on_controls_pressed() -> void:
	pause_card.visible = false
	controls_panel.open_panel()


func _on_controls_closed() -> void:
	if _paused:
		pause_card.visible = true
		controls_button.grab_focus()


func _on_settings_pressed() -> void:
	pause_card.visible = false
	settings_panel.open_panel()


func _on_settings_closed() -> void:
	if _paused:
		pause_card.visible = true
		settings_button.grab_focus()


func _on_main_menu_pressed() -> void:
	if has_node("/root/NetworkManager"):
		get_node("/root/NetworkManager").return_to_main_menu()
