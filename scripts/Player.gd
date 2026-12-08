class_name PlayerController
extends CharacterBody3D
## 2-player co-op CMY flashlight puzzle first-person character controller.
## Features 3 independent body zones (Head, Torso, Legs) with Vector3i CMY state,
## a broad spotlight flashlight that casts a live circular spot matching its paint footprint,
## and smooth continuous freeform painting/hole-carving on PaintableSurfaces.

const BEAM_SHADER := preload("res://shaders/spotlight_beam.gdshader")
const SPOT_DISC_SHADER := preload("res://shaders/surface_spot_disc.gdshader")

const MOVE_SPEED: float = 6.2
const JUMP_VELOCITY: float = 6.4
const GRAVITY: float = 18.0
const MOUSE_SENSITIVITY: float = 0.0024
const FLASHLIGHT_RANGE: float = 35.0
const RESPAWN_INVULN_SEC: float = 0.28

## Broad spotlight cone parameters: spot radius on surfaces matches exact paint brush radius.
const SPOT_HALF_ANGLE_DEG: float = 13.0
const MIN_BRUSH_RADIUS: float = 0.45
const MAX_BRUSH_RADIUS: float = 1.25
const STROKE_STEP_DIST: float = 0.20

## Physics raycast mask: WorldSolid (1) | PaintableArea (4) | PlayerZone (8) | BlackKillZone (16) | ColoredObstacle (32)
const FLASHLIGHT_RAY_MASK: int = 1 | 4 | 8 | 16 | 32

signal zone_colors_changed(head: Vector3i, torso: Vector3i, legs: Vector3i)
signal flashlight_changed(channel: int, intensity: int)
signal aim_target_changed(label_text: String)
signal aim_hover_changed(info: Dictionary)

var peer_id: int = 1
var spawn_position: Vector3 = Vector3(0.0, 0.2, 0.0)
var spawn_yaw: float = 0.0
var input_paused: bool = false

## Synced via MultiplayerSynchronizer & reliable RPCs.
var camera_pitch: float = 0.0:
	set(value):
		camera_pitch = clampf(value, deg_to_rad(-80.0), deg_to_rad(80.0))
		if is_node_ready() and camera_pivot != null:
			camera_pivot.rotation.x = camera_pitch

var selected_channel: int = ColorMath.CHANNEL_CYAN:
	set(value):
		selected_channel = posmod(value, 3)
		_update_flashlight_lens()
		flashlight_changed.emit(selected_channel, selected_intensity)

var selected_intensity: int = 3:
	set(value):
		selected_intensity = clampi(value, ColorMath.MIN_INTENSITY, ColorMath.MAX_INTENSITY)
		_update_flashlight_lens()
		flashlight_changed.emit(selected_channel, selected_intensity)

## Fine colour mode (hard levels): the flashlight carries a 0–255 value instead
## of 1/3 · 2/3 · 3/3. Wheel ±5 (Shift ±1), R / RMB +1 wrapping 255 → 0.
var fine_mode: bool = false:
	set(value):
		fine_mode = value
		_update_flashlight_lens()
		flashlight_changed.emit(selected_channel, selected_intensity)

## Synced via MultiplayerSynchronizer.
var selected_fine: int = 255:
	set(value):
		selected_fine = clampi(value, 0, ColorMath.FINE_MAX)
		_update_flashlight_lens()
		flashlight_changed.emit(selected_channel, selected_intensity)

var head_cmy: Vector3i = ColorMath.WHITE:
	set(value):
		var c := ColorMath.clamp_cmy(value)
		if c == head_cmy and _head_mat != null:
			return
		head_cmy = c
		_apply_zone_materials()
		zone_colors_changed.emit(head_cmy, torso_cmy, legs_cmy)

var torso_cmy: Vector3i = ColorMath.WHITE:
	set(value):
		var c := ColorMath.clamp_cmy(value)
		if c == torso_cmy and _torso_mat != null:
			return
		torso_cmy = c
		_apply_zone_materials()
		zone_colors_changed.emit(head_cmy, torso_cmy, legs_cmy)

var legs_cmy: Vector3i = ColorMath.WHITE:
	set(value):
		var c := ColorMath.clamp_cmy(value)
		if c == legs_cmy and _legs_mat != null:
			return
		legs_cmy = c
		_apply_zone_materials()
		zone_colors_changed.emit(head_cmy, torso_cmy, legs_cmy)
		# Colour platforms are solid only for matching legs.
		if is_inside_tree():
			ColorPlatform.refresh_player(self)

