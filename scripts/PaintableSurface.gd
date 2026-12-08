@tool
class_name PaintableSurface
extends Node3D
## Freeform paintable white surface supporting unlimited smooth circular brush strokes,
## analytical SDF anti-aliased CMY rendering with automatic bake-down compaction,
## live spotlight projection, dynamic Geometry2D hole-carving StaticBody3D collision,
## and per-zone shape lethality checks.

const PAINT_SHADER := preload("res://shaders/paintable_surface.gdshader")

const MAX_STROKES: int = 256
const MAX_SEGMENTS: int = 2048
const BAKED_TEX_SIZE: int = 512
const CIRCLE_SEGMENTS: int = 20
const MAX_HOLE_SPLIT_DEPTH: int = 7
const COALESCE_MAX_DEVIATION: float = 0.03
const COALESCE_MAX_LEN: float = 3.0

@export var surface_size: Vector3 = Vector3(4.0, 3.0, 0.4):
	set(value):
		surface_size = Vector3(maxf(0.1, value.x), maxf(0.1, value.y), maxf(0.1, value.z))
		_rebuild_base_geometry()

@export var is_paintable: bool = true
@export var show_cmy_label: bool = false:
	set(value):
		show_cmy_label = value
		_update_label()

@export var label_offset: Vector3 = Vector3(0.0, 0.0, 0.25):
	set(value):
		label_offset = value
		_update_label()

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var static_body: StaticBody3D = $StaticBody3D
@onready var static_collision: CollisionShape3D = $StaticBody3D/StaticCollision
@onready var color_area: Area3D = $ColorArea
@onready var area_collision: CollisionShape3D = $ColorArea/AreaCollision
@onready var color_label: Label3D = $ColorLabel

var _shader_mat: ShaderMaterial
var _strokes_img: Image
var _strokes_tex: ImageTexture
var _segments_img: Image
var _segments_tex: ImageTexture

## Baked fallback canvas for unlimited strokes past MAX_STROKES / MAX_SEGMENTS.
var _has_baked_canvas: bool = false
var _baked_img: Image
var _baked_tex: ImageTexture
var _empty_baked_tex: ImageTexture
var _total_strokes_applied: int = 0

## Active analytical stroke dicts:
## { "id": int, "cmy": Vector3i, "seg_start": int, "seg_count": int,
##   "segments": Array[Dictionary {a, b, ra, rb}], "last_pt": Vector2, "last_r": float,
##   "bounds": Rect2 }
var _strokes: Array[Dictionary] = []
var _stroke_id_to_index: Dictionary = {}
var _total_segments: int = 0

## Hole-free CCW 2D polygons representing the remaining UNPAINTED SOLID WHITE area.
var _solid_regions: Array[PackedVector2Array] = []
var _overlapping_zones: Array[BodyZoneArea] = []
var _collision_dirty: bool = false


func _ready() -> void:
	_init_shader_resources()
	_rebuild_base_geometry()

	if Engine.is_editor_hint():
		return

	add_to_group("paintable_surfaces")
	color_area.area_entered.connect(_on_color_area_entered)
	color_area.area_exited.connect(_on_color_area_exited)

	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.full_level_reset_requested.connect(_on_full_level_reset)


func _init_shader_resources() -> void:
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = PAINT_SHADER

	_strokes_img = Image.create(MAX_STROKES, 3, false, Image.FORMAT_RGBAF)
	_strokes_img.fill(Color(0, 0, 0, 0))
	_strokes_tex = ImageTexture.create_from_image(_strokes_img)

	_segments_img = Image.create(MAX_SEGMENTS, 2, false, Image.FORMAT_RGBAF)
	_segments_img.fill(Color(0, 0, 0, 0))
	_segments_tex = ImageTexture.create_from_image(_segments_img)

	var empty_img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	empty_img.fill(Color(0, 0, 0, 0))
	_empty_baked_tex = ImageTexture.create_from_image(empty_img)

	_shader_mat.set_shader_parameter("strokes_tex", _strokes_tex)
	_shader_mat.set_shader_parameter("segments_tex", _segments_tex)
	_shader_mat.set_shader_parameter("baked_cmy_tex", _empty_baked_tex)
	_shader_mat.set_shader_parameter("has_baked", 0)
	_shader_mat.set_shader_parameter("stroke_count", 0)
	_shader_mat.set_shader_parameter("spot0_active", 0)
	_shader_mat.set_shader_parameter("spot1_active", 0)


func is_floor_mode() -> bool:
	return surface_size.y < surface_size.z and surface_size.y < surface_size.x


func get_face_size_2d() -> Vector2:
	if is_floor_mode():
		return Vector2(surface_size.x, surface_size.z)
	return Vector2(surface_size.x, surface_size.y)


func get_thickness() -> float:
	return surface_size.y if is_floor_mode() else surface_size.z


func world_to_surface_2d(world_pos: Vector3) -> Vector2:
	return local_to_surface_2d(to_local(world_pos))


