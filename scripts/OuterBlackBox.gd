@tool
class_name OuterBlackBox
extends Node3D
## Encloses an entire level inside a 6-sided pitch-black lethal bounding box
## so players who phase out of the level immediately hit black and die.
##
## Visuals use a single inward-facing unshaded pitch-black shell (flip_faces = true,
## cast_shadow = OFF) so:
##   1) Inside the level, every outer boundary appears pure pitch-black.
##   2) DirectionalLight3D shines cleanly into the chamber without roof occlusion.
##   3) In the Godot 3D editor, cameras outside the box can inspect the level cleanly.

@export var box_size: Vector3 = Vector3(64.0, 28.0, 64.0):
	set(value):
		box_size = Vector3(maxf(8.0, value.x), maxf(8.0, value.y), maxf(8.0, value.z))
		_rebuild_box()

@export var wall_thickness: float = 2.0:
	set(value):
		wall_thickness = maxf(0.5, value)
		_rebuild_box()

const BLACK_KILL_ZONE_SCENE := preload("res://scenes/prefabs/BlackKillZone.tscn")


func _ready() -> void:
	_rebuild_box()


func _rebuild_box() -> void:
	if not is_node_ready():
		return
	for child in get_children():
		child.queue_free()

	var hx := box_size.x * 0.5
	var hy := box_size.y * 0.5
	var hz := box_size.z * 0.5
	var t := wall_thickness

	# 6-sided lethal Area3D kill-box enclosure (meshes disabled because VisualShell handles pitch-black interior)
	var panels := [
		{"name": "Floor", "pos": Vector3(0.0, -hy - t * 0.5, 0.0), "size": Vector3(box_size.x + t * 2.0, t, box_size.z + t * 2.0)},
		{"name": "Ceiling", "pos": Vector3(0.0, hy + t * 0.5, 0.0), "size": Vector3(box_size.x + t * 2.0, t, box_size.z + t * 2.0)},
		{"name": "NorthWall", "pos": Vector3(0.0, 0.0, -hz - t * 0.5), "size": Vector3(box_size.x + t * 2.0, box_size.y, t)},
		{"name": "SouthWall", "pos": Vector3(0.0, 0.0, hz + t * 0.5), "size": Vector3(box_size.x + t * 2.0, box_size.y, t)},
		{"name": "WestWall", "pos": Vector3(-hx - t * 0.5, 0.0, 0.0), "size": Vector3(t, box_size.y, box_size.z)},
		{"name": "EastWall", "pos": Vector3(hx + t * 0.5, 0.0, 0.0), "size": Vector3(t, box_size.y, box_size.z)},
	]

	for panel in panels:
		var kz: BlackKillZone = BLACK_KILL_ZONE_SCENE.instantiate()
		kz.name = panel["name"]
		kz.position = panel["pos"]
		kz.zone_size = panel["size"]
		kz.show_mesh = false
		kz.kill_reason = "Outer Black Boundary"
		add_child(kz)

	# Inward-facing pure pitch-black visual shell
	var shell := MeshInstance3D.new()
	shell.name = "VisualShell"
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = box_size
	box.flip_faces = true
	shell.mesh = box
	var mat := ColorMath.create_cmy_material(ColorMath.BLACK, false)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	shell.material_override = mat
	add_child(shell)