var is_firing_flashlight: bool = false
var beam_has_hit: bool = false
var beam_hit_point: Vector3 = Vector3.ZERO
var beam_hit_normal: Vector3 = Vector3.UP
var beam_spot_radius: float = 0.9

## Player figure (assets/models/figure/figure.scn) — CMY zones, procedural animation, held PaintLight.
@onready var visuals: CharacterModel = $Visuals

@onready var head_zone: BodyZoneArea = $BodyZones/HeadZone
@onready var torso_zone: BodyZoneArea = $BodyZones/TorsoZone
@onready var legs_zone: BodyZoneArea = $BodyZones/LegsZone

@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera: Camera3D = $CameraPivot/Camera3D
@onready var flashlight_pivot: Node3D = $CameraPivot/FlashlightPivot
@onready var flashlight_nozzle: Marker3D = $CameraPivot/FlashlightPivot/Nozzle
## First-person view-model of the PaintLight (local player only).
@onready var view_light: PaintLight = $CameraPivot/FlashlightPivot/PaintLight
@onready var overhead_label: Label3D = $OverheadLabel

var _head_mat: StandardMaterial3D
var _torso_mat: StandardMaterial3D
var _legs_mat: StandardMaterial3D

## Model animation state (remote velocity is derived from synced positions).
var _anim_last_pos: Vector3 = Vector3.ZERO
var _anim_velocity: Vector3 = Vector3.ZERO
var _view_rest: Transform3D = Transform3D.IDENTITY
var _view_bob_phase: float = 0.0
var _view_kick: float = 0.0

## Continuous broad spotlight cone & non-paintable surface light disc visuals
var _beam_cone: MeshInstance3D
var _beam_cone_mesh: CylinderMesh
var _beam_cone_mat: ShaderMaterial
var _surface_spot_disc: MeshInstance3D
var _surface_spot_mat: ShaderMaterial
var _hovered_paintable: PaintableSurface = null

## Active freeform stroke tracking while holding Left-Click
var _active_surface: PaintableSurface = null
var _active_stroke_id: int = -1
var _active_stroke_cmy: Vector3i = ColorMath.WHITE
var _last_stroke_pt_2d: Vector2 = Vector2.ZERO
var _last_stroke_radius: float = 0.0
var _local_offline_stroke_seq: int = 1
var _painted_zones_this_press: Dictionary = {}

var _alive: bool = true
var _respawn_invuln_timer: float = 0.0
var _last_aim_text: String = ""
var _last_hover_key: String = ""
var _mouse_sens_scale: float = 1.0


func _enter_tree() -> void:
	if name.is_valid_int():
		peer_id = name.to_int()
	set_multiplayer_authority(peer_id)


func _ready() -> void:
	add_to_group("players")
	# Colour platforms that already exist need to know about this player's legs.
	ColorPlatform.refresh_player.call_deferred(self)

	_head_mat = ColorMath.create_cmy_material(head_cmy, false)
	_torso_mat = ColorMath.create_cmy_material(torso_cmy, false)
	_legs_mat = ColorMath.create_cmy_material(legs_cmy, false)
	head_zone.owner_actor = self
	torso_zone.owner_actor = self
	legs_zone.owner_actor = self

	_create_spotlight_visuals()
	_apply_zone_materials()
	_update_flashlight_lens()

	_view_rest = flashlight_pivot.transform
	_anim_last_pos = global_position

	var is_local := is_multiplayer_authority()
	if is_local:
		camera.current = true
		# First person: own head + arms hidden, the camera view-model holds the light.
		visuals.set_first_person(true)
		flashlight_pivot.visible = true
		overhead_label.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_bind_settings()
	else:
		camera.current = false
		# Remote: full body; the light is held in the model's right hand.
		visuals.set_first_person(false)
		flashlight_pivot.visible = false
		overhead_label.visible = true

	_update_overhead_label()
	zone_colors_changed.emit(head_cmy, torso_cmy, legs_cmy)
	flashlight_changed.emit(selected_channel, selected_intensity)


func _exit_tree() -> void:
	_clear_hovered_paintable_spot()
	if is_instance_valid(_beam_cone):
		_beam_cone.queue_free()
	if is_instance_valid(_surface_spot_disc):
		_surface_spot_disc.queue_free()


