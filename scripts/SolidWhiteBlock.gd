@tool
class_name SolidWhiteBlock
extends StaticBody3D
## Permanent non-paintable solid pure-white architectural geometry (floors, outer walls, ramps).
## Always has physical solid collision on Layer 1 (WorldSolid) regardless of player colors.

@export var block_size: Vector3 = Vector3(8.0, 0.5, 8.0):
	set(value):
		block_size = Vector3(maxf(0.1, value.x), maxf(0.1, value.y), maxf(0.1, value.z))
		_rebuild()

@export var tint_color: Color = Color(0.96, 0.96, 0.97, 1.0):
	set(value):
		tint_color = value
		_apply_material()

var _mesh_instance: MeshInstance3D
var _collision_shape: CollisionShape3D
var _material: StandardMaterial3D


func _ready() -> void:
	collision_layer = 1 # WorldSolid
	collision_mask = 0
	_ensure_children()
	_rebuild()


func _ensure_children() -> void:
	_mesh_instance = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "MeshInstance3D"
		add_child(_mesh_instance)

	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		add_child(_collision_shape)

	_apply_material()


func _apply_material() -> void:
	if _mesh_instance == null:
		return
	if _material == null:
		_material = StandardMaterial3D.new()
	_material.albedo_color = tint_color
	_material.roughness = 0.95
	_material.metallic = 0.0
	_material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_material.emission_enabled = true
	_material.emission = tint_color
	_material.emission_energy_multiplier = 0.25
	_mesh_instance.material_override = _material


func _rebuild() -> void:
	if not is_node_ready():
		return
	_ensure_children()
	var box := BoxMesh.new()
	box.size = block_size
	_mesh_instance.mesh = box

	var shape := BoxShape3D.new()
	shape.size = block_size
	_collision_shape.shape = shape
