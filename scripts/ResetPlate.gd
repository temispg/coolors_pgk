@tool
class_name ResetPlate
extends Node3D
## White floor plate with a C / M / Y ring and a ↺ arrow. Stepping on it wipes the
## linked colour lock or paint basin (`target`) back to white. White because white
## is the game's "no ink" colour: never lethal, never a paint colour.

@export var target: NodePath:
	set(value):
		target = value

@export var plate_size: float = 1.3:
	set(value):
		plate_size = maxf(0.6, value)
		_rebuild()

var _ring_mats: Array[StandardMaterial3D] = []
var _plate: Node3D
var _inside: Dictionary = {}
var _flash: float = 0.0


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return
	add_to_group("reset_plates")


func _process(delta: float) -> void:
	if _flash <= 0.0 or Engine.is_editor_hint():
		return
	_flash = maxf(0.0, _flash - delta * 2.5)
	for m in _ring_mats:
		m.emission_energy_multiplier = 0.4 + 2.2 * _flash
	if _plate != null:
		_plate.position.y = -0.015 * _flash


func _rebuild() -> void:
	if not is_node_ready():
		return
	for c in get_children():
		c.free()
	_ring_mats.clear()
	var s := plate_size

	_plate = Node3D.new()
	_plate.name = "Plate"
	add_child(_plate)

	var base := MeshInstance3D.new()
	base.name = "Base"
	var box := BoxMesh.new()
	box.size = Vector3(s, 0.05, s)
	base.mesh = box
	base.position.y = 0.025
	base.material_override = ColorMath.create_cmy_material(ColorMath.WHITE, false)
	_plate.add_child(base)

	# C / M / Y ring: three arcs with small gaps.
	var inks := [UiPalette.CYAN, UiPalette.MAGENTA, UiPalette.YELLOW]
	var r_out := s * 0.42
	var r_in := s * 0.33
	for i in 3:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = inks[i]
		mat.emission_enabled = true
		mat.emission = inks[i]
		mat.emission_energy_multiplier = 0.4
		mat.roughness = 0.5
		_ring_mats.append(mat)
		var a0 := deg_to_rad(-90.0 + i * 120.0 + 6.0)
		var a1 := deg_to_rad(-90.0 + (i + 1) * 120.0 - 6.0)
		var arc := MeshInstance3D.new()
		arc.name = "Ring%d" % i
		arc.mesh = _annulus(r_in, r_out, a0, a1, 18)
		arc.material_override = mat
		arc.position.y = 0.052
		_plate.add_child(arc)

	# ↺ arrow in the middle (ink-dark).
	var ink := StandardMaterial3D.new()
	ink.albedo_color = UiPalette.INK
	ink.roughness = 0.4
	var arrow := MeshInstance3D.new()
	arrow.name = "Arrow"
	arrow.mesh = _reset_arrow(s * 0.2, s * 0.045)
	arrow.material_override = ink
	arrow.position.y = 0.053
	_plate.add_child(arrow)

	var area := Area3D.new()
	area.name = "Trigger"
	area.collision_layer = 0
	area.collision_mask = 8 # PlayerZone
	area.monitorable = false
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(s * 0.9, 0.8, s * 0.9)
	cs.shape = shape
	cs.position.y = 0.4
	area.add_child(cs)
	add_child(area)
	if not Engine.is_editor_hint():
		area.area_entered.connect(_on_area_entered)
		area.area_exited.connect(_on_area_exited)


func _on_area_entered(area: Area3D) -> void:
	if not (area is BodyZoneArea) or not (area as BodyZoneArea).is_player_zone():
		return
	var zone := area as BodyZoneArea
	var pid := zone.get_owner_peer_id()
	var count := int(_inside.get(pid, 0)) + 1
	_inside[pid] = count
	if count != 1:
		return
	_flash = 1.0
	var player := zone.owner_actor
	if player == null or not player.is_multiplayer_authority():
		return
	var node := get_node_or_null(target)
	if node == null or not node.has_method("set_ink_state"):
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null:
		nm.reset_ink_target(node.get_path())
	else:
		node.set_ink_state(Vector3i.ZERO)


func _on_area_exited(area: Area3D) -> void:
	if not (area is BodyZoneArea) or not (area as BodyZoneArea).is_player_zone():
		return
	var pid := (area as BodyZoneArea).get_owner_peer_id()
	var count := int(_inside.get(pid, 0)) - 1
	if count <= 0:
		_inside.erase(pid)
	else:
		_inside[pid] = count


# --- Flat meshes (face +Y) -----------------------------------------------------------

static func _add_up_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Godot front faces are clockwise; make every triangle face +Y.
	var n := (b - a).cross(c - a)
	var verts := [a, b, c] if n.y < 0.0 else [a, c, b]
	for v in verts:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


static func _annulus(r_in: float, r_out: float, a0: float, a1: float, steps: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in steps:
		var t0 := lerpf(a0, a1, float(i) / steps)
		var t1 := lerpf(a0, a1, float(i + 1) / steps)
		var p0 := Vector3(cos(t0) * r_in, 0.0, sin(t0) * r_in)
		var p1 := Vector3(cos(t0) * r_out, 0.0, sin(t0) * r_out)
		var p2 := Vector3(cos(t1) * r_out, 0.0, sin(t1) * r_out)
		var p3 := Vector3(cos(t1) * r_in, 0.0, sin(t1) * r_in)
		_add_up_tri(st, p0, p1, p2)
		_add_up_tri(st, p0, p2, p3)
	return st.commit()


## Counter-clockwise "↺" arrow: a 300° arc with an arrowhead.
static func _reset_arrow(radius: float, width: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a0 := deg_to_rad(-50.0)
	var a1 := deg_to_rad(230.0)
	var steps := 24
	for i in steps:
		var t0 := lerpf(a0, a1, float(i) / steps)
		var t1 := lerpf(a0, a1, float(i + 1) / steps)
		var p0 := Vector3(cos(t0), 0.0, -sin(t0)) * (radius - width * 0.5)
		var p1 := Vector3(cos(t0), 0.0, -sin(t0)) * (radius + width * 0.5)
		var p2 := Vector3(cos(t1), 0.0, -sin(t1)) * (radius + width * 0.5)
		var p3 := Vector3(cos(t1), 0.0, -sin(t1)) * (radius - width * 0.5)
		_add_up_tri(st, p0, p1, p2)
		_add_up_tri(st, p0, p2, p3)
	# Arrowhead at the arc's end, pointing along the direction of travel.
	var tip_a := a1
	var dir := Vector3(-sin(tip_a), 0.0, -cos(tip_a)) # tangent of (cos, -sin)
	var c := Vector3(cos(tip_a), 0.0, -sin(tip_a)) * radius
	var outward := Vector3(cos(tip_a), 0.0, -sin(tip_a))
	_add_up_tri(st, c + outward * width * 1.6, c - outward * width * 1.6, c + dir * width * 2.2)
	return st.commit()
