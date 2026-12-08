class_name CharacterModel
extends Node3D
## Runtime side of the player figure (assets/models/figure/figure.scn, baked by
## tools/models/build_models.gd from the team's sketch): a round head with two
## black eyes, a big rounded torso, slab arms and two short legs — all plain
## shapes that take the CMY zone colours (head / torso + arms / legs).
##
## Motion is procedural: leg + arm swing while walking, body bob and lean, a
## jump pose, idle breathing, blinking, the head following the camera pitch and
## the right arm aiming the PaintLight.
##
## Public API (used by PlayerController and TestMannequin):
##   set_zone_materials(), set_first_person(), set_ink(), get_hand_light(), animate()

const PAINT_LIGHT_SCENE := preload("res://assets/models/paintlight/paintlight.scn")
const WALK_SPEED_REF := 6.2

## Hold the PaintLight at the end of the right arm and aim it with the camera.
@export var hold_light: bool = true:
	set(value):
		hold_light = value
		_refresh_light_visibility()

@onready var hips: Node3D = $Hips
@onready var spine: Node3D = $Hips/Spine
@onready var neck_tip: Marker3D = $Hips/Spine/NeckTip
@onready var head: Node3D = $HeadVisual
@onready var shoulder_l: Node3D = $Hips/Spine/ShoulderL
@onready var shoulder_r: Node3D = $Hips/Spine/ShoulderR
@onready var hip_l: Node3D = $Hips/HipL
@onready var hip_r: Node3D = $Hips/HipR
@onready var light_mount: Node3D = $Hips/Spine/ShoulderR/LightMount

var _zone_meshes: Dictionary = {"head": [], "torso": [], "legs": []}
var _eyes: Array[MeshInstance3D] = []
var _hand_light: PaintLight = null
var _first_person: bool = false

var _hips_rest_y: float = 0.0
var _phase: float = 0.0
var _move_t: float = 0.0
var _air_t: float = 0.0
var _time: float = 0.0
var _aim_pitch: float = 0.0
var _aim_t: float = 1.0
var _firing_t: float = 0.0
var _blink_timer: float = 3.0
var _blink_t: float = 0.0


func _ready() -> void:
	_collect(self)
	_hips_rest_y = hips.position.y
	_hand_light = PAINT_LIGHT_SCENE.instantiate() as PaintLight
	# Slightly oversized so partners can read the light (and its ink) at a distance.
	_hand_light.scale = Vector3.ONE * 1.25
	light_mount.add_child(_hand_light)
	_refresh_light_visibility()
	_aim_t = 1.0 if hold_light else 0.0
	_blink_timer = randf_range(1.5, 4.0)


func _collect(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var zone := str(child.get_meta("zone", ""))
			if _zone_meshes.has(zone):
				(_zone_meshes[zone] as Array).append(child)
			elif zone == "eye":
				_eyes.append(child)
		_collect(child)


# --- Public API ------------------------------------------------------------------

## Assigns the live CMY zone materials (shared with the gameplay code).
func set_zone_materials(head_mat: Material, torso_mat: Material, legs_mat: Material) -> void:
	for m in _zone_meshes["head"]:
		(m as MeshInstance3D).material_override = head_mat
	for m in _zone_meshes["torso"]:
		(m as MeshInstance3D).material_override = torso_mat
	for m in _zone_meshes["legs"]:
		(m as MeshInstance3D).material_override = legs_mat


## First person: the owner never sees their own body (the camera sits inside
## the head); the camera view-model shows the light, the HUD shows zone colours.
func set_first_person(on: bool) -> void:
	_first_person = on
	head.visible = not on
	hips.visible = not on
	_refresh_light_visibility()


func get_hand_light() -> PaintLight:
	return _hand_light


func set_ink(rgb: Color, tier: int, _channel: int) -> void:
	if _hand_light != null:
		_hand_light.set_ink(rgb, tier)


## Drives the procedural animation. `local_velocity` is in the character's own
## space (−Z = forward). `aim_pitch` is the camera pitch in radians (+ = up).
func animate(delta: float, local_velocity: Vector3, on_floor: bool, aim_pitch: float, firing: bool) -> void:
	_time += delta
	var speed := Vector2(local_velocity.x, local_velocity.z).length()
	_move_t = lerpf(_move_t, clampf(speed / WALK_SPEED_REF, 0.0, 1.0), clampf(delta * 8.0, 0.0, 1.0))
	_air_t = lerpf(_air_t, 0.0 if on_floor else 1.0, clampf(delta * 10.0, 0.0, 1.0))
	_aim_pitch = lerp_angle(_aim_pitch, aim_pitch, clampf(delta * 14.0, 0.0, 1.0))
	_aim_t = move_toward(_aim_t, 1.0 if hold_light else 0.0, delta * 4.0)
	_firing_t = lerpf(_firing_t, 1.0 if firing else 0.0, clampf(delta * 12.0, 0.0, 1.0))

	# Walking backwards plays the cycle in reverse.
	var dir_sign := -1.0 if local_velocity.z > 0.3 and absf(local_velocity.z) > absf(local_velocity.x) else 1.0
	if on_floor:
		_phase = fposmod(_phase + delta * (3.2 + speed * 1.5) * dir_sign, TAU)

	var walk := _move_t * (1.0 - _air_t)
	var swing := sin(_phase) * 0.55 * walk
	var breathe := sin(_time * 1.9)

	# Legs swing from the hips; in the air one tucks forward, the other trails.
	hip_l.rotation.x = swing + 0.45 * _air_t
	hip_r.rotation.x = -swing - 0.2 * _air_t

	# Body: bounce twice per stride, lean into the run, counter-twist.
	hips.position.y = _hips_rest_y + absf(cos(_phase)) * 0.035 * walk + breathe * 0.004
	spine.rotation.x = -0.07 * walk - 0.04 * _air_t + breathe * 0.01
	spine.rotation.y = sin(_phase) * 0.08 * walk

	# Left arm swings opposite to the left leg and lifts a little in the air.
	shoulder_l.rotation.x = -swing * 0.9 + 0.15 * _air_t
	shoulder_l.rotation.z = -0.3 * _air_t

	# Right arm: aims the light along the camera pitch (blends to a swing when
	# the figure isn't holding the light).
	var aim_rot := clampf(PI * 0.5 + _aim_pitch, 0.35, PI * 0.95) + 0.05 * _firing_t
	var swing_rot := swing * 0.9 + 0.15 * _air_t
	shoulder_r.rotation.x = lerpf(swing_rot, aim_rot, _aim_t)
	shoulder_r.rotation.z = lerpf(0.3 * _air_t, -0.04, _aim_t)

	# Head rests on the torso and looks where the camera looks.
	var rel := global_transform.affine_inverse() * neck_tip.global_transform
	var look := Basis(Vector3.RIGHT, _aim_pitch * 0.6 - spine.rotation.x)
	head.transform = Transform3D(rel.basis * look, rel.origin)

	_update_blink(delta)
	if _hand_light != null:
		_hand_light.set_firing(firing)


func _update_blink(delta: float) -> void:
	if _eyes.is_empty():
		return
	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_t = 0.14
		_blink_timer = randf_range(2.2, 5.5)
	var open := 1.0
	if _blink_t > 0.0:
		_blink_t -= delta
		open = clampf(absf(_blink_t - 0.07) / 0.07, 0.1, 1.0)
	for e in _eyes:
		e.scale.y = open


func _refresh_light_visibility() -> void:
	if _hand_light != null:
		_hand_light.visible = hold_light and not _first_person
