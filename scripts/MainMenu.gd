extends Control
## COOLORS main menu — "press sheet" design.
## A typographic menu on the left; picking Solo / Host / Join opens a setup card
## on the right (level choice, address, port). The background prints three
## halftone CMY discs that react to the hovered entry and the mouse.

const MODE_SOLO := &"solo"
const MODE_HOST := &"host"
const MODE_JOIN := &"join"

@onready var background: ColorRect = %Background
@onready var left_column: VBoxContainer = %Left
@onready var menu_list: VBoxContainer = %Menu
@onready var solo_button: InkMenuItem = %SoloButton
@onready var host_button: InkMenuItem = %HostButton
@onready var join_button: InkMenuItem = %JoinButton
@onready var settings_button: InkMenuItem = %SettingsButton
@onready var quit_button: InkMenuItem = %QuitButton
@onready var lan_ip_label: Label = %LanIpLabel

@onready var setup_card: PanelContainer = %SetupCard
@onready var accent_bar: ColorRect = %AccentBar
@onready var mode_eyebrow: Label = %ModeEyebrow
@onready var back_button: Button = %BackButton
@onready var card_title: Label = %CardTitle
@onready var level_section: VBoxContainer = %LevelSection
@onready var level_eyebrow: Label = %LevelEyebrow
@onready var level_dropdown: OptionButton = %LevelDropdown
@onready var level_caption: Label = %LevelCaption
@onready var host_section: VBoxContainer = %HostSection
@onready var address_label: Label = %AddressLabel
@onready var host_port_input: LineEdit = %HostPortInput
@onready var copy_button: Button = %CopyButton
@onready var net_section: HBoxContainer = %NetSection
@onready var ip_input: LineEdit = %IpInput
@onready var port_input: LineEdit = %PortInput
@onready var status_label: Label = %StatusLabel
@onready var start_button: Button = %StartButton
@onready var settings_panel: SettingsPanel = %SettingsPanel

var _mode: StringName = &""
var _pointer: Vector2 = Vector2.ZERO
var _emphasis: Vector3 = Vector3.ZERO
var _emphasis_target: Vector3 = Vector3.ZERO
var _card_tween: Tween
## Levels found in res://scenes/levels/ (see LevelCatalog), in drop-down order.
var _levels: Array[Dictionary] = []


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_populate_levels()
	ip_input.text = "127.0.0.1"
	port_input.text = str(NetworkManager.DEFAULT_PORT)
	host_port_input.text = port_input.text
	_refresh_addresses()

	solo_button.pressed.connect(open_setup.bind(MODE_SOLO))
	host_button.pressed.connect(open_setup.bind(MODE_HOST))
	join_button.pressed.connect(open_setup.bind(MODE_JOIN))
	settings_button.pressed.connect(_on_settings_pressed)
	quit_button.pressed.connect(_on_quit_pressed)
	for item in [solo_button, host_button, join_button, settings_button, quit_button]:
		(item as InkMenuItem).highlight_changed.connect(_on_item_highlight)

	back_button.pressed.connect(close_setup)
	copy_button.pressed.connect(_on_copy_pressed)
	start_button.pressed.connect(_on_start_pressed)
	# The port lives in two fields (inline in the host address, beside the IP when
	# joining); keep them in step.
	port_input.text_changed.connect(_on_port_edited.bind(port_input))
	host_port_input.text_changed.connect(_on_port_edited.bind(host_port_input))
	ip_input.text_submitted.connect(func(_t: String) -> void: _on_start_pressed())
	port_input.text_submitted.connect(func(_t: String) -> void: _on_start_pressed())
	host_port_input.text_submitted.connect(func(_t: String) -> void: _on_start_pressed())
	settings_panel.closed.connect(func() -> void: settings_button.grab_focus())

	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.connection_failed.connect(_on_connection_failed)

	setup_card.visible = false
	resized.connect(_sync_shader_size)
	_sync_shader_size()
	_play_intro()