func _create_spotlight_visuals() -> void:
	# Broad translucent spotlight cone (top_level so it connects exact nozzle -> hit point cleanly)
	_beam_cone = MeshInstance3D.new()
	_beam_cone.name = "SpotlightBeamCone"
	_beam_cone.top_level = true
	_beam_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_beam_cone_mesh = CylinderMesh.new()
	_beam_cone_mesh.top_radius = 0.055
	_beam_cone_mesh.bottom_radius = 0.9
	_beam_cone_mesh.height = 4.0
	_beam_cone_mesh.radial_segments = 28
	_beam_cone_mesh.rings = 1
	_beam_cone_mesh.cap_top = false
	_beam_cone_mesh.cap_bottom = false
	_beam_cone.mesh = _beam_cone_mesh

	_beam_cone_mat = ShaderMaterial.new()
	_beam_cone_mat.shader = BEAM_SHADER
	_beam_cone.material_override = _beam_cone_mat
	add_child(_beam_cone)

	# Smooth circular spotlight projection disc for non-paintable surfaces (white walls, obstacles, black)
	_surface_spot_disc = MeshInstance3D.new()
	_surface_spot_disc.name = "SurfaceSpotDisc"
	_surface_spot_disc.top_level = true
	_surface_spot_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_surface_spot_disc.mesh = quad
	_surface_spot_mat = ShaderMaterial.new()
	_surface_spot_mat.shader = SPOT_DISC_SHADER
	_surface_spot_disc.material_override = _surface_spot_mat
	_surface_spot_disc.visible = false
	add_child(_surface_spot_disc)


func _get_spot_slot() -> int:
	return 0 if peer_id == 1 else 1


func compute_spot_radius(hit_distance: float) -> float:
	var r := hit_distance * tan(deg_to_rad(SPOT_HALF_ANGLE_DEG))
	return clampf(r, MIN_BRUSH_RADIUS, MAX_BRUSH_RADIUS)


func set_spawn_transform(pos: Vector3, yaw: float = 0.0) -> void:
	spawn_position = pos
	spawn_yaw = yaw
	global_position = pos
	rotation.y = yaw


func is_alive() -> bool:
	return _alive and _respawn_invuln_timer <= 0.0


func get_selected_cmy() -> Vector3i:
	return ColorMath.from_channel(selected_channel, selected_intensity)


## Ink the flashlight adds to a colour lock / paint basin, in the target's scale.
func get_selected_ink(fine: bool) -> Vector3i:
	if fine:
		if fine_mode:
			var v := Vector3i.ZERO
			v[selected_channel] = selected_fine
			return v
		return get_selected_cmy() * 85
	return get_selected_cmy()


## Colour of the light itself (lens, beam, spot) in either mode.
func get_selected_rgb() -> Color:
	if fine_mode:
		return ColorMath.to_rgb_fine(get_selected_ink(true))
	return ColorMath.to_rgb(get_selected_cmy())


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
	match zone_name:
		"Head":
			head_cmy = new_cmy
		"Torso":
			torso_cmy = new_cmy
		"Legs":
			legs_cmy = new_cmy


func reset_colors_to_white() -> void:
	head_cmy = ColorMath.WHITE
	torso_cmy = ColorMath.WHITE
	legs_cmy = ColorMath.WHITE


## Player-triggered colour reset (Enter): wipes this player's own Head / Torso /
## Legs back to white without respawning. Synced through the host when networked.
func request_color_reset() -> void:
	if not _alive:
		return
	if head_cmy == ColorMath.WHITE and torso_cmy == ColorMath.WHITE and legs_cmy == ColorMath.WHITE:
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.reset_player_colors(peer_id)
		nm.status_banner_requested.emit("Colours reset — back to white", Color(0.95, 0.93, 0.9))
	else:
		reset_colors_to_white()


func trigger_death(reason: String) -> void:
	if not is_alive():
		return
	_alive = false
	_end_active_stroke()
	is_firing_flashlight = false
	if has_node("/root/NetworkManager"):
		get_node("/root/NetworkManager").report_player_death(peer_id, reason)
	else:
		respawn_as_white()


func respawn_as_white() -> void:
	reset_colors_to_white()
	_end_active_stroke()
	_painted_zones_this_press.clear()
	is_firing_flashlight = false
	velocity = Vector3.ZERO
	global_position = spawn_position
	rotation.y = spawn_yaw
	camera_pitch = 0.0
	_alive = true
	_respawn_invuln_timer = RESPAWN_INVULN_SEC


