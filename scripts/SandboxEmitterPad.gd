@tool
class_name SandboxEmitterPad
extends Node3D
## Sandbox-only test emitter pad so a single QA tester can paint their own Head, Torso, Legs,
## or Full Body with a specific CMY value to test Stations C, D, and E without requiring a 2nd player.

@export_enum("Head", "Torso", "Legs", "All") var target_zone: String = "All":
	set(value):
		target_zone = value
		_rebuild()

@export var paint_cmy: Vector3i = Vector3i(0, 0, 3):
	set(value):
		paint_cmy = ColorMath.clamp_cmy(value)
		_rebuild()

@export var pad_title: String = "EMITTER PAD":
	set(value):
		pad_title = value
		_rebuild()

var _mesh: MeshInstance3D
var _area: Area3D
var _shape: CollisionShape3D
var _label: Label3D
var _active_peers: Dictionary = {}


func _ready() -> void:
	_ensure_children()
	_rebuild()
	if Engine.is_editor_hint():
		return
	_area.area_entered.connect(_on_area_entered)
	_area.area_exited.connect(_on_area_exited)


func _ensure_children() -> void:
	_mesh = get_node_or_null("PadMesh") as MeshInstance3D
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "PadMesh"
		add_child(_mesh)

	_area = get_node_or_null("TriggerArea") as Area3D
	if _area == null:
		_area = Area3D.new()
		_area.name = "TriggerArea"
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

	_label = get_node_or_null("PadLabel") as Label3D
	if _label == null:
		_label = Label3D.new()
		_label.name = "PadLabel"
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.pixel_size = 0.0058
		_label.font_size = 32
		_label.modulate = Color(0.08, 0.08, 0.1, 1.0)
		_label.outline_size = 6
		_label.outline_modulate = Color(1, 1, 1, 0.95)
		add_child(_label)


func _rebuild() -> void:
	if not is_node_ready():
		return
	_ensure_children()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.72
	cyl.bottom_radius = 0.78
	cyl.height = 0.1
	_mesh.mesh = cyl
	_mesh.material_override = ColorMath.create_cmy_material(paint_cmy, false)

	var col := CylinderShape3D.new()
	col.radius = 0.68
	col.height = 1.6
	_shape.shape = col
	_shape.position = Vector3(0.0, 0.8, 0.0)

	_label.position = Vector3(0.0, 1.35, 0.0)
	_label.text = "[TEST PAD]\n%s\n%s -> +%s" % [pad_title, target_zone, ColorMath.short_tuple(paint_cmy)]


func _on_area_entered(area: Area3D) -> void:
	if not (area is BodyZoneArea):
		return
	var bz := area as BodyZoneArea
	if not bz.is_player_zone():
		return
	var player: Node = bz.owner_actor
	if player == null or not player.is_multiplayer_authority():
		return
	var pid: int = bz.get_owner_peer_id()
	if _active_peers.has(pid):
		_active_peers[pid] = int(_active_peers[pid]) + 1
		return
	_active_peers[pid] = 1
	_apply_paint_to_player(pid)


func _on_area_exited(area: Area3D) -> void:
	if not (area is BodyZoneArea):
		return
	var bz := area as BodyZoneArea
	if not bz.is_player_zone():
		return
	var pid: int = bz.get_owner_peer_id()
	if _active_peers.has(pid):
		_active_peers[pid] = int(_active_peers[pid]) - 1
		if int(_active_peers[pid]) <= 0:
			_active_peers.erase(pid)


func _apply_paint_to_player(pid: int) -> void:
	var zones: Array[String] = []
	if target_zone == "All":
		zones.append_array(["Head", "Torso", "Legs"])
	else:
		zones.append(target_zone)
	var nm := get_node_or_null("/root/NetworkManager")
	for z in zones:
		if nm != null:
			nm.paint_player_zone(pid, z, paint_cmy)
