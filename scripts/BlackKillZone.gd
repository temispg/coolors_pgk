@tool
class_name BlackKillZone
extends Node3D
## Universally lethal pitch-black (3,3,3) kill-zone. Cannot be painted; kills any player on contact.

@export var zone_size: Vector3 = Vector3(3.0, 0.5, 3.0):
	set(value):
		zone_size = Vector3(maxf(0.1, value.x), maxf(0.1, value.y), maxf(0.1, value.z))
		_rebuild_geometry()

@export var kill_reason: String = "Black Kill-Zone"
@export var show_mesh: bool = true:
	set(value):
		show_mesh = value
		if is_node_ready() and mesh_instance != null:
			mesh_instance.visible = show_mesh

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var kill_area: Area3D = $KillArea
@onready var collision_shape: CollisionShape3D = $KillArea/CollisionShape3D

const is_paintable: bool = false
var _material: StandardMaterial3D


func _ready() -> void:
	_material = ColorMath.create_cmy_material(ColorMath.BLACK, false)
	_rebuild_geometry()
	if Engine.is_editor_hint():
		return
	add_to_group("black_kill_zones")
	kill_area.area_entered.connect(_on_kill_area_entered)


func _rebuild_geometry() -> void:
	if not is_node_ready():
		return
	var box_mesh := BoxMesh.new()
	box_mesh.size = zone_size
	mesh_instance.mesh = box_mesh
	mesh_instance.visible = show_mesh
	if _material != null:
		mesh_instance.material_override = _material

	var shape := BoxShape3D.new()
	shape.size = zone_size
	collision_shape.shape = shape


func _on_kill_area_entered(area: Area3D) -> void:
	if area is BodyZoneArea:
		var zone := area as BodyZoneArea
		if not zone.is_player_zone():
			return
		var player := zone.owner_actor
		if player == null or not player.has_method("is_alive") or not player.is_alive():
			return
		if not player.is_multiplayer_authority():
			return
		player.trigger_death(kill_reason)