func local_to_surface_2d(local_pos: Vector3) -> Vector2:
	if is_floor_mode():
		return Vector2(local_pos.x, local_pos.z)
	return Vector2(local_pos.x, local_pos.y)


func local_depth(local_pos: Vector3) -> float:
	return local_pos.y if is_floor_mode() else local_pos.z


func surface_2d_to_local(p: Vector2, depth: float) -> Vector3:
	if is_floor_mode():
		return Vector3(p.x, depth, p.y)
	return Vector3(p.x, p.y, depth)


func _make_full_face_rect_poly() -> PackedVector2Array:
	var half := get_face_size_2d() * 0.5
	var rect := PackedVector2Array([
		Vector2(-half.x, -half.y),
		Vector2(half.x, -half.y),
		Vector2(half.x, half.y),
		Vector2(-half.x, half.y),
	])
	if Geometry2D.is_polygon_clockwise(rect):
		rect.reverse()
	return rect


func _rebuild_base_geometry() -> void:
	if not is_node_ready():
		return
	if _shader_mat == null:
		_init_shader_resources()

	var box_mesh := BoxMesh.new()
	box_mesh.size = surface_size
	mesh_instance.mesh = box_mesh
	mesh_instance.material_override = _shader_mat
	_shader_mat.set_shader_parameter("face_mode", 1 if is_floor_mode() else 0)
	_shader_mat.set_shader_parameter("face_size", get_face_size_2d())

	var area_shape := BoxShape3D.new()
	area_shape.size = surface_size
	area_collision.shape = area_shape
	color_area.monitorable = true

	if not has_strokes():
		_reset_solid_regions_to_full()
		_restore_full_box_collider(true)
		color_area.monitoring = false
	else:
		_rebuild_collision_from_solid_regions(true)

	_update_label()


func _reset_solid_regions_to_full() -> void:
	_solid_regions = [_make_full_face_rect_poly()]


func _restore_full_box_collider(immediate: bool) -> void:
	var box_shape := BoxShape3D.new()
	box_shape.size = surface_size
	if immediate or Engine.is_editor_hint():
		static_collision.shape = box_shape
		static_collision.disabled = false
	else:
		static_collision.set_deferred("shape", box_shape)
		static_collision.set_deferred("disabled", false)


# ==============================================================================
# Live Spotlight Preview on Surface Shader
# ==============================================================================

func set_spotlight_preview(slot: int, active: bool, pos_2d: Vector2 = Vector2.ZERO, radius: float = 0.9, cmy: Vector3i = ColorMath.CYAN, firing: bool = false) -> void:
	if _shader_mat == null:
		return
	var prefix := "spot0_" if slot == 0 else "spot1_"
	_shader_mat.set_shader_parameter(prefix + "active", 1 if active else 0)
	if active:
		_shader_mat.set_shader_parameter(prefix + "pos", pos_2d)
		_shader_mat.set_shader_parameter(prefix + "radius", radius)
		_shader_mat.set_shader_parameter(prefix + "cmy", Vector3(cmy.x, cmy.y, cmy.z))
		_shader_mat.set_shader_parameter(prefix + "firing", 1.0 if firing else 0.0)


func clear_spotlight_preview(slot: int) -> void:
	set_spotlight_preview(slot, false)


# ==============================================================================
# Freeform Continuous Stroke Painting API (Unlimited Capacity)
# ==============================================================================

func has_strokes() -> bool:
	return _has_baked_canvas or not _strokes.is_empty()


func get_stroke_count() -> int:
	return _total_strokes_applied


func get_active_segment_count() -> int:
	return _total_segments


func get_solid_region_count() -> int:
	return _solid_regions.size()


func begin_stroke(stroke_id: int, point_2d: Vector2, radius: float, incoming_cmy: Vector3i) -> bool:
	if not is_paintable:
		return false
	var clamped_cmy := ColorMath.clamp_cmy(incoming_cmy)
	if ColorMath.is_white(clamped_cmy):
		return false

	# Automatically bake oldest strokes into the fallback canvas if buffer nears full
	# so painting NEVER stops or locks up regardless of how many strokes are drawn!
	if _strokes.size() >= MAX_STROKES or _total_segments >= MAX_SEGMENTS:
		_compact_oldest_strokes(-1)

	var r := clampf(radius, 0.15, 2.5)
	var stroke_idx := _strokes.size()
	var seg_idx := _total_segments
	var seg := {"a": point_2d, "b": point_2d, "ra": r, "rb": r}
	var bounds := Rect2(point_2d - Vector2(r, r), Vector2(r * 2.0, r * 2.0))

	var stroke := {
		"id": stroke_id,
		"cmy": clamped_cmy,
		"seg_start": seg_idx,
		"seg_count": 1,
		"segments": [seg],
		"last_pt": point_2d,
		"last_r": r,
		"bounds": bounds,
	}
	_strokes.append(stroke)
	_stroke_id_to_index[stroke_id] = stroke_idx
	_total_segments += 1
	_total_strokes_applied += 1

	_write_segment_to_gpu(seg_idx, point_2d, point_2d, r, r)
	_write_stroke_to_gpu(stroke_idx, stroke)
	_upload_gpu_textures()

	_carve_capsule_from_solid(point_2d, point_2d, r, r)
	_enable_painted_state()
	_update_label()
	return true


