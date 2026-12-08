class_name ProcMesh
extends RefCounted
## Small procedural-geometry kit used by tools/models/build_models.gd to bake the
## COOLORS character and flashlight meshes. Everything is smooth-shaded with
## analytic normals; Godot treats clockwise triangles as front faces.

## Rounded box with evenly spaced rounding (constant-angle steps) so small radii
## still get smooth edges. `taper_bottom` narrows X/Z towards the bottom.
static func rounded_box(size: Vector3, radius: float, steps: int = 6, taper_bottom: float = 1.0) -> ArrayMesh:
	var h := size * 0.5
	var r := minf(radius, minf(h.x, minf(h.y, h.z)))
	var inner := h - Vector3(r, r, r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var faces := [
		[Vector3.RIGHT, Vector3.BACK, Vector3.UP],
		[Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.BACK],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.BACK, Vector3.LEFT, Vector3.UP],
		[Vector3.FORWARD, Vector3.RIGHT, Vector3.UP],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var hu := absf(u.dot(h))
		var hv := absf(v.dot(h))
		var hn := absf(n.dot(h))
		var us := _axis_coords(hu, r, steps)
		var vs := _axis_coords(hv, r, steps)
		var grid: Array = []
		for a in us:
			var row: Array = []
			for b in vs:
				var p_cube: Vector3 = n * hn + u * a + v * b
				var closest := p_cube.clamp(-inner, inner)
				var nn := (p_cube - closest)
				nn = nn.normalized() if nn.length_squared() > 1e-12 else n
				var p := closest + nn * r
				row.append(_taper(p, nn, h.y, taper_bottom))
			grid.append(row)
		_emit_grid(st, grid)

	st.index()
	return st.commit()


## Surface of revolution around +Y. `profile` holds Vector2(radius, y) from
## bottom to top; repeat a point to make a hard crease there. `scale_xz`
## squashes the result into an ellipse (normals stay correct). `flat` gives
## faceted low-poly shading (one normal per quad).
static func lathe(profile: PackedVector2Array, segments: int = 32, scale_xz: Vector2 = Vector2.ONE, flat: bool = false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := profile.size()
	var normals2d: Array[Vector2] = []
	for i in count:
		var p := profile[i]
		var crease_start := i + 1 < count and profile[i + 1].is_equal_approx(p)
		var crease_end := i > 0 and profile[i - 1].is_equal_approx(p)
		var prev := p
		var next := p
		if i > 0 and not crease_start:
			prev = profile[i - 1] if not crease_end else profile[maxi(i - 2, 0)]
		if i + 1 < count and not crease_end:
			next = profile[i + 1] if not crease_start else profile[mini(i + 2, count - 1)]
		if crease_start:
			next = p
			prev = profile[i - 1] if i > 0 else p
		if crease_end:
			prev = p
			next = profile[i + 1] if i + 1 < count else p
		var t := next - prev
		if t.length_squared() < 1e-12:
			t = Vector2(0.0, 1.0)
		var n2 := Vector2(t.y, -t.x).normalized()
		normals2d.append(n2)

	var rings: Array = []
	for i in count:
		var ring: Array = []
		var p := profile[i]
		var n2: Vector2 = normals2d[i]
		for j in segments + 1:
			var phi := TAU * float(j) / float(segments)
			var c := cos(phi)
			var s := sin(phi)
			var pos := Vector3(p.x * c * scale_xz.x, p.y, p.x * s * scale_xz.y)
			var nrm := Vector3(n2.x * c / scale_xz.x, n2.y, n2.x * s / scale_xz.y).normalized()
			ring.append([pos, nrm])
		rings.append(ring)

	for i in count - 1:
		if profile[i].is_equal_approx(profile[i + 1]):
			continue
		for j in segments:
			var a: Array = rings[i][j]
			var b: Array = rings[i][j + 1]
			var c2: Array = rings[i + 1][j + 1]
			var d: Array = rings[i + 1][j]
			if flat:
				var analytic: Vector3 = (a[1] as Vector3) + (b[1] as Vector3) + (c2[1] as Vector3) + (d[1] as Vector3)
				var pa: Vector3 = a[0]
				var fn := ((b[0] as Vector3) - pa).cross((d[0] as Vector3) - pa)
				if fn.length_squared() < 1e-14:
					fn = ((c2[0] as Vector3) - pa).cross((d[0] as Vector3) - pa)
				if fn.length_squared() < 1e-14:
					fn = ((b[0] as Vector3) - pa).cross((c2[0] as Vector3) - pa)
				fn = fn.normalized()
				if fn.dot(analytic) < 0.0:
					fn = -fn
				_quad(st, [a[0], fn], [b[0], fn], [c2[0], fn], [d[0], fn])
			else:
				_quad(st, a, b, c2, d)
	st.index()
	return st.commit()


## Capsule hanging down from its top joint (y = 0) to y = -length, tapering
## from r_top to r_bottom. Used for limbs.
static func limb(r_top: float, r_bottom: float, length: float, segments: int = 24) -> ArrayMesh:
	var prof := PackedVector2Array()
	var k := 7
	for i in k + 1:
		var a := -PI * 0.5 + (PI * 0.5) * float(i) / float(k)
		prof.append(Vector2(r_bottom * cos(a), -length + r_bottom * sin(a)))
	for i in range(1, k + 1):
		var a := (PI * 0.5) * float(i) / float(k)
		prof.append(Vector2(r_top * cos(a), r_top * sin(a)))
	prof[0] = Vector2(0.0, prof[0].y)
	prof[prof.size() - 1] = Vector2(0.0, prof[prof.size() - 1].y)
	return lathe(prof, segments)


## Sphere-ish ellipsoid (for joints, LEDs, eyes).
static func ellipsoid(radii: Vector3, segments: int = 24, rings: int = 12) -> ArrayMesh:
	var prof := PackedVector2Array()
	for i in rings + 1:
		var a := -PI * 0.5 + PI * float(i) / float(rings)
		prof.append(Vector2(cos(a) if i != 0 and i != rings else 0.0, sin(a) * radii.y))
	return lathe(prof, segments, Vector2(radii.x, radii.z))


# --- internals -----------------------------------------------------------------

static func _axis_coords(half: float, r: float, steps: int) -> PackedFloat32Array:
	var inner := half - r
	var vals := PackedFloat32Array()
	if r <= 1e-6:
		vals.append(-half)
		vals.append(half)
		return vals
	for k in range(steps, 0, -1):
		vals.append(-(inner + r * tan((PI * 0.25) * float(k) / float(steps))))
	if inner > 1e-6:
		vals.append(-inner)
		vals.append(inner)
	else:
		vals.append(0.0)
	for k in range(1, steps + 1):
		vals.append(inner + r * tan((PI * 0.25) * float(k) / float(steps)))
	return vals


static func _taper(p: Vector3, n: Vector3, half_y: float, taper_bottom: float) -> Array:
	if is_equal_approx(taper_bottom, 1.0):
		return [p, n]
	var t := clampf((p.y + half_y) / (2.0 * half_y), 0.0, 1.0)
	var s := lerpf(taper_bottom, 1.0, t)
	var ds := (1.0 - taper_bottom) / (2.0 * half_y)
	var q := Vector3(p.x * s, p.y, p.z * s)
	# Normal of (s(y)·x, y, s(y)·z): scale X/Z by 1/s and tilt by the slope.
	var radial := Vector2(p.x, p.z)
	var nn := Vector3(n.x / s, n.y - (n.x * p.x + n.z * p.z) * ds / s, n.z / s)
	if radial.length_squared() < 1e-12:
		nn = Vector3(n.x / s, n.y, n.z / s)
	return [q, nn.normalized()]


static func _emit_grid(st: SurfaceTool, grid: Array) -> void:
	for i in grid.size() - 1:
		var row_a: Array = grid[i]
		var row_b: Array = grid[i + 1]
		for j in row_a.size() - 1:
			_quad(st, row_a[j], row_a[j + 1], row_b[j + 1], row_b[j])


## Adds quad a-b-c-d (each [position, normal]) with front faces pointing along
## the vertex normals, whatever order the caller used.
static func _quad(st: SurfaceTool, a: Array, b: Array, c: Array, d: Array) -> void:
	_tri(st, a, b, c)
	_tri(st, a, c, d)


static func _tri(st: SurfaceTool, a: Array, b: Array, c: Array) -> void:
	var pa: Vector3 = a[0]
	var pb: Vector3 = b[0]
	var pc: Vector3 = c[0]
	var geo := (pb - pa).cross(pc - pa)
	if geo.length_squared() < 1e-16:
		return
	var avg_n: Vector3 = (a[1] as Vector3) + (b[1] as Vector3) + (c[1] as Vector3)
	# Godot front faces are clockwise, i.e. their right-handed normal points inward.
	var verts := [a, b, c] if geo.dot(avg_n) < 0.0 else [a, c, b]
	for v in verts:
		st.set_normal(v[1])
		st.add_vertex(v[0])
