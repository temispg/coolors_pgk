@tool
class_name Checkpoint
extends Node3D
## Team checkpoint (parkour). The first player to step into its area activates it
## for everyone: from then on both players respawn here (side by side), even the
## one who never reached it. Checkpoints only move forward (higher `index`).

@export var index: int = 1
@export var area_size: Vector3 = Vector3(3.4, 2.4, 3.4):
	set(value):
		area_size = value
		_rebuild()

## Where the beacon pole stands, relative to the checkpoint origin.
@export var beacon_offset: Vector3 = Vector3(1.35, 0.0, 1.35):
	set(value):
		beacon_offset = value
		_rebuild()

var _ring_mat: StandardMaterial3D
var _active: bool = false
var _time: float = 0.0


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group("checkpoints")
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.checkpoint_reached.connect(_on_checkpoint_reached)
		if nm.current_checkpoint >= index:
			_set_active(true)


func _process(delta: float) -> void:
	if not _active or Engine.is_editor_hint() or _ring_mat == null:
		return
	_time += delta
	var hue := fposmod(_time * 0.15, 1.0)
	var c := Color.from_hsv(hue, 0.55, 1.0)
	_ring_mat.albedo_color = c
	_ring_mat.emission = c


## Respawn point for a given player: left / right of the island centre.
func spawn_for(peer_id: int) -> Vector3:
	var side := -0.7 if peer_id == 1 else 0.7
	return global_position + global_basis.x * side + Vector3(0.0, 0.05, 0.0)


func _rebuild() -> void:
	if not is_node_ready():
		return
	for c in get_children():
		c.free()
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.24, 0.235, 0.265)
	pole_mat.roughness = 0.5
	var pole := MeshInstance3D.new()
	pole.name = "Pole"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.045
	cyl.bottom_radius = 0.06
	cyl.height = 2.0
	pole.mesh = cyl
	pole.position = beacon_offset + Vector3(0.0, 1.0, 0.0)
	pole.material_override = pole_mat
	add_child(pole)

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(0.95, 0.95, 0.96)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(0.95, 0.95, 0.96)
	_ring_mat.emission_energy_multiplier = 0.2
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.16
	torus.outer_radius = 0.24
	ring.mesh = torus
	ring.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	ring.position = beacon_offset + Vector3(0.0, 2.2, 0.0)
	ring.material_override = _ring_mat
	add_child(ring)

	var area := Area3D.new()
	area.name = "Trigger"
	area.collision_layer = 0
	area.collision_mask = 8 # PlayerZone
	area.monitorable = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = area_size
	cs.shape = box
	cs.position.y = area_size.y * 0.5
	area.add_child(cs)
	add_child(area)
	if not Engine.is_editor_hint():
		area.area_entered.connect(_on_area_entered)
	_set_active(_active)


func _on_area_entered(area: Area3D) -> void:
	if _active or not (area is BodyZoneArea) or not (area as BodyZoneArea).is_player_zone():
		return
	var player := (area as BodyZoneArea).owner_actor
	if player == null or not player.is_multiplayer_authority():
		return
	if player.has_method("is_alive") and not player.is_alive():
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.reach_checkpoint(index)
	else:
		_on_checkpoint_reached(index)


func _on_checkpoint_reached(reached: int) -> void:
	if reached != index:
		return
	_set_active(true)
	for p in get_tree().get_nodes_in_group("players"):
		if "spawn_position" in p:
			p.spawn_position = spawn_for(p.peer_id)
			p.spawn_yaw = global_rotation.y


func _set_active(on: bool) -> void:
	_active = on
	if _ring_mat != null:
		_ring_mat.emission_energy_multiplier = 1.4 if on else 0.2
		if not on:
			_ring_mat.albedo_color = Color(0.95, 0.95, 0.96)
			_ring_mat.emission = Color(0.95, 0.95, 0.96)
