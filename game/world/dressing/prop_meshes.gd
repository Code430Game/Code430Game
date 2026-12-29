class_name PropMeshes
extends RefCounted
## Small meshes built from boxes for street props (add-street-lights-and-signals): signal
## heads, poles, arms and street lamps. Every vertex carries a part mark in its colour's red
## channel (mark / 10), which the props' shaders read (the lens of a signal head, the lit face
## of a lamp), and a style flag in its green channel (a signal head's symbol lenses). Each face
## gets UVs 0..1 across it, which a lens uses to draw its pattern.


## Adds an axis-aligned box centred at `centre` of `size` to `st`, every face marked `mark`;
## `faces` limits it to some faces ("+x", "-x", "+y", "-y", "+z", "-z"), all when empty.
static func box(st: SurfaceTool, centre: Vector3, size: Vector3, mark: int, faces: PackedStringArray = PackedStringArray(), flag: float = 0.0) -> void:
	var h := size * 0.5
	var col := Color(float(mark) / 10.0, flag, 0.0)
	var uvs := [Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0)]
	var sides := {
		"+x": [Vector3.RIGHT, Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		"-x": [Vector3.LEFT, Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		"+y": [Vector3.UP, Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
		"-y": [Vector3.DOWN, Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
		"+z": [Vector3.BACK, Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		"-z": [Vector3.FORWARD, Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
	}
	for key: String in sides:
		if not faces.is_empty() and not faces.has(key):
			continue
		var s: Array = sides[key]
		var n: Vector3 = s[0]
		var q := [centre + s[1], centre + s[2], centre + s[3], centre + s[4]]
		# Two triangles, wound clockwise seen from outside (Godot's front faces).
		for i: int in [0, 2, 1, 0, 3, 2]:
			st.set_color(col)
			st.set_normal(n)
			st.set_uv(uvs[i])
			st.add_vertex(q[i])


## Adds a flat disc of `radius` facing +Z at `centre`, marked `mark`, with UVs 0..1 across its
## square (a round signal lens).
static func disc(st: SurfaceTool, centre: Vector3, radius: float, mark: int, segments: int = 16, flag: float = 0.0) -> void:
	var col := Color(float(mark) / 10.0, flag, 0.0)
	for i in range(segments):
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		# Clockwise from the front (+Z): centre, the later corner, the earlier one.
		for c: Vector2 in [Vector2.ZERO, c1, c0]:
			st.set_color(col)
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(0.5 + c.x * 0.5, 0.5 - c.y * 0.5))
			st.add_vertex(centre + Vector3(c.x, c.y, 0.0) * radius)


## Adds a tunnel visor over a round lens: part of a tube of `radius` around the +Z axis at
## `centre`, from `from_deg` to `to_deg` (0 is +X, 90 the top). It reaches `depth` toward +Z at
## the middle of the arc and its front edge rounds back to nothing at both ends, like a real
## cutaway visor. The outside is marked `mark` and the inside `inner_mark`.
static func hood(st: SurfaceTool, centre: Vector3, radius: float, depth: float, mark: int, inner_mark: int, from_deg: float, to_deg: float, segments: int = 14) -> void:
	for i in range(segments):
		var f0 := float(i) / float(segments)
		var f1 := float(i + 1) / float(segments)
		var a0 := deg_to_rad(lerpf(from_deg, to_deg, f0))
		var a1 := deg_to_rad(lerpf(from_deg, to_deg, f1))
		var z0 := Vector3(0.0, 0.0, depth * sqrt(maxf(sin(f0 * PI), 0.0)))
		var z1 := Vector3(0.0, 0.0, depth * sqrt(maxf(sin(f1 * PI), 0.0)))
		var d0 := Vector3(cos(a0), sin(a0), 0.0)
		var d1 := Vector3(cos(a1), sin(a1), 0.0)
		var q := [centre + d0 * radius, centre + d1 * radius, centre + d1 * radius + z1, centre + d0 * radius + z0]
		var n := ((d0 + d1) * 0.5).normalized()
		for side: int in [1, -1]:
			var col := Color(float(mark if side > 0 else inner_mark) / 10.0, 0.0, 0.0)
			var order := [0, 2, 1, 0, 3, 2] if side > 0 else [0, 1, 2, 0, 2, 3]  # clockwise from the side the normal faces
			for j: int in order:
				st.set_color(col)
				st.set_normal(n * float(side))
				st.set_uv(Vector2.ZERO)
				st.add_vertex(q[j])


## Adds a thin wing hanging in the YZ plane from the back end of a flat shade's side edge at
## `corner`: `depth` long toward +Z at the top and `drop` tall at the back, its free edge a
## quarter ellipse between the two. Both sides are drawn.
static func wing(st: SurfaceTool, corner: Vector3, depth: float, drop: float, mark: int, flag: float = 0.0, segments: int = 6) -> void:
	for i in range(segments):
		var a0 := PI * 0.5 * float(i) / float(segments)
		var a1 := PI * 0.5 * float(i + 1) / float(segments)
		var p0 := corner + Vector3(0.0, -sin(a0) * drop, cos(a0) * depth)
		var p1 := corner + Vector3(0.0, -sin(a1) * drop, cos(a1) * depth)
		for tri: Array in [[corner, p0, p1], [corner, p1, p0]]:
			var n: Vector3 = (tri[2] - tri[0]).cross(tri[1] - tri[0]).normalized()  # Godot's front is clockwise
			for v: Vector3 in tri:
				st.set_color(Color(float(mark) / 10.0, flag, 0.0))
				st.set_normal(n)
				st.set_uv(Vector2.ZERO)
				st.add_vertex(v)


## A fresh SurfaceTool for triangles.
static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## The mesh `st` built, with `material`.
static func finish(st: SurfaceTool, material: Material) -> ArrayMesh:
	var mesh := st.commit()
	if material != null and mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, material)
	return mesh
