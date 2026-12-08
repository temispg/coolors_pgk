@tool
class_name ColoredObstacle
extends Node3D
## Colored barrier, floor platform, or moving beam using Area3D overlap detection.
## Matching body zones phase straight through; any mismatched body zone causes instant death.

@export var cmy_color: Vector3i = Vector3i(3, 0, 0):
	set(value):
		cmy_color = ColorMath.clamp_cmy(value)
		_apply_visuals()

@export var obstacle_size: Vector3 = Vector3(4.0, 2.5, 0.4):
	set(value):
		obstacle_size = Vector3(maxf(0.1, value.x), maxf(0.1, value.y), maxf(0.1, value.z))
		_rebuild_geometry()

@export var show_cmy_label: bool = true:
	set(value):
		show_cmy_label = value
		_update_label()

@export var label_offset: Vector3 = Vector3(0.0, 0.0, 0.28):
	set(value):
		label_offset = value
		_update_label()

@export var custom_label_prefix: String = "":
	set(value):
		custom_label_prefix = value
		_update_label()

@export_group("Movement")
@export var move_enabled: bool = false
@export var move_offset: Vector3 = Vector3(0.0, 0.0, 5.0)
@export var move_speed: float = 1.4
@export var move_phase_offset: float = 0.0

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var hazard_area: Area3D = $HazardArea
@onready var collision_shape: CollisionShape3D = $HazardArea/CollisionShape3D
@onready var color_label: Label3D = $ColorLabel

var _material: StandardMaterial3D
var _start_position: Vector3
var _elapsed_time: float = 0.0
var _overlapping_zones: Array[BodyZoneArea] = []


func _ready() -> void:
	_start_position = position
	_material = ColorMath.create_cmy_material(cmy_color, true)
	_rebuild_geometry()
	_apply_visuals()

	if Engine.is_editor_hint():
		return

	add_to_group("colored_obstacles")
	hazard_area.area_entered.connect(_on_hazard_area_entered)
	hazard_area.area_exited.connect(_on_hazard_area_exited)

	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.full_level_reset_requested.connect(_on_full_level_reset)


func _rebuild_geometry() -> void:
	if not is_node_ready():
		return
	var box_mesh := BoxMesh.new()
	box_mesh.size = obstacle_size
	mesh_instance.mesh = box_mesh
	if _material != null:
		mesh_instance.material_override = _material

	var shape := BoxShape3D.new()
	shape.size = obstacle_size
	collision_shape.shape = shape
	_update_label()


func _apply_visuals() -> void:
	if not is_node_ready():
		return
	if _material == null:
		_material = ColorMath.create_cmy_material(cmy_color, true)
	else:
		ColorMath.apply_to_material(_material, cmy_color, true)
	mesh_instance.material_override = _material
	_update_label()


func _update_label() -> void:
	if not is_node_ready() or color_label == null:
		return
	color_label.visible = show_cmy_label
	color_label.position = label_offset
	if show_cmy_label:
		var desc := ColorMath.describe(cmy_color)
		color_label.text = ("%s\n%s" % [custom_label_prefix, desc]) if not custom_label_prefix.is_empty() else desc
		var rgb := ColorMath.to_rgb(cmy_color)
		var luma := rgb.r * 0.299 + rgb.g * 0.587 + rgb.b * 0.114
		color_label.modulate = Color(1, 1, 1) if luma < 0.45 else Color(0.08, 0.08, 0.08)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if move_enabled:
		_elapsed_time += delta
		var t := (sin(_elapsed_time * move_speed + move_phase_offset) + 1.0) * 0.5
		position = _start_position + move_offset * t

	if not _overlapping_zones.is_empty():
		var i := _overlapping_zones.size() - 1
		while i >= 0:
			var zone := _overlapping_zones[i]
			if not is_instance_valid(zone):
				_overlapping_zones.remove_at(i)
			else:
				_check_zone(zone)
			i -= 1


func _on_hazard_area_entered(area: Area3D) -> void:
	if area is BodyZoneArea:
		var zone := area as BodyZoneArea
		if not _overlapping_zones.has(zone):
			_overlapping_zones.append(zone)
		_check_zone(zone)


func _on_hazard_area_exited(area: Area3D) -> void:
	if area is BodyZoneArea:
		_overlapping_zones.erase(area)


func _check_zone(zone: BodyZoneArea) -> void:
	if not zone.is_player_zone():
		return
	var player := zone.owner_actor
	if player == null or not player.has_method("is_alive") or not player.is_alive():
		return
	if not player.is_multiplayer_authority():
		return
	var zone_cmy := zone.get_cmy_color()
	if ColorMath.is_lethal(zone_cmy, cmy_color):
		var reason := "%s %s mismatched %s" % [
			zone.zone_name,
			ColorMath.short_tuple(zone_cmy),
			ColorMath.describe(cmy_color)
		]
		player.trigger_death(reason)


func _on_full_level_reset(_reason: String) -> void:
	_elapsed_time = 0.0
	if move_enabled:
		position = _start_position
	_overlapping_zones.clear()
