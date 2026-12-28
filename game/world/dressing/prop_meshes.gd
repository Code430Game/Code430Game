class_name PropMeshes
extends RefCounted
## Small meshes built from boxes for street props (add-street-lights-and-signals): signal
## heads, poles, arms and street lamps. Every vertex carries a part mark in its colour's red
## channel (mark / 10), which the props' shaders read (the lens of a signal head, the lit face
## of a lamp).


## Adds an axis-aligned box centred at `centre` of `size` to `st`, every face marked `mark`;
## `faces` limits it to some faces ("+x", "-x", "+y", "-y", "+z", "-z"), all when empty.
static func box(st: SurfaceTool, centre: Vector3, size: Vector3, mark: int, faces: PackedStringArray = PackedStringArray()) -> void:
	var h := size * 0.5
	var col := Color(float(mark) / 10.0, 0.0, 0.0)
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
			st.add_vertex(q[i])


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
