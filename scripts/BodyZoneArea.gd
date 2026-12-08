class_name BodyZoneArea
extends Area3D
## Represents one of the three independent body zones (Head, Torso, Legs) on a player or mannequin.

@export_enum("Head", "Torso", "Legs") var zone_name: String = "Head"

## Reference to the owning Player or TestMannequin node.
var owner_actor: Node = null


func _ready() -> void:
	collision_layer = 8 # Layer 4: PlayerZone
	collision_mask = 0
	monitoring = false
	monitorable = true
	if owner_actor == null:
		owner_actor = _find_owner_actor()


func _find_owner_actor() -> Node:
	var n := get_parent()
	while n != null:
		if n.has_method("get_zone_cmy"):
			return n
		n = n.get_parent()
	return null


func get_cmy_color() -> Vector3i:
	if owner_actor != null and owner_actor.has_method("get_zone_cmy"):
		return owner_actor.get_zone_cmy(zone_name)
	return ColorMath.WHITE


func is_player_zone() -> bool:
	return owner_actor != null and owner_actor.is_in_group("players")


func is_mannequin_zone() -> bool:
	return owner_actor != null and owner_actor.is_in_group("test_mannequins")


func get_owner_peer_id() -> int:
	if owner_actor != null and "peer_id" in owner_actor:
		return int(owner_actor.peer_id)
	return -1
