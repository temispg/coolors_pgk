@tool
class_name ColorPlatform
extends StaticBody3D
## Parkour platform in a CMY colour. It is solid only for players whose LEGS have
## exactly that colour; everyone else falls straight through it into the abyss.
## Implemented with per-player collision exceptions, refreshed whenever a
## player's legs change colour (PlayerController.legs_cmy) or a platform spawns.

@export var cmy: Vector3i = Vector3i(3, 0, 0):
	set(value):
		cmy = ColorMath.clamp_cmy(value)
		_apply_visuals()
		if is_inside_tree() and not Engine.is_editor_hint():
			_refresh_all_players()

@export var size: Vector3 = Vector3(2.4, 0.4, 2.4):
	set(value):
		size = Vector3(maxf(0.3, value.x), maxf(0.1, value.y), maxf(0.3, value.z))
		_rebuild()

var _mesh: MeshInstance3D
var _shape: CollisionShape3D
var _material: StandardMaterial3D
## peer_id -> true while that player is excepted (passes through).
var _excepted: Dictionary = {}


func _ready() -> void:
	collision_layer = 1 # WorldSolid (rays and feet hit it)
	collision_mask = 0
	set_meta("hover_owner", self)
	set_meta("hover_kind", "platform")
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group("color_platforms")
	_refresh_all_players.call_deferred()


func _rebuild() -> void:
	if not is_node_ready():
		return
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "Mesh"
		add_child(_mesh)
	if _shape == null:
		_shape = CollisionShape3D.new()
		_shape.name = "Shape"
		add_child(_shape)
	var box := BoxMesh.new()
	box.size = size
	_mesh.mesh = box
	var shape := BoxShape3D.new()
	shape.size = size
	_shape.shape = shape
	_apply_visuals()


func _apply_visuals() -> void:
	if _mesh == null:
		return
	if _material == null:
		_material = StandardMaterial3D.new()
	ColorMath.apply_to_material(_material, cmy, true)
	_mesh.material_override = _material


func get_hover_info(_kind: String) -> Dictionary:
	return {"title": "Colour platform", "cmy": cmy, "has_color": true, "fine": false}


## Solid for `player` only if its legs match.
func update_for(player: Node) -> void:
	if not (player is PhysicsBody3D) or not ("legs_cmy" in player):
		return
	var pid: int = player.peer_id
	var should_pass: bool = player.legs_cmy != cmy
	if should_pass == bool(_excepted.get(pid, false)):
		return
	if should_pass:
		(player as PhysicsBody3D).add_collision_exception_with(self)
	else:
		(player as PhysicsBody3D).remove_collision_exception_with(self)
	_excepted[pid] = should_pass


func _refresh_all_players() -> void:
	for p in get_tree().get_nodes_in_group("players"):
		update_for(p)


## Called by PlayerController whenever its legs colour changes.
static func refresh_player(player: Node) -> void:
	if not player.is_inside_tree():
		return
	for platform in player.get_tree().get_nodes_in_group("color_platforms"):
		(platform as ColorPlatform).update_for(player)