func extend_stroke(stroke_id: int, point_2d: Vector2, radius: float) -> bool:
	if not is_paintable:
		return false
	if not _stroke_id_to_index.has(stroke_id):
		return false

	var stroke_idx: int = int(_stroke_id_to_index[stroke_id])
	var stroke: Dictionary = _strokes[stroke_idx]
	var prev_pt: Vector2 = stroke["last_pt"]
	var prev_r: float = float(stroke["last_r"])
	var r := clampf(radius, 0.15, 2.5)

	# Ignore microscopic jitter so polylines stay smooth and lightweight
	if prev_pt.distance_squared_to(point_2d) < 0.008 and absf(prev_r - r) < 0.03:
		return false

	# Try collinear coalescing with the stroke's last segment to keep segment counts tiny!
	var segs: Array = stroke["segments"]
	if not segs.is_empty():
		var last_seg: Dictionary = segs[segs.size() - 1]
		if _can_coalesce_segment(last_seg, point_2d, r):
			last_seg["b"] = point_2d
			last_seg["rb"] = r
			stroke["last_pt"] = point_2d
			stroke["last_r"] = r
			stroke["bounds"] = (stroke["bounds"] as Rect2).merge(_capsule_bounds(prev_pt, point_2d, prev_r, r))
			var gpu_idx: int = int(stroke["seg_start"]) + segs.size() - 1
			_write_segment_to_gpu(gpu_idx, last_seg["a"], last_seg["b"], last_seg["ra"], last_seg["rb"])
			_write_stroke_to_gpu(stroke_idx, stroke)
			_upload_gpu_textures()
			_carve_capsule_from_solid(prev_pt, point_2d, prev_r, r)
			_enable_painted_state()
			return true

	# Compact oldest strokes if segment buffer is full
	if _total_segments >= MAX_SEGMENTS:
		_compact_oldest_strokes(stroke_id)
		if not _stroke_id_to_index.has(stroke_id):
			return false
		stroke_idx = int(_stroke_id_to_index[stroke_id])
		stroke = _strokes[stroke_idx]
		# If this single stroke alone filled the whole segment buffer, bake its older segments too
		if _total_segments >= MAX_SEGMENTS:
			_bake_oldest_segments_of_stroke(stroke_idx)

	var expected_next: int = int(stroke["seg_start"]) + int(stroke["seg_count"])
	if expected_next != _total_segments:
		_repack_all_segments_with_insertion(stroke_idx, prev_pt, point_2d, prev_r, r)
	else:
		var seg_idx := _total_segments
		var seg := {"a": prev_pt, "b": point_2d, "ra": prev_r, "rb": r}
		(stroke["segments"] as Array).append(seg)
		stroke["seg_count"] = int(stroke["seg_count"]) + 1
		stroke["last_pt"] = point_2d
		stroke["last_r"] = r
		stroke["bounds"] = (stroke["bounds"] as Rect2).merge(_capsule_bounds(prev_pt, point_2d, prev_r, r))
		_total_segments += 1

		_write_segment_to_gpu(seg_idx, prev_pt, point_2d, prev_r, r)
		_write_stroke_to_gpu(stroke_idx, stroke)
		_upload_gpu_textures()

	_carve_capsule_from_solid(prev_pt, point_2d, prev_r, r)
	_enable_painted_state()
	return true


func _can_coalesce_segment(seg: Dictionary, next_pt: Vector2, next_r: float) -> bool:
	var a: Vector2 = seg["a"]
	var b: Vector2 = seg["b"]
	var ra: float = float(seg["ra"])
	var rb: float = float(seg["rb"])
	if absf(ra - next_r) > 0.045 or absf(rb - next_r) > 0.045:
		return false
	if a.distance_to(next_pt) > COALESCE_MAX_LEN:
		return false
	# First drag point expanding a single-point circle into its initial line segment
	if a.distance_squared_to(b) < 0.0004:
		return true
	# Must continue forward along the same direction without sharp kink
	var ab := b - a
	var bc := next_pt - b
	if ab.dot(bc) <= 0.0:
		return false
	var ac := next_pt - a
	var ac_len := ac.length()
	if ac_len < 0.001:
		return false
	# Perpendicular distance from intermediate point b to straight line a->next_pt
	var perp := absf(ac.cross(ab)) / ac_len
	return perp <= COALESCE_MAX_DEVIATION