func set_input_paused(paused: bool) -> void:
	input_paused = paused
	if paused:
		is_firing_flashlight = false
		_end_active_stroke()
		_painted_zones_this_press.clear()
	if is_multiplayer_authority():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func _get_active_camera() -> Camera3D:
	return camera


func _apply_zone_materials() -> void:
	if not is_node_ready():
		return
	if _head_mat == null:
		_head_mat = ColorMath.create_cmy_material(head_cmy, false)
	else:
		ColorMath.apply_to_material(_head_mat, head_cmy, false)
	if _torso_mat == null:
		_torso_mat = ColorMath.create_cmy_material(torso_cmy, false)
	else:
		ColorMath.apply_to_material(_torso_mat, torso_cmy, false)
	if _legs_mat == null:
		_legs_mat = ColorMath.create_cmy_material(legs_cmy, false)
	else:
		ColorMath.apply_to_material(_legs_mat, legs_cmy, false)

	visuals.set_zone_materials(_head_mat, _torso_mat, _legs_mat)
	_update_overhead_label()


## Lens, ink window and tier LEDs on both PaintLights + the glowing backpack vial.
func _update_flashlight_lens() -> void:
	if not is_node_ready() or view_light == null:
		return
	var rgb := get_selected_rgb()
	view_light.set_ink(rgb, selected_intensity)
	view_light.set_fine_value(selected_fine if fine_mode else -1, selected_channel)
	var hand_light := visuals.get_hand_light()
	if hand_light != null:
		hand_light.set_fine_value(selected_fine if fine_mode else -1, selected_channel)
	visuals.set_ink(rgb, selected_intensity, selected_channel)


func _update_overhead_label() -> void:
	if not is_node_ready() or overhead_label == null:
		return
	var p_idx := 1 if peer_id == 1 else 2
	overhead_label.text = "P%d\nH:%s T:%s L:%s" % [
		p_idx,
		ColorMath.short_tuple(head_cmy),
		ColorMath.short_tuple(torso_cmy),
		ColorMath.short_tuple(legs_cmy)
	]


func _bind_settings() -> void:
	if not has_node("/root/SettingsManager"):
		return
	var sm := get_node("/root/SettingsManager")
	_mouse_sens_scale = sm.mouse_sensitivity_scale
	camera.fov = sm.camera_fov
	if not sm.mouse_sensitivity_changed.is_connected(_on_mouse_sens_changed):
		sm.mouse_sensitivity_changed.connect(_on_mouse_sens_changed)
	if not sm.fov_changed.is_connected(_on_fov_changed):
		sm.fov_changed.connect(_on_fov_changed)


func _on_mouse_sens_changed(scale_val: float) -> void:
	_mouse_sens_scale = scale_val


