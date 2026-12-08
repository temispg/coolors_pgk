@tool
class_name GoalZone
extends Node3D
## Finish platform: a flowing rainbow pad. When every connected player stands on it
## (or the solo player), the host announces "Level Completed" to all peers; the HUD
## shows it briefly and returns everyone to the main menu. The pad is neutral —
## solid when `solid` is on (parkour), never lethal, never a paint colour.

const RAINBOW_SHADER := preload("res://shaders/rainbow.gdshader")

@export var pad_size: Vector3 = Vector3(5.0, 0.2, 4.0):
	set(value):
		pad_size = value
		_rebuild()

@export var victory_message: String = "LEVEL 01 COMPLETE! Both players solved Chromatic Divide!"

## Give the pad its own collision (needed where there is no floor under it).
@export var solid: bool = false:
	set(value):
		solid = value
		_rebuild()

## Minimum number of players required on the finish pad to complete the level.
## 0 = match the currently connected peer count; >= 1 = strictly require at least N players.
@export_range(0, 8) var required_players: int = 0:
	set(value):
		required_players = maxi(0, value)
		_update_label()

var _mesh: MeshInstance3D
var _area: Area3D
var _shape: CollisionShape3D
var _label: Label3D
var _body: StaticBody3D
var _players_inside: Dictionary = {}
var _completed: bool = false


func _ready() -> void:
	_ensure_children()
	_rebuild()
	if Engine.is_editor_hint():
		return
	_area.area_entered.connect(_on_area_entered)
	_area.area_exited.connect(_on_area_exited)
	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.full_level_reset_requested.connect(_on_level_reset)
		nm.player_connected.connect(_on_player_list_changed)
		nm.player_disconnected.connect(_on_player_disconnected)


func _ensure_children() -> void:
	_mesh = get_node_or_null("PadMesh") as MeshInstance3D
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "PadMesh"
		add_child(_mesh)

	_area = get_node_or_null("GoalArea") as Area3D
	if _area == null:
		_area = Area3D.new()
		_area.name = "GoalArea"
		_area.collision_layer = 0
		_area.collision_mask = 8 # PlayerZone
		_area.monitoring = true
		_area.monitorable = false
		add_child(_area)

	_shape = _area.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _shape == null:
		_shape = CollisionShape3D.new()
		_shape.name = "CollisionShape3D"
		_area.add_child(_shape)

	_label = get_node_or_null("GoalLabel") as Label3D
	if _label == null:
		_label = Label3D.new()
		_label.name = "GoalLabel"
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.font_size = 44
		_label.pixel_size = 0.008
		_label.modulate = Color(0.086, 0.082, 0.102, 1.0)
		_label.outline_size = 8
		_label.outline_modulate = Color(1, 1, 1, 0.9)
		add_child(_label)


func _rebuild() -> void:
	if not is_node_ready():
		return
	_ensure_children()
	var box := BoxMesh.new()
	box.size = pad_size
	_mesh.mesh = box
	var mat := ShaderMaterial.new()
	mat.shader = RAINBOW_SHADER
	_mesh.material_override = mat

	if solid and _body == null:
		_body = StaticBody3D.new()
		_body.name = "PadBody"
		_body.collision_layer = 1
		_body.collision_mask = 0
		_body.add_child(CollisionShape3D.new())
		add_child(_body)
	if _body != null:
		var pad_shape := BoxShape3D.new()
		pad_shape.size = pad_size
		(_body.get_child(0) as CollisionShape3D).shape = pad_shape
		_body.collision_layer = 1 if solid else 0

	var col := BoxShape3D.new()
	col.size = Vector3(pad_size.x, 2.2, pad_size.z)
	_shape.shape = col
	_shape.position = Vector3(0.0, 1.1, 0.0)
	_label.position = Vector3(0.0, 2.2, 0.0)
	_update_label()


func _update_label() -> void:
	if _label == null:
		return
	if _completed:
		_label.text = "LEVEL COMPLETED"
	else:
		var needed := _required_players()
		_label.text = "FINISH  ·  %d / %d" % [_players_inside.size(), needed]


func _required_players() -> int:
	var needed := maxi(1, required_players)
	if not Engine.is_editor_hint() and has_node("/root/NetworkManager"):
		var count: int = get_node("/root/NetworkManager").connected_peers.size()
		needed = maxi(needed, count)
	return needed


func _on_player_list_changed(_peer_id: int) -> void:
	_update_label()


func _on_player_disconnected(peer_id: int) -> void:
	_players_inside.erase(peer_id)
	_update_label()


func _on_area_entered(area: Area3D) -> void:
	if area is BodyZoneArea and area.is_player_zone():
		var pid: int = area.get_owner_peer_id()
		if not _players_inside.has(pid):
			_players_inside[pid] = 0
		_players_inside[pid] = int(_players_inside[pid]) + 1
		_check_completion()


func _on_area_exited(area: Area3D) -> void:
	if area is BodyZoneArea and area.is_player_zone():
		var pid: int = area.get_owner_peer_id()
		if _players_inside.has(pid):
			_players_inside[pid] = int(_players_inside[pid]) - 1
			if int(_players_inside[pid]) <= 0:
				_players_inside.erase(pid)
		_update_label()


func _check_completion() -> void:
	_update_label()
	if _completed:
		return
	if _players_inside.size() >= _required_players():
		var nm := get_node_or_null("/root/NetworkManager")
		# The host decides; it announces "Level Completed" to every peer.
		if nm != null and not nm.is_host():
			return
		_completed = true
		_update_label()
		if nm != null:
			nm.complete_level()


func _on_level_reset(_reason: String) -> void:
	_completed = false
	_players_inside.clear()
	_update_label()