func _repack_all_segments_with_insertion(target_stroke_idx: int, a: Vector2, b: Vector2, ra: float, rb: float) -> void:
	var target_stroke: Dictionary = _strokes[target_stroke_idx]
	var new_seg := {"a": a, "b": b, "ra": ra, "rb": rb}
	(target_stroke["segments"] as Array).append(new_seg)
	target_stroke["last_pt"] = b
	target_stroke["last_r"] = rb
	target_stroke["bounds"] = (target_stroke["bounds"] as Rect2).merge(_capsule_bounds(a, b, ra, rb))
	_repack_gpu_buffers()


func _repack_gpu_buffers() -> void:
	_stroke_id_to_index.clear()
	var cursor := 0
	for s_idx in range(_strokes.size()):
		var s: Dictionary = _strokes[s_idx]
		_stroke_id_to_index[int(s["id"])] = s_idx
		var segs: Array = s["segments"]
		s["seg_start"] = cursor
		s["seg_count"] = segs.size()
		for seg in segs:
			if cursor >= MAX_SEGMENTS:
				break
			_write_segment_to_gpu(cursor, seg["a"], seg["b"], seg["ra"], seg["rb"])
			cursor += 1
		_write_stroke_to_gpu(s_idx, s)
	_total_segments = cursor
	_upload_gpu_textures()


# ==============================================================================
# Automatic Bake-Down Compaction (Guarantees Unlimited Strokes Forever)
# ==============================================================================

func _ensure_baked_canvas() -> void:
	if _baked_img == null:
		_baked_img = Image.create(BAKED_TEX_SIZE, BAKED_TEX_SIZE, false, Image.FORMAT_RGBA8)
		_baked_img.fill(Color(0, 0, 0, 0))
		_baked_tex = ImageTexture.create_from_image(_baked_img)
	_has_baked_canvas = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("baked_cmy_tex", _baked_tex)
		_shader_mat.set_shader_parameter("has_baked", 1)


func _compact_oldest_strokes(keep_stroke_id: int) -> void:
	if _strokes.is_empty():
		return
	_ensure_baked_canvas()

	@warning_ignore("integer_division")
	var target_bake_count := maxi(1, _strokes.size() / 2)
	var kept: Array[Dictionary] = []
	var baked_count := 0

	for s in _strokes:
		if baked_count < target_bake_count and int(s["id"]) != keep_stroke_id:
			_rasterize_stroke_to_baked(s)
			baked_count += 1
		else:
			kept.append(s)

	_strokes = kept
	_baked_tex.update(_baked_img)
	_repack_gpu_buffers()


func _bake_oldest_segments_of_stroke(stroke_idx: int) -> void:
	_ensure_baked_canvas()
	var s: Dictionary = _strokes[stroke_idx]
	var segs: Array = s["segments"]
	if segs.size() <= 4:
		return
	@warning_ignore("integer_division")
	var split := segs.size() / 2
	var old_slice := segs.slice(0, split)
	var new_slice := segs.slice(split)
	var temp_stroke := {"cmy": s["cmy"], "segments": old_slice}
	_rasterize_stroke_to_baked(temp_stroke)
	_baked_tex.update(_baked_img)

	s["segments"] = new_slice
	var new_bounds := Rect2()
	var first := true
	for seg in new_slice:
		var r := _capsule_bounds(seg["a"], seg["b"], seg["ra"], seg["rb"])
		new_bounds = r if first else new_bounds.merge(r)
		first = false
	s["bounds"] = new_bounds
	_repack_gpu_buffers()


func _rasterize_stroke_to_baked(stroke: Dictionary) -> void:
	var cmy: Vector3i = stroke["cmy"]
	var fc := float(cmy.x) / 3.0
	var fm := float(cmy.y) / 3.0
	var fy := float(cmy.z) / 3.0
	var face := get_face_size_2d()
	var half := face * 0.5
	var w := float(BAKED_TEX_SIZE)
	var h := float(BAKED_TEX_SIZE)

	for seg in stroke["segments"]:
		var a: Vector2 = seg["a"]
		var b: Vector2 = seg["b"]
		var ra: float = float(seg["ra"])
		var rb: float = float(seg["rb"])
		var rect := _capsule_bounds(a, b, ra, rb)

		var x0 := clampi(int(floor(((rect.position.x + half.x) / face.x) * w)) - 1, 0, BAKED_TEX_SIZE - 1)
		var x1 := clampi(int(ceil(((rect.end.x + half.x) / face.x) * w)) + 1, 0, BAKED_TEX_SIZE - 1)
		var y0 := clampi(int(floor(((rect.position.y + half.y) / face.y) * h)) - 1, 0, BAKED_TEX_SIZE - 1)
		var y1 := clampi(int(ceil(((rect.end.y + half.y) / face.y) * h)) + 1, 0, BAKED_TEX_SIZE - 1)

		var ba := b - a
		var denom := ba.length_squared()
		for py in range(y0, y1 + 1):
			var sy := ((float(py) + 0.5) / h) * face.y - half.y
			for px in range(x0, x1 + 1):
				var sx := ((float(px) + 0.5) / w) * face.x - half.x
				var pa := Vector2(sx, sy) - a
				var t := clampf(pa.dot(ba) / denom, 0.0, 1.0) if denom > 1e-6 else 0.0
				var r := lerpf(ra, rb, t)
				if (pa - ba * t).length_squared() <= r * r:
					var cur := _baked_img.get_pixel(px, py)
					_baked_img.set_pixel(px, py, Color(maxf(cur.r, fc), maxf(cur.g, fm), maxf(cur.b, fy), 1.0))