func _on_fov_changed(fov_val: float) -> void:
	if camera != null:
		camera.fov = fov_val


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or input_paused:
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := MOUSE_SENSITIVITY * _mouse_sens_scale
		rotate_y(-event.relative.x * sens)
		camera_pitch -= event.relative.y * sens

	if event.is_action_pressed("select_cyan"):
		selected_channel = ColorMath.CHANNEL_CYAN
	elif event.is_action_pressed("select_magenta"):
		selected_channel = ColorMath.CHANNEL_MAGENTA
	elif event.is_action_pressed("select_yellow"):
		selected_channel = ColorMath.CHANNEL_YELLOW
	elif event.is_action_pressed("cycle_color_prev"):
		selected_channel = posmod(selected_channel - 1, 3)
	elif event.is_action_pressed("cycle_color_next"):
		selected_channel = posmod(selected_channel + 1, 3)
	elif event.is_action_pressed("intensity_up"):
		if fine_mode:
			selected_fine = mini(ColorMath.FINE_MAX, selected_fine + (1 if Input.is_key_pressed(KEY_SHIFT) else 5))
		else:
			selected_intensity = mini(ColorMath.MAX_INTENSITY, selected_intensity + 1)
	elif event.is_action_pressed("intensity_down"):
		if fine_mode:
			selected_fine = maxi(0, selected_fine - (1 if Input.is_key_pressed(KEY_SHIFT) else 5))
		else:
			selected_intensity = maxi(ColorMath.MIN_INTENSITY, selected_intensity - 1)
	elif event.is_action_pressed("cycle_intensity"):
		if fine_mode:
			selected_fine = (selected_fine + 1) % (ColorMath.FINE_MAX + 1)
		else:
			selected_intensity = (selected_intensity % 3) + 1
	elif event.is_action_pressed("reset_colors"):
		request_color_reset()
	elif event.is_action_pressed("fire_flashlight"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			is_firing_flashlight = true
			_painted_zones_this_press.clear()
			_end_active_stroke()
			var hit := _perform_aim_raycast()
			_apply_flashlight_hit(hit)
	elif event.is_action_released("fire_flashlight"):
		is_firing_flashlight = false
		_end_active_stroke()
		_painted_zones_this_press.clear()


func _physics_process(delta: float) -> void:
	if _respawn_invuln_timer > 0.0:
		_respawn_invuln_timer = maxf(0.0, _respawn_invuln_timer - delta)

	if not is_multiplayer_authority():
		return

	if input_paused:
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		move_and_slide()
		return

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY

	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move_dir := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	if move_dir.length_squared() > 0.001:
		velocity.x = move_dir.x * MOVE_SPEED
		velocity.z = move_dir.z * MOVE_SPEED
	else:
		velocity.x = move_toward(velocity.x, 0.0, MOVE_SPEED * 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, MOVE_SPEED * 10.0 * delta)

	move_and_slide()

	var hit := _perform_aim_raycast()
	_update_aim_and_beam_state(hit)

	if is_firing_flashlight and Input.is_action_pressed("fire_flashlight") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_apply_flashlight_hit(hit)
	elif is_firing_flashlight:
		is_firing_flashlight = false
		_end_active_stroke()
		_painted_zones_this_press.clear()


func _process(delta: float) -> void:
	_update_model_animation(delta)
	_update_spotlight_visuals()


## Feeds the character model (walk cycle, aim, jump pose) and sways the
## first-person PaintLight.
func _update_model_animation(delta: float) -> void:
	if delta <= 0.0:
		return
	var world_vel := velocity
	var grounded := is_on_floor()
	if not is_multiplayer_authority():
		# Remote players: derive motion from the replicated position.
		var raw := (global_position - _anim_last_pos) / delta
		if raw.length() > 30.0:
			raw = Vector3.ZERO  # teleport / respawn
		_anim_velocity = _anim_velocity.lerp(raw, clampf(delta * 12.0, 0.0, 1.0))
		world_vel = _anim_velocity
		grounded = absf(world_vel.y) < 0.8
	_anim_last_pos = global_position
	var local_vel := global_transform.basis.inverse() * world_vel
	visuals.animate(delta, local_vel, grounded, camera_pitch, is_firing_flashlight)

	if is_multiplayer_authority() and flashlight_pivot.visible:
		var speed := Vector2(velocity.x, velocity.z).length()
		var move_t := clampf(speed / MOVE_SPEED, 0.0, 1.0) * (1.0 if grounded else 0.3)
		_view_bob_phase = fposmod(_view_bob_phase + delta * (2.5 + speed * 1.45), TAU)
		_view_kick = lerpf(_view_kick, 1.0 if is_firing_flashlight else 0.0, clampf(delta * 14.0, 0.0, 1.0))
		var bob := Vector3(sin(_view_bob_phase) * 0.012, -absf(cos(_view_bob_phase)) * 0.012, 0.0) * move_t
		var push := Vector3(0.0, 0.004, -0.025) * _view_kick
		flashlight_pivot.transform = Transform3D(
			_view_rest.basis.rotated(Vector3.RIGHT, -0.03 * _view_kick),
			_view_rest.origin + bob + push)
		view_light.set_firing(is_firing_flashlight)


## Where the beam cone starts: the view-model lens locally, the hand-held lens for others.
func _beam_origin() -> Vector3:
	if not is_multiplayer_authority():
		var hand_light := visuals.get_hand_light()
		if hand_light != null and hand_light.is_visible_in_tree():
			return hand_light.nozzle.global_position
	return flashlight_nozzle.global_position


func _get_self_exclude_rids() -> Array[RID]:
	return [
		get_rid(),
		head_zone.get_rid(),
		torso_zone.get_rid(),
		legs_zone.get_rid(),
	]


func _perform_aim_raycast() -> Dictionary:
	var origin := camera.global_position
	var direction := -camera.global_transform.basis.z
	var target := origin + direction * FLASHLIGHT_RANGE

	var query := PhysicsRayQueryParameters3D.create(origin, target, FLASHLIGHT_RAY_MASK)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = _get_self_exclude_rids()
	return get_world_3d().direct_space_state.intersect_ray(query)


func _update_aim_and_beam_state(hit: Dictionary) -> void:
	var origin := camera.global_position
	var direction := -camera.global_transform.basis.z
	var text := ""
	var hover_info: Dictionary = {}

	if hit.is_empty():
		beam_has_hit = false
		beam_hit_point = origin + direction * 12.0
		beam_hit_normal = -direction
		beam_spot_radius = MAX_BRUSH_RADIUS
		_clear_hovered_paintable_spot()
	else:
		beam_has_hit = true
		beam_hit_point = hit["position"]
		beam_hit_normal = hit["normal"]
		var hit_dist := origin.distance_to(beam_hit_point)
		beam_spot_radius = compute_spot_radius(hit_dist)

		var collider: Object = hit["collider"]
		var paintable := _extract_paintable_surface(collider)
		if paintable != null and paintable.is_paintable:
			_set_hovered_paintable_spot(paintable, beam_hit_point)
			var sampled := paintable.sample_cmy_at_world(beam_hit_point)
			if ColorMath.is_white(sampled):
				text = "White Surface (Solid — Sweep to Carve)"
				hover_info = {"title": "White Surface (Solid — Sweep to Carve)", "cmy": ColorMath.WHITE, "has_color": false}
			elif ColorMath.is_black(sampled):
				text = "Painted (3,3,3) BLACK (LETHAL)"
				hover_info = {"title": "Painted Wall — LETHAL", "cmy": ColorMath.BLACK, "has_color": true}
			else:
				text = "Painted %s (Carved)" % ColorMath.describe(sampled)
				hover_info = {"title": "Painted Surface (Carved)", "cmy": sampled, "has_color": true}
		else:
			_clear_hovered_paintable_spot()
			var hover_owner := _extract_hover_owner(collider)
			if hover_owner != null:
				var kind := str((collider as Node).get_meta("hover_kind", ""))
				hover_info = hover_owner.get_hover_info(kind)
				text = str(hover_info.get("title", ""))
			elif collider is BodyZoneArea:
				var bz := collider as BodyZoneArea
				var z_cmy := bz.get_cmy_color()
				if bz.is_player_zone() and bz.get_owner_peer_id() != peer_id:
					text = "Partner %s %s" % [bz.zone_name, ColorMath.short_tuple(z_cmy)]
					hover_info = {"title": "Partner %s" % bz.zone_name, "cmy": z_cmy, "has_color": true}
				elif bz.is_mannequin_zone():
					text = "Mannequin %s %s" % [bz.zone_name, ColorMath.short_tuple(z_cmy)]
					hover_info = {"title": "Mannequin %s" % bz.zone_name, "cmy": z_cmy, "has_color": true}
			else:
				var obs := _extract_colored_obstacle(collider)
				if obs != null:
					text = "Obstacle %s" % ColorMath.describe(obs.cmy_color)
					hover_info = {"title": "Colored Obstacle", "cmy": obs.cmy_color, "has_color": true}
				elif _is_black_kill_zone(collider):
					text = "BLACK (Universally Lethal)"
					hover_info = {"title": "Black Surface — LETHAL", "cmy": ColorMath.BLACK, "has_color": true}

	if text != _last_aim_text:
		_last_aim_text = text
		aim_target_changed.emit(text)

	var hover_key := ""
	if not hover_info.is_empty():
		hover_key = "%s|%s|%s" % [hover_info["title"], str(hover_info["cmy"]), str(hover_info["has_color"])]
	if hover_key != _last_hover_key:
		_last_hover_key = hover_key
		aim_hover_changed.emit(hover_info)


func _set_hovered_paintable_spot(surface: PaintableSurface, world_hit: Vector3) -> void:
	var slot := _get_spot_slot()
	if _hovered_paintable != null and _hovered_paintable != surface and is_instance_valid(_hovered_paintable):
		_hovered_paintable.clear_spotlight_preview(slot)
	_hovered_paintable = surface
	var hit_2d := surface.world_to_surface_2d(world_hit)
	surface.set_spotlight_preview(slot, true, hit_2d, beam_spot_radius, get_selected_cmy(), is_firing_flashlight)


func _clear_hovered_paintable_spot() -> void:
	if _hovered_paintable != null and is_instance_valid(_hovered_paintable):
		_hovered_paintable.clear_spotlight_preview(_get_spot_slot())
	_hovered_paintable = null


func _update_spotlight_visuals() -> void:
	if not is_node_ready() or _beam_cone == null:
		return

	var start_pos := _beam_origin()
	var end_pos := beam_hit_point
	if not is_multiplayer_authority() and not beam_has_hit:
		end_pos = start_pos - camera_pivot.global_transform.basis.z * 8.0

	var dist := start_pos.distance_to(end_pos)
	if dist < 0.08:
		_beam_cone.visible = false
		_surface_spot_disc.visible = false
		return

	var rgb := get_selected_rgb()
	_beam_cone.visible = true
	_beam_cone_mesh.top_radius = 0.055
	_beam_cone_mesh.bottom_radius = beam_spot_radius
	_beam_cone_mesh.height = dist

	var alpha := 0.28 if is_firing_flashlight else 0.11
	var boost := 1.45 if is_firing_flashlight else 0.8
	_beam_cone_mat.set_shader_parameter("beam_color", Color(rgb.r, rgb.g, rgb.b, alpha))
	_beam_cone_mat.set_shader_parameter("intensity_boost", boost)

	# Align CylinderMesh (+Y axis = nozzle, -Y axis = surface hit)
	var mid := (start_pos + end_pos) * 0.5
	var y_axis := (start_pos - end_pos).normalized()
	var ref_up := Vector3.UP if absf(y_axis.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var x_axis := ref_up.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	_beam_cone.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis), mid)

	# For remote peers, also project their spotlight onto any PaintableSurface they hit
	if not is_multiplayer_authority():
		_update_remote_paintable_spot()

	# Show crisp circular surface light disc when aiming at non-paintable geometry
	if beam_has_hit and _hovered_paintable == null:
		_surface_spot_disc.visible = true
		_surface_spot_mat.set_shader_parameter("spot_color", Color(rgb.r, rgb.g, rgb.b, 1.0))
		_surface_spot_mat.set_shader_parameter("firing", 1.0 if is_firing_flashlight else 0.0)
		var n := beam_hit_normal.normalized()
		if n.length_squared() < 0.1:
			n = (start_pos - end_pos).normalized()
		var up := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
		var right := up.cross(n).normalized()
		var ortho_up := n.cross(right).normalized()
		var spot_basis := Basis(right * beam_spot_radius, ortho_up * beam_spot_radius, n)
		_surface_spot_disc.global_transform = Transform3D(spot_basis, end_pos + n * 0.015)
	else:
		_surface_spot_disc.visible = false


