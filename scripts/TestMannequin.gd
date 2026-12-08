class_name TestMannequin
extends Node3D
## Stationary minimalist mannequin for Station B in Test_Sandbox.
## Exposes independent Head, Torso, and Legs BodyZoneAreas and live Vector3i CMY readout.

## Same "Inkling" model as the players, idling without a PaintLight.
@onready var visuals: CharacterModel = $Visuals

@onready var head_zone: BodyZoneArea = $BodyZones/HeadZone
@onready var torso_zone: BodyZoneArea = $BodyZones/TorsoZone
@onready var legs_zone: BodyZoneArea = $BodyZones/LegsZone
@onready var readout_label: Label3D = $ReadoutLabel

var head_cmy: Vector3i = ColorMath.WHITE
var torso_cmy: Vector3i = ColorMath.WHITE
var legs_cmy: Vector3i = ColorMath.WHITE

var _head_mat: StandardMaterial3D
var _torso_mat: StandardMaterial3D
var _legs_mat: StandardMaterial3D


func _ready() -> void:
	add_to_group("test_mannequins")
	_head_mat = ColorMath.create_cmy_material(head_cmy, false)
	_torso_mat = ColorMath.create_cmy_material(torso_cmy, false)
	_legs_mat = ColorMath.create_cmy_material(legs_cmy, false)

	head_zone.owner_actor = self
	torso_zone.owner_actor = self
	legs_zone.owner_actor = self

	_apply_visuals()

	if has_node("/root/NetworkManager"):
		get_node("/root/NetworkManager").full_level_reset_requested.connect(_on_full_level_reset)


func get_zone_cmy(zone_name: String) -> Vector3i:
	match zone_name:
		"Head":
			return head_cmy
		"Torso":
			return torso_cmy
		"Legs":
			return legs_cmy
		_:
			return ColorMath.WHITE


func set_zone_cmy(zone_name: String, new_cmy: Vector3i) -> void:
	var c := ColorMath.clamp_cmy(new_cmy)
	match zone_name:
		"Head":
			head_cmy = c
		"Torso":
			torso_cmy = c
		"Legs":
			legs_cmy = c
	_apply_visuals()


func reset_to_white() -> void:
	head_cmy = ColorMath.WHITE
	torso_cmy = ColorMath.WHITE
	legs_cmy = ColorMath.WHITE
	_apply_visuals()


func _apply_visuals() -> void:
	if not is_node_ready():
		return
	ColorMath.apply_to_material(_head_mat, head_cmy, false)
	ColorMath.apply_to_material(_torso_mat, torso_cmy, false)
	ColorMath.apply_to_material(_legs_mat, legs_cmy, false)

	visuals.set_zone_materials(_head_mat, _torso_mat, _legs_mat)

	readout_label.text = "TEST MANNEQUIN (Paint Head / Torso / Legs)\nHead:  %s\nTorso: %s\nLegs:  %s" % [
		ColorMath.describe(head_cmy),
		ColorMath.describe(torso_cmy),
		ColorMath.describe(legs_cmy)
	]


func _process(delta: float) -> void:
	# Idle: breathing + blinking, standing still.
	visuals.animate(delta, Vector3.ZERO, true, 0.0, false)


func _on_full_level_reset(_reason: String) -> void:
	reset_to_white()
