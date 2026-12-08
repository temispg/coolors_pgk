@tool
class_name PaintBasin
extends Node3D
## Paint basin on parkour islands. Paint it with the flashlight like a colour lock
## (every press mixes into the whole basin), then step in: your LEGS take the
## basin's colour (replacing whatever they had). Pair it with a ResetPlate.
## The rim is low and has no collision, so you simply walk into it.

@export var radius: float = 0.75:
	set(value):
		radius = maxf(0.4, value)
		_rebuild()

var _state: Vector3i = Vector3i.ZERO
var _liquid_mat: StandardMaterial3D
var _inside: Dictionary = {}  # peer_id -> PlayerController standing in the basin


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group("ink_targets")
	add_to_group("paint_basins")
	if has_node("/root/NetworkManager"):
		get_node("/root/NetworkManager").full_level_reset_requested.connect(func(_r: String) -> void: set_ink_state(Vector3i.ZERO))


# --- Ink target API --------------------------------------------------------------

func is_fine() -> bool:
	return false


func get_ink_state() -> Vector3i:
	return _state


func mix_ink(incoming: Vector3i) -> Vector3i:
	return ColorMath.mix(_state, incoming)


func set_ink_state(state: Vector3i) -> void:
	_state = ColorMath.clamp_cmy(state)
	_refresh()
	# Re-dip anyone already standing in the basin.
	for pid in _inside.keys():
		_dip(_inside[pid])


func get_hover_info(_kind: String) -> Dictionary:
	return {"title": "Paint basin", "cmy": _state, "has_color": _state != Vector3i.ZERO, "fine": false}


# --- Building -------------------------------------------------------------------

func _rebuild() -> void:
	if not is_node_ready():
		return
	for c in get_children():
		c.free()

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.24, 0.235, 0.265)
	rim_mat.roughness = 0.5
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.09
	torus.outer_radius = radius
	torus.rings = 40
	torus.ring_segments = 10
	rim.mesh = torus
	rim.scale = Vector3(1.0, 0.7, 1.0)
	rim.position.y = 0.04
	rim.material_override = rim_mat
	add_child(rim)

	_liquid_mat = StandardMaterial3D.new()
	var liquid := MeshInstance3D.new()
	liquid.name = "Liquid"
	var disc := CylinderMesh.new()
	disc.top_radius = radius - 0.06
	disc.bottom_radius = radius - 0.06
	disc.height = 0.03
	disc.radial_segments = 40
	liquid.mesh = disc
	liquid.position.y = 0.035
	liquid.material_override = _liquid_mat
	add_child(liquid)

	# Flashlight target (rays hit areas on the PaintableArea layer).
	var hit := Area3D.new()
	hit.name = "PaintTarget"
	hit.collision_layer = 4
	hit.collision_mask = 0
	hit.monitoring = false
	hit.set_meta("ink_owner", self)
	hit.set_meta("hover_owner", self)
	hit.set_meta("hover_kind", "basin")
	var hit_shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = 0.12
	hit_shape.shape = cyl
	hit_shape.position.y = 0.05
	hit.add_child(hit_shape)
	add_child(hit)

	# Dip detector: only the legs zone, and only when you actually step in.
	var dip := Area3D.new()
	dip.name = "Dip"
	dip.collision_layer = 0
	dip.collision_mask = 8 # PlayerZone
	dip.monitorable = false
	var dip_shape := CollisionShape3D.new()
	var dcyl := CylinderShape3D.new()
	dcyl.radius = maxf(0.2, radius - 0.3)
	dcyl.height = 0.5
	dip_shape.shape = dcyl
	dip_shape.position.y = 0.25
	dip.add_child(dip_shape)
	add_child(dip)
	if not Engine.is_editor_hint():
		dip.area_entered.connect(_on_dip_entered)
		dip.area_exited.connect(_on_dip_exited)
	_refresh()


func _refresh() -> void:
	if _liquid_mat == null:
		return
	var rgb := ColorMath.to_rgb(_state)
	_liquid_mat.albedo_color = rgb
	_liquid_mat.roughness = 0.12
	_liquid_mat.metallic_specular = 0.8
	_liquid_mat.emission_enabled = true
	_liquid_mat.emission = rgb
	_liquid_mat.emission_energy_multiplier = 0.25 if _state == Vector3i.ZERO else 0.45


func _on_dip_entered(area: Area3D) -> void:
	if not (area is BodyZoneArea):
		return
	var zone := area as BodyZoneArea
	if not zone.is_player_zone() or zone.zone_name != "Legs":
		return
	_inside[zone.get_owner_peer_id()] = zone.owner_actor
	_dip(zone.owner_actor)


func _on_dip_exited(area: Area3D) -> void:
	if area is BodyZoneArea and (area as BodyZoneArea).zone_name == "Legs":
		_inside.erase((area as BodyZoneArea).get_owner_peer_id())


func _dip(player: Node) -> void:
	if player == null or not is_instance_valid(player) or not player.is_multiplayer_authority():
		return
	if player.has_method("is_alive") and not player.is_alive():
		return
	if player.get_zone_cmy("Legs") == _state:
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.set_player_legs(player.peer_id, _state)
	else:
		player.set_zone_cmy("Legs", _state)