func _process(delta: float) -> void:
	var vp := get_viewport_rect().size
	if vp.x > 0.0 and vp.y > 0.0:
		var target := (get_viewport().get_mouse_position() / vp - Vector2(0.5, 0.5)) * 2.0
		_pointer = _pointer.lerp(target.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0)), clampf(delta * 2.5, 0.0, 1.0))
	_emphasis = _emphasis.lerp(_emphasis_target, clampf(delta * 6.0, 0.0, 1.0))
	var mat := background.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("pointer", _pointer)
		mat.set_shader_parameter("emphasis", _emphasis)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if settings_panel.visible:
			settings_panel.close_panel()
		elif setup_card.visible:
			close_setup()
		else:
			return
		get_viewport().set_input_as_handled()


# --- Intro & ambience ---------------------------------------------------------

func _sync_shader_size() -> void:
	var mat := background.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("resolution", background.size if background.size.x > 0.0 else size)


func _play_intro() -> void:
	_set_background_intro(0.0)
	var bg_tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	bg_tw.tween_method(_set_background_intro, 0.0, 1.0, 1.6)

	var items: Array[Node] = [left_column.get_child(0), %Logo, left_column.get_child(2)]
	items.append_array(menu_list.get_children())
	var delay := 0.08
	for node in items:
		var c := node as CanvasItem
		if c == null:
			continue
		c.modulate.a = 0.0
		var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_interval(delay)
		tw.tween_property(c, "modulate:a", 1.0, 0.45)
		delay += 0.06
	solo_button.call_deferred("grab_focus")


func _set_background_intro(v: float) -> void:
	var mat := background.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("intro", v)


func _on_item_highlight(item: InkMenuItem, highlighted: bool) -> void:
	if not highlighted:
		if not (solo_button.is_highlighted() or host_button.is_highlighted() or join_button.is_highlighted()):
			_emphasis_target = Vector3.ZERO
		return
	if item == solo_button:
		_emphasis_target = Vector3(1.0, 0.0, 0.0)
	elif item == host_button:
		_emphasis_target = Vector3(0.0, 1.0, 0.0)
	elif item == join_button:
		_emphasis_target = Vector3(0.0, 0.0, 1.0)
	else:
		_emphasis_target = Vector3.ZERO


# --- Setup card -----------------------------------------------------------------

func open_setup(mode: StringName) -> void:
	_mode = mode
	var accent := UiPalette.CYAN
	match mode:
		MODE_SOLO:
			accent = UiPalette.CYAN
			mode_eyebrow.text = "01 — SOLO PREVIEW"
			card_title.text = "Play solo"
			start_button.text = "START PREVIEW"
			_set_status("Try any level on your own — no partner needed.", &"info")
		MODE_HOST:
			accent = UiPalette.MAGENTA
			mode_eyebrow.text = "02 — HOST CO-OP"
			card_title.text = "Host a room"
			start_button.text = "OPEN ROOM"
			_set_status("Open the room, then send your partner the address.", &"info")
		MODE_JOIN:
			accent = UiPalette.YELLOW
			mode_eyebrow.text = "03 — JOIN CO-OP"
			card_title.text = "Join a room"
			start_button.text = "CONNECT"
			_set_status("Enter the address shown on the host's screen.", &"info")

	accent_bar.color = accent
	level_section.visible = mode != MODE_JOIN
	host_section.visible = mode == MODE_HOST
	net_section.visible = mode == MODE_JOIN
	_refresh_addresses()

	for item in [solo_button, host_button, join_button, settings_button, quit_button]:
		(item as InkMenuItem).show_caption = false
	solo_button.active = mode == MODE_SOLO
	host_button.active = mode == MODE_HOST
	join_button.active = mode == MODE_JOIN

	var was_visible := setup_card.visible
	setup_card.visible = true
	if not was_visible:
		_animate_card_in()

	if mode == MODE_JOIN:
		ip_input.call_deferred("grab_focus")
		ip_input.call_deferred("select_all")
	else:
		level_dropdown.call_deferred("grab_focus")


func close_setup() -> void:
	if not setup_card.visible:
		return
	for item in [solo_button, host_button, join_button, settings_button, quit_button]:
		(item as InkMenuItem).show_caption = true
		(item as InkMenuItem).active = false
	var focus_target: Control = solo_button
	match _mode:
		MODE_HOST:
			focus_target = host_button
		MODE_JOIN:
			focus_target = join_button
	_mode = &""
	if _card_tween != null and _card_tween.is_valid():
		_card_tween.kill()
	_card_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_card_tween.tween_property(setup_card, "modulate:a", 0.0, 0.12)
	_card_tween.tween_callback(func() -> void: setup_card.visible = false)
	focus_target.grab_focus()