func _sample_baked_cmy_at_2d(p: Vector2) -> Vector3i:
	if not _has_baked_canvas or _baked_img == null:
		return ColorMath.WHITE
	var face := get_face_size_2d()
	var uv := (p / face) + Vector2(0.5, 0.5)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return ColorMath.WHITE
	var px := clampi(int(uv.x * float(BAKED_TEX_SIZE)), 0, BAKED_TEX_SIZE - 1)
	var py := clampi(int(uv.y * float(BAKED_TEX_SIZE)), 0, BAKED_TEX_SIZE - 1)
	var col := _baked_img.get_pixel(px, py)
	if col.a < 0.5:
		return ColorMath.WHITE
	return Vector3i(roundi(col.r * 3.0), roundi(col.g * 3.0), roundi(col.b * 3.0))


## Compact serialization for late-joining LAN clients (includes baked canvas if compacted).
func export_strokes_data() -> Dictionary:
	var stroke_list: Array = []
	for s in _strokes:
		var seg_list: Array = []
		for seg in s["segments"]:
			seg_list.append([seg["a"], seg["b"], seg["ra"], seg["rb"]])
		stroke_list.append({
			"id": s["id"],
			"cmy": s["cmy"],
			"segments": seg_list,
		})
	var baked_png := PackedByteArray()
	if _has_baked_canvas and _baked_img != null:
		baked_png = _baked_img.save_png_to_buffer()
	return {
		"strokes": stroke_list,
		"baked_png": baked_png,
		"solid_regions": _solid_regions,
		"total_count": _total_strokes_applied,
	}


func import_strokes_data(data: Variant) -> void:
	reset_to_white()
	if data is Array:
		# Legacy array format fallback
		_import_stroke_list(data as Array)
		return
	if not (data is Dictionary):
		return
	var dict := data as Dictionary
	var baked_png: PackedByteArray = dict.get("baked_png", PackedByteArray())
	if not baked_png.is_empty():
		var img := Image.new()
		if img.load_png_from_buffer(baked_png) == OK:
			_baked_img = img
			_baked_tex = ImageTexture.create_from_image(_baked_img)
			_has_baked_canvas = true
			if _shader_mat != null:
				_shader_mat.set_shader_parameter("baked_cmy_tex", _baked_tex)
				_shader_mat.set_shader_parameter("has_baked", 1)

	var saved_regions: Array = dict.get("solid_regions", [])
	if _has_baked_canvas:
		_solid_regions.clear()
		for r in saved_regions:
			_solid_regions.append(r)
		_collision_dirty = true

	_import_stroke_list(dict.get("strokes", []))
	_total_strokes_applied = maxi(_total_strokes_applied, int(dict.get("total_count", _strokes.size())))
	if has_strokes():
		_enable_painted_state()
		_update_label()


func _import_stroke_list(list: Array) -> void:
	for entry in list:
		var sid: int = int(entry["id"])
		var cmy: Vector3i = entry["cmy"]
		var segs: Array = entry["segments"]
		if segs.is_empty():
			continue
		var first: Array = segs[0]
		begin_stroke(sid, first[0], float(first[2]), cmy)
		if (first[0] as Vector2).distance_squared_to(first[1]) > 0.0001:
			extend_stroke(sid, first[1], float(first[3]))
		for i in range(1, segs.size()):
			var seg: Array = segs[i]
			extend_stroke(sid, seg[1], float(seg[3]))


## Convenience helper for stamping a single full-surface wash (useful in tests).
func paint_entire_surface(incoming_cmy: Vector3i) -> void:
	var diag := get_face_size_2d().length() * 0.65 + 0.5
	begin_stroke(randi(), Vector2.ZERO, minf(diag, 2.5), incoming_cmy)


func reset_to_white() -> void:
	_strokes.clear()
	_stroke_id_to_index.clear()
	_total_segments = 0
	_total_strokes_applied = 0
	_has_baked_canvas = false
	if _baked_img != null:
		_baked_img.fill(Color(0, 0, 0, 0))
	_overlapping_zones.clear()
	_collision_dirty = false

	_reset_solid_regions_to_full()

	if is_node_ready():
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("stroke_count", 0)
			_shader_mat.set_shader_parameter("has_baked", 0)
			if _empty_baked_tex != null:
				_shader_mat.set_shader_parameter("baked_cmy_tex", _empty_baked_tex)
		_restore_full_box_collider(false)
		color_area.set_deferred("monitoring", false)
		_update_label()


