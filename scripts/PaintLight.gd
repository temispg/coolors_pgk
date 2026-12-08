class_name PaintLight
extends Node3D
## Runtime side of the "PaintLight" flashlight model (assets/models/paintlight/
## paintlight.scn, baked by tools/models/build_models.gd). Points along −Z.
##
## The dark-grey body stays as authored. Diegetic read-out: the faceted
## reflector ("Lens") and the nub on top glow in the selected ink, and the three
## LEDs behind the nub show the intensity tier (1/3 · 2/3 · 3/3 lit). The lens
## flares up while painting.

@onready var nozzle: Marker3D = $Nozzle
@onready var _lens: MeshInstance3D = $Body/Lens
## Small glowing nub on top of the grip showing the active ink.
@onready var _nub: MeshInstance3D = get_node_or_null("Body/InkNub") as MeshInstance3D

## Intensity LEDs, tail → front = tier 1, 2, 3.
var _leds: Array[MeshInstance3D] = []
var _led_mats: Array[StandardMaterial3D] = []
var _lens_mat := StandardMaterial3D.new()
var _nub_mat := StandardMaterial3D.new()
var _rgb: Color = Color(0, 1, 1)
var _tier: int = 3
var _glow: float = 1.0
var _glow_target: float = 1.0
## Fine (0–255) read-out screen that replaces the LEDs on hard levels.
var _screen: Node3D = null
var _screen_label: Label3D = null


func _ready() -> void:
	_lens_mat.emission_enabled = true
	_lens_mat.roughness = 0.1
	_lens_mat.metallic_specular = 0.9
	_lens.material_override = _lens_mat
	_nub_mat.emission_enabled = true
	_nub_mat.roughness = 0.15
	if _nub != null:
		_nub.material_override = _nub_mat
	for i in 3:
		var led := get_node_or_null("Body/Led%d" % (i + 1)) as MeshInstance3D
		if led == null:
			continue
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		m.roughness = 0.2
		led.material_override = m
		_leds.append(led)
		_led_mats.append(m)
	_apply()


func _process(delta: float) -> void:
	if not is_equal_approx(_glow, _glow_target):
		_glow = move_toward(_glow, _glow_target, delta * 8.0)
		_apply()


func set_ink(rgb: Color, tier: int) -> void:
	_rgb = rgb
	_tier = clampi(tier, 1, 3)
	if is_node_ready():
		_apply()


## Fine mode: show the 0–255 value (e.g. "C 137") on a small screen instead of
## the tier LEDs. Pass value < 0 to go back to the LEDs.
func set_fine_value(value: int, channel: int) -> void:
	if not is_node_ready():
		return
	var on := value >= 0
	for led in _leds:
		led.visible = not on
	if not on:
		if _screen != null:
			_screen.visible = false
		return
	if _screen == null:
		_build_screen()
	_screen.visible = true
	_screen_label.text = "%s %d" % ["CMY"[clampi(channel, 0, 2)], value]
	_screen_label.modulate = _rgb.lerp(Color.WHITE, 0.15)


func _build_screen() -> void:
	# A small display on a stub near the tail, tilted back towards whoever holds
	# the light (+Y is the light's top, −Z its front, so the holder is at +Z).
	_screen = Node3D.new()
	_screen.name = "FineScreen"
	_screen.position = Vector3(0.0, 0.042, 0.035)
	_screen.rotation = Vector3(deg_to_rad(-40.0), 0.0, 0.0)
	add_child(_screen)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.03, 0.035)
	dark.roughness = 0.2
	var stub := MeshInstance3D.new()
	var stub_box := BoxMesh.new()
	stub_box.size = Vector3(0.012, 0.02, 0.008)
	stub.mesh = stub_box
	stub.material_override = dark
	stub.position = Vector3(0.0, -0.012, -0.004)
	_screen.add_child(stub)
	var plate := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.046, 0.024, 0.004)
	plate.mesh = box
	plate.material_override = dark
	_screen.add_child(plate)
	_screen_label = Label3D.new()
	_screen_label.font = UiPalette.FONT_MONO_CAPS
	_screen_label.font_size = 40
	_screen_label.pixel_size = 0.00033
	_screen_label.outline_size = 0
	_screen_label.shaded = false
	_screen_label.double_sided = false
	_screen_label.position = Vector3(0.0, 0.0, 0.0025)
	_screen.add_child(_screen_label)


func set_firing(on: bool) -> void:
	_glow_target = 2.4 if on else 1.0


func _apply() -> void:
	_lens_mat.albedo_color = _rgb
	_lens_mat.emission = _rgb
	_lens_mat.emission_energy_multiplier = _glow * (0.55 + 0.25 * float(_tier))
	_nub_mat.albedo_color = _rgb
	_nub_mat.emission = _rgb
	_nub_mat.emission_energy_multiplier = 1.3 + 0.4 * (_glow - 1.0)
	for i in _led_mats.size():
		var lit := i < _tier
		_led_mats[i].albedo_color = _rgb if lit else Color(0.08, 0.08, 0.09)
		_led_mats[i].emission = _rgb if lit else Color.BLACK
		_led_mats[i].emission_energy_multiplier = 2.0 if lit else 0.0