func _update_remote_paintable_spot() -> void:
	if not beam_has_hit:
		_clear_hovered_paintable_spot()
		return
	var best_surface: PaintableSurface = null
	for node in get_tree().get_nodes_in_group("paintable_surfaces"):
		if node is PaintableSurface:
			var s := node as PaintableSurface
			var lp := s.to_local(beam_hit_point)
			var half := s.surface_size * 0.5 + Vector3(0.15, 0.15, 0.15)
			if absf(lp.x) <= half.x and absf(lp.y) <= half.y and absf(lp.z) <= half.z:
				best_surface = s
				break
	if best_surface != null:
		_set_hovered_paintable_spot(best_surface, beam_hit_point)
	else:
		_clear_hovered_paintable_spot()


func _apply_flashlight_hit(hit: Dictionary) -> void:
	if hit.is_empty():
		_end_active_stroke()
		return

	var collider: Object = hit["collider"]
	var hit_pos: Vector3 = hit["position"]
	var incoming_cmy := get_selected_cmy()
	var nm := get_node_or_null("/root/NetworkManager")

	# 0) Colour locks / paint basins: one dose of ink per button press, whole object.
	var ink_owner := _extract_ink_owner(collider)
	if ink_owner != null:
		_end_active_stroke()
		var ink_key := "ink_%s" % str(ink_owner.get_path())
		if not _painted_zones_this_press.has(ink_key):
			_painted_zones_this_press[ink_key] = true
			var incoming_ink := get_selected_ink(ink_owner.is_fine())
			if nm != null:
				nm.paint_ink_target(ink_owner.get_path(), incoming_ink)
			else:
				ink_owner.set_ink_state(ink_owner.mix_ink(incoming_ink))
		return

	# 1) Partner or TestMannequin Body Zones (Head / Torso / Legs — once per zone per button press)
	if collider is BodyZoneArea:
		_end_active_stroke()
		var bz := collider as BodyZoneArea
		if bz.is_player_zone() and bz.get_owner_peer_id() != peer_id:
			var key := "p_%d_%s" % [bz.get_owner_peer_id(), bz.zone_name]
			if not _painted_zones_this_press.has(key):
				_painted_zones_this_press[key] = true
				if nm != null:
					nm.paint_player_zone(bz.get_owner_peer_id(), bz.zone_name, incoming_cmy)
				else:
					var target_p := bz.owner_actor
					target_p.set_zone_cmy(bz.zone_name, ColorMath.mix(target_p.get_zone_cmy(bz.zone_name), incoming_cmy))
		elif bz.is_mannequin_zone():
			var key := "m_%s_%s" % [str(bz.owner_actor.get_path()), bz.zone_name]
			if not _painted_zones_this_press.has(key):
				_painted_zones_this_press[key] = true
				if nm != null:
					nm.paint_mannequin_zone(bz.owner_actor.get_path(), bz.zone_name, incoming_cmy)
				else:
					var target_m := bz.owner_actor
					target_m.set_zone_cmy(bz.zone_name, ColorMath.mix(target_m.get_zone_cmy(bz.zone_name), incoming_cmy))
		return

	# 2) Freeform PaintableSurface (smooth continuous stroke painting & hole carving!)
	var paintable := _extract_paintable_surface(collider)
	if paintable != null and paintable.is_paintable:
		var hit_dist := camera.global_position.distance_to(hit_pos)
		var radius := compute_spot_radius(hit_dist)
		var hit_2d := paintable.world_to_surface_2d(hit_pos)

		if _active_surface != paintable or _active_stroke_id == -1 or _active_stroke_cmy != incoming_cmy:
			_active_surface = paintable
			_active_stroke_cmy = incoming_cmy
			_active_stroke_id = nm.allocate_stroke_id() if nm != null else _alloc_offline_stroke_id()
			_last_stroke_pt_2d = hit_2d
			_last_stroke_radius = radius
			if nm != null:
				nm.begin_surface_stroke(paintable.get_path(), _active_stroke_id, hit_2d, radius, incoming_cmy)
			else:
				paintable.begin_stroke(_active_stroke_id, hit_2d, radius, incoming_cmy)
		else:
			if hit_2d.distance_to(_last_stroke_pt_2d) >= STROKE_STEP_DIST or absf(radius - _last_stroke_radius) >= 0.08:
				_last_stroke_pt_2d = hit_2d
				_last_stroke_radius = radius
				if nm != null:
					nm.extend_surface_stroke(paintable.get_path(), _active_stroke_id, hit_2d, radius)
				else:
					paintable.extend_stroke(_active_stroke_id, hit_2d, radius)
		return

	# 3) Non-paintable solid wall / obstacle / black zone
	_end_active_stroke()