func _enable_painted_state() -> void:
	if not is_node_ready():
		return
	color_area.monitorable = true
	if not color_area.monitoring:
		color_area.set_deferred("monitoring", true)
	if _collision_dirty:
		_rebuild_collision_from_solid_regions(false)
		_collision_dirty = false
	_evaluate_overlapping_zones()


# ==============================================================================
# Analytical CMY Sampling (1:1 Mathematical Parity with Fragment Shader)
# ==============================================================================

func sample_cmy_at_world(world_pos: Vector3) -> Vector3i:
	return sample_cmy_at_2d(world_to_surface_2d(world_pos))


func sample_cmy_at_2d(p: Vector2) -> Vector3i:
	var result := _sample_baked_cmy_at_2d(p) if _has_baked_canvas else ColorMath.WHITE
	if result == ColorMath.BLACK or _strokes.is_empty():
		return result
	for stroke in _strokes:
		var bounds: Rect2 = stroke["bounds"]
		if not bounds.has_point(p):
			continue
		if _point_in_stroke(p, stroke):
			result = ColorMath.mix(result, stroke["cmy"])
			if result == ColorMath.BLACK:
				return ColorMath.BLACK
	return result


func _point_in_stroke(p: Vector2, stroke: Dictionary) -> bool:
	var segs: Array = stroke["segments"]
	for seg in segs:
		var a: Vector2 = seg["a"]
		var b: Vector2 = seg["b"]
		var ra: float = float(seg["ra"])
		var rb: float = float(seg["rb"])
		var pa := p - a
		var ba := b - a
		var denom := ba.length_squared()
		var h := clampf(pa.dot(ba) / denom, 0.0, 1.0) if denom > 1e-6 else 0.0
		var r := lerpf(ra, rb, h)
		if (pa - ba * h).length_squared() <= r * r:
			return true
	return false


func _capsule_bounds(a: Vector2, b: Vector2, ra: float, rb: float) -> Rect2:
	var min_x := minf(a.x - ra, b.x - rb)
	var min_y := minf(a.y - ra, b.y - rb)
	var max_x := maxf(a.x + ra, b.x + rb)
	var max_y := maxf(a.y + ra, b.y + rb)
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))


# ==============================================================================
# GPU Shader Data Texture Sync
# ==============================================================================

func _write_segment_to_gpu(seg_idx: int, a: Vector2, b: Vector2, ra: float, rb: float) -> void:
	if _segments_img == null or seg_idx < 0 or seg_idx >= MAX_SEGMENTS:
		return
	_segments_img.set_pixel(seg_idx, 0, Color(a.x, a.y, b.x, b.y))
	_segments_img.set_pixel(seg_idx, 1, Color(ra, rb, 0.0, 0.0))


func _write_stroke_to_gpu(stroke_idx: int, stroke: Dictionary) -> void:
	if _strokes_img == null or stroke_idx < 0 or stroke_idx >= MAX_STROKES:
		return
	var cmy: Vector3i = stroke["cmy"]
	var bounds: Rect2 = stroke["bounds"]
	_strokes_img.set_pixel(stroke_idx, 0, Color(float(cmy.x), float(cmy.y), float(cmy.z), float(stroke["seg_start"])))
	_strokes_img.set_pixel(stroke_idx, 1, Color(bounds.position.x, bounds.position.y, bounds.end.x, bounds.end.y))
	_strokes_img.set_pixel(stroke_idx, 2, Color(float(stroke["seg_count"]), 0.0, 0.0, 0.0))


func _upload_gpu_textures() -> void:
	if _strokes_tex != null and _strokes_img != null:
		_strokes_tex.update(_strokes_img)
	if _segments_tex != null and _segments_img != null:
		_segments_tex.update(_segments_img)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("stroke_count", _strokes.size())


# ==============================================================================
# Dynamic Exact 2D Polygon Carving -> Extruded 3D ConcavePolygonShape3D
# ==============================================================================

func _carve_capsule_from_solid(a: Vector2, b: Vector2, ra: float, rb: float) -> void:
	if _solid_regions.is_empty():
		return
	var clip_poly := _make_capsule_polygon(a, b, ra, rb)
	if clip_poly.size() < 3:
		return
	var clip_bounds := _poly_bounds(clip_poly)

	var next_regions: Array[PackedVector2Array] = []
	for subj in _solid_regions:
		if not _poly_bounds(subj).intersects(clip_bounds):
			next_regions.append(subj)
			continue
		var pieces := _subtract_polygon_hole_free(subj, clip_poly, 0)
		for p in pieces:
			next_regions.append(p)

	_solid_regions = next_regions
	_collision_dirty = true