func _animate_card_in() -> void:
	if _card_tween != null and _card_tween.is_valid():
		_card_tween.kill()
	setup_card.modulate.a = 0.0
	setup_card.pivot_offset = setup_card.size * 0.5
	setup_card.scale = Vector2(0.96, 0.96)
	_card_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_card_tween.tween_property(setup_card, "modulate:a", 1.0, 0.18)
	_card_tween.tween_property(setup_card, "scale", Vector2.ONE, 0.28)


func _refresh_addresses() -> void:
	var ip := NetworkManager.get_local_lan_ip()
	var port := _get_port()
	lan_ip_label.text = "LAN  %s  ·  PORT %d" % [ip, port]
	address_label.text = ip


func _on_port_edited(new_text: String, source: LineEdit) -> void:
	var other := host_port_input if source == port_input else port_input
	if other.text != new_text:
		other.text = new_text
	_refresh_addresses()


func _set_status(message: String, kind: StringName = &"info") -> void:
	status_label.text = message
	var col := UiPalette.INK_SOFT
	match kind:
		&"ok":
			col = UiPalette.GREEN
		&"error":
			col = UiPalette.RED
		&"busy":
			col = UiPalette.BLUE
	status_label.add_theme_color_override("font_color", col)


# --- Actions --------------------------------------------------------------------

func _populate_levels() -> void:
	_levels = LevelCatalog.list_levels()
	level_dropdown.clear()
	for i in _levels.size():
		level_dropdown.add_item(str(_levels[i]["display"]), i)
	var count := _levels.size()
	level_eyebrow.text = "CHOOSE A LEVEL  ·  %d AVAILABLE" % count if count != 1 else "CHOOSE A LEVEL"
	if not level_dropdown.item_selected.is_connected(_on_level_selected):
		level_dropdown.item_selected.connect(_on_level_selected)
	if count > 0:
		level_dropdown.select(0)
		_on_level_selected(0)


func _on_level_selected(index: int) -> void:
	var subtitle := str(_levels[index].get("subtitle", "")) if index >= 0 and index < _levels.size() else ""
	level_caption.text = subtitle
	level_caption.visible = subtitle != ""


func _get_selected_level_path() -> String:
	var i := level_dropdown.selected
	if i >= 0 and i < _levels.size():
		return str(_levels[i]["path"])
	return NetworkManager.LEVEL_01_PATH


func _get_port() -> int:
	var p := port_input.text.strip_edges().to_int()
	return p if p > 0 and p <= 65535 else NetworkManager.DEFAULT_PORT


func _on_start_pressed() -> void:
	match _mode:
		MODE_SOLO:
			NetworkManager.start_local_solo(_get_selected_level_path())
		MODE_HOST:
			var port := _get_port()
			_set_status("Opening room on port %d…" % port, &"busy")
			var err := NetworkManager.host_game(port, _get_selected_level_path())
			if err != OK:
				_set_status("Couldn't open port %d — is another game already using it?" % port, &"error")
		MODE_JOIN:
			var ip := ip_input.text.strip_edges()
			if ip.is_empty():
				ip = "127.0.0.1"
			var port := _get_port()
			_set_status("Connecting to %s:%d…" % [ip, port], &"busy")
			start_button.disabled = true
			var err := NetworkManager.join_game(ip, port)
			if err != OK:
				start_button.disabled = false
				_set_status("Couldn't start a connection to %s:%d." % [ip, port], &"error")


func _on_copy_pressed() -> void:
	DisplayServer.clipboard_set("%s:%d" % [NetworkManager.get_local_lan_ip(), _get_port()])
	_set_status("Address copied — send it to your partner.", &"ok")


func _on_settings_pressed() -> void:
	settings_panel.open_panel()


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_connection_succeeded() -> void:
	_set_status("Connected! Syncing the level from the host…", &"ok")


func _on_connection_failed() -> void:
	start_button.disabled = false
	_set_status("Connection failed. Check the host's IP and port, and that you're on the same network.", &"error")