func _alloc_offline_stroke_id() -> int:
	var sid := _local_offline_stroke_seq
	_local_offline_stroke_seq += 1
	return sid


func _end_active_stroke() -> void:
	_active_surface = null
	_active_stroke_id = -1


## Public helper for firing a single instant spot programmatically (used in tests).
func fire_flashlight() -> void:
	_painted_zones_this_press.clear()
	_end_active_stroke()
	var hit := _perform_aim_raycast()
	_apply_flashlight_hit(hit)
	_end_active_stroke()


## Colour lock door / paint basin behind a collider (they tag it with "ink_owner").
func _extract_ink_owner(collider: Object) -> Node:
	if collider is Node and (collider as Node).has_meta("ink_owner"):
		var owner_node: Variant = (collider as Node).get_meta("ink_owner")
		if owner_node is Node and is_instance_valid(owner_node):
			return owner_node
	return null


## Object that describes itself for the colour hover tooltip ("hover_owner").
func _extract_hover_owner(collider: Object) -> Node:
	if collider is Node and (collider as Node).has_meta("hover_owner"):
		var owner_node: Variant = (collider as Node).get_meta("hover_owner")
		if owner_node is Node and is_instance_valid(owner_node) and owner_node.has_method("get_hover_info"):
			return owner_node
	return null


func _extract_paintable_surface(collider: Object) -> PaintableSurface:
	if collider is PaintableSurface:
		return collider as PaintableSurface
	if collider is Node:
		var p := (collider as Node).get_parent()
		if p is PaintableSurface:
			return p as PaintableSurface
	return null


func _extract_colored_obstacle(collider: Object) -> ColoredObstacle:
	if collider is ColoredObstacle:
		return collider as ColoredObstacle
	if collider is Node:
		var p := (collider as Node).get_parent()
		if p is ColoredObstacle:
			return p as ColoredObstacle
	return null


func _is_black_kill_zone(collider: Object) -> bool:
	if collider is BlackKillZone:
		return true
	if collider is Node and (collider as Node).get_parent() is BlackKillZone:
		return true
	return false