func _make_capsule_polygon(a: Vector2, b: Vector2, ra: float, rb: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if a.distance_squared_to(b) < 0.0004:
		var r := maxf(ra, rb)
		for i in range(CIRCLE_SEGMENTS):
			var ang := TAU * float(i) / float(CIRCLE_SEGMENTS)
			pts.append(a + Vector2(cos(ang), sin(ang)) * r)
		if Geometry2D.is_polygon_clockwise(pts):
			pts.reverse()
		return pts

	var per_end := 14
	for i in range(per_end):
		var ang := TAU * float(i) / float(per_end)
		var dir := Vector2(cos(ang), sin(ang))
		pts.append(a + dir * ra)
		pts.append(b + dir * rb)

	var hull := Geometry2D.convex_hull(pts)
	if hull.size() > 1 and hull[hull.size() - 1].is_equal_approx(hull[0]):
		hull.remove_at(hull.size() - 1)
	if Geometry2D.is_polygon_clockwise(hull):
		hull.reverse()
	return hull


func _subtract_polygon_hole_free(subj: PackedVector2Array, clip_poly: PackedVector2Array, depth: int) -> Array[PackedVector2Array]:
	var clipped := Geometry2D.clip_polygons(subj, clip_poly)
	var outers: Array[PackedVector2Array] = []
	var holes: Array[PackedVector2Array] = []

	for poly in clipped:
		var clean := _clean_polygon(poly)
		if clean.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(clean):
			holes.append(clean)
		else:
			outers.append(clean)

	if holes.is_empty() or depth >= MAX_HOLE_SPLIT_DEPTH:
		return outers

	var hb := _poly_bounds(holes[0])
	var sb := _poly_bounds(subj)
	var pad := 1.0
	var rect_a: PackedVector2Array
	var rect_b: PackedVector2Array

	if depth % 2 == 0:
		var split_x := hb.position.x + hb.size.x * 0.5
		rect_a = _make_rect_poly(sb.position.x - pad, sb.position.y - pad, split_x, sb.end.y + pad)
		rect_b = _make_rect_poly(split_x, sb.position.y - pad, sb.end.x + pad, sb.end.y + pad)
	else:
		var split_y := hb.position.y + hb.size.y * 0.5
		rect_a = _make_rect_poly(sb.position.x - pad, sb.position.y - pad, sb.end.x + pad, split_y)
		rect_b = _make_rect_poly(sb.position.x - pad, split_y, sb.end.x + pad, sb.end.y + pad)

	var result: Array[PackedVector2Array] = []
	for half_rect in [rect_a, rect_b]:
		var sub_halves := Geometry2D.intersect_polygons(subj, half_rect)
		for sh in sub_halves:
			var clean_sh := _clean_polygon(sh)
			if clean_sh.size() < 3 or Geometry2D.is_polygon_clockwise(clean_sh):
				continue
			var resolved := _subtract_polygon_hole_free(clean_sh, clip_poly, depth + 1)
			for r in resolved:
				result.append(r)

	return result


func _make_rect_poly(min_x: float, min_y: float, max_x: float, max_y: float) -> PackedVector2Array:
	var r := PackedVector2Array([
		Vector2(min_x, min_y),
		Vector2(max_x, min_y),
		Vector2(max_x, max_y),
		Vector2(min_x, max_y),
	])
	if Geometry2D.is_polygon_clockwise(r):
		r.reverse()
	return r


func _clean_polygon(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	if n < 3:
		return out
	for i in range(n):
		var pt := poly[i]
		if out.is_empty() or pt.distance_squared_to(out[out.size() - 1]) > 0.000004:
			out.append(pt)
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 0.000004:
		out.remove_at(out.size() - 1)
	if out.size() < 3 or absf(_polygon_signed_area(out)) < 0.002:
		return PackedVector2Array()
	return out


func _polygon_signed_area(poly: PackedVector2Array) -> float:
	var area := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		area += (a.x * b.y - b.x * a.y)
	return area * 0.5


func _poly_bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var min_p := poly[0]
	var max_p := poly[0]
	for i in range(1, poly.size()):
		var p := poly[i]
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	return Rect2(min_p, max_p - min_p)


func _rebuild_collision_from_solid_regions(immediate: bool) -> void:
	if not is_node_ready():
		return
	if _solid_regions.is_empty():
		if immediate or Engine.is_editor_hint():
			static_collision.disabled = true
		else:
			static_collision.set_deferred("disabled", true)
		return

	var faces := PackedVector3Array()
	var half_t := get_thickness() * 0.5

	for poly in _solid_regions:
		var indices := Geometry2D.triangulate_polygon(poly)
		if indices.size() < 3:
			continue
		for i in range(0, indices.size(), 3):
			var p0 := poly[indices[i]]
			var p1 := poly[indices[i + 1]]
			var p2 := poly[indices[i + 2]]

			faces.append(surface_2d_to_local(p0, half_t))
			faces.append(surface_2d_to_local(p1, half_t))
			faces.append(surface_2d_to_local(p2, half_t))

			faces.append(surface_2d_to_local(p0, -half_t))
			faces.append(surface_2d_to_local(p2, -half_t))
			faces.append(surface_2d_to_local(p1, -half_t))

		var n := poly.size()
		for i in range(n):
			var a := poly[i]
			var b := poly[(i + 1) % n]
			var fa := surface_2d_to_local(a, half_t)
			var fb := surface_2d_to_local(b, half_t)
			var ba := surface_2d_to_local(a, -half_t)
			var bb := surface_2d_to_local(b, -half_t)

			faces.append(fa)
			faces.append(ba)
			faces.append(bb)

			faces.append(fa)
			faces.append(bb)
			faces.append(fb)

	if faces.is_empty():
		if immediate or Engine.is_editor_hint():
			static_collision.disabled = true
		else:
			static_collision.set_deferred("disabled", true)
		return

	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(faces)
	if immediate or Engine.is_editor_hint():
		static_collision.shape = concave
		static_collision.disabled = false
	else:
		static_collision.set_deferred("shape", concave)
		static_collision.set_deferred("disabled", false)


# ==============================================================================
# Per-Zone Shape Pass-Through & Lethality Detection
# ==============================================================================

func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not has_strokes() or not color_area.monitoring:
		return
	_evaluate_overlapping_zones()


func _on_color_area_entered(area: Area3D) -> void:
	if area is BodyZoneArea:
		var zone := area as BodyZoneArea
		if not _overlapping_zones.has(zone):
			_overlapping_zones.append(zone)
		_check_zone(zone)


func _on_color_area_exited(area: Area3D) -> void:
	if area is BodyZoneArea:
		_overlapping_zones.erase(area)


func _evaluate_overlapping_zones() -> void:
	if _overlapping_zones.is_empty():
		return
	var i := _overlapping_zones.size() - 1
	while i >= 0:
		var zone := _overlapping_zones[i]
		if not is_instance_valid(zone):
			_overlapping_zones.remove_at(i)
		else:
			_check_zone(zone)
		i -= 1


func _zone_sample_extents_2d(zone_name: String) -> Vector2:
	if is_floor_mode():
		match zone_name:
			"Head":
				return Vector2(0.16, 0.16)
			"Torso":
				return Vector2(0.18, 0.18)
			"Legs":
				return Vector2(0.17, 0.17)
			_:
				return Vector2(0.16, 0.16)
	else:
		match zone_name:
			"Head":
				return Vector2(0.16, 0.16)
			"Torso":
				return Vector2(0.18, 0.22)
			"Legs":
				return Vector2(0.17, 0.24)
			_:
				return Vector2(0.16, 0.18)


func _check_zone(zone: BodyZoneArea) -> void:
	if not has_strokes():
		return
	if not zone.is_player_zone():
		return
	var player := zone.owner_actor
	if player == null or not player.has_method("is_alive") or not player.is_alive():
		return
	if not player.is_multiplayer_authority():
		return

	var local_pos := to_local(zone.global_position)
	var center_2d := local_to_surface_2d(local_pos)
	var half_face := get_face_size_2d() * 0.5
	var ext := _zone_sample_extents_2d(zone.zone_name)

	var offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(ext.x, 0.0),
		Vector2(-ext.x, 0.0),
		Vector2(0.0, ext.y),
		Vector2(0.0, -ext.y),
		Vector2(ext.x * 0.7, ext.y * 0.7),
		Vector2(-ext.x * 0.7, ext.y * 0.7),
		Vector2(ext.x * 0.7, -ext.y * 0.7),
		Vector2(-ext.x * 0.7, -ext.y * 0.7),
	]

	var zone_cmy := zone.get_cmy_color()
	for off in offsets:
		var pt := center_2d + off
		if absf(pt.x) > half_face.x or absf(pt.y) > half_face.y:
			continue
		var sampled := sample_cmy_at_2d(pt)
		if ColorMath.is_white(sampled):
			continue
		if ColorMath.is_lethal(zone_cmy, sampled):
			var reason := "%s %s hit painted %s" % [
				zone.zone_name,
				ColorMath.short_tuple(zone_cmy),
				ColorMath.describe(sampled)
			]
			player.trigger_death(reason)
			return


func _update_label() -> void:
	if not is_node_ready() or color_label == null:
		return
	color_label.visible = show_cmy_label
	color_label.position = label_offset
	if show_cmy_label:
		if not has_strokes():
			color_label.text = "WHITE (Solid — Sweep Flashlight to Carve)"
		else:
			color_label.text = "FREEFORM PAINTED (%d stroke%s)" % [_total_strokes_applied, "" if _total_strokes_applied == 1 else "s"]
		color_label.modulate = Color(0.1, 0.1, 0.14)


func _on_full_level_reset(_reason: String) -> void:
	reset_to_white()
