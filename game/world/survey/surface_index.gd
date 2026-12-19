class_name SurfaceIndex
extends RefCounted
## The collision triangles of one or more built chunks, indexed on a 2 m grid so a point's
## surfaces (every triangle above or below it, with its height and what it belongs to) can be
## asked for without physics (add-map-survey). Near-vertical triangles are left out: they have
## almost no footprint, and a wall's top face stands in for it.

const CELL_M := 2.0
const MIN_UP := 0.2  # a triangle's normal y below this is a wall, not a surface
const EPS := 0.000001

var faces := PackedVector3Array()
var roles := PackedStringArray()  # one per triangle
var _cells: Dictionary = {}  # Vector2i -> Array[int] of triangle indices


## Adds `tris` (a triangle list, as Mesh.get_faces gives) tagged with `role`.
func add(tris: PackedVector3Array, role: String) -> void:
	for i in range(0, tris.size() - 2, 3):
		var a := tris[i]
		var b := tris[i + 1]
		var c := tris[i + 2]
		var n := (b - a).cross(c - a)
		if n.length_squared() < EPS or absf(n.normalized().y) < MIN_UP:
			continue
		var t := faces.size() / 3
		faces.append(a)
		faces.append(b)
		faces.append(c)
		roles.append(role)
		var lo := Vector2i(floori(minf(a.x, minf(b.x, c.x)) / CELL_M), floori(minf(a.z, minf(b.z, c.z)) / CELL_M))
		var hi := Vector2i(floori(maxf(a.x, maxf(b.x, c.x)) / CELL_M), floori(maxf(a.z, maxf(b.z, c.z)) / CELL_M))
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, z)
				if _cells.has(key):
					(_cells[key] as Array).append(t)
				else:
					_cells[key] = [t]


## Every surface over (x, z): [[y, role], ...], lowest first.
func at(x: float, z: float) -> Array:
	var out: Array = []
	var q := Vector2(x, z)
	for t: int in _cells.get(Vector2i(floori(x / CELL_M), floori(z / CELL_M)), []):
		var a := faces[t * 3]
		var b := faces[t * 3 + 1]
		var c := faces[t * 3 + 2]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var ac := Vector2(c.x - a.x, c.z - a.z)
		var det := ab.cross(ac)
		if absf(det) < EPS:
			continue
		var aq := q - Vector2(a.x, a.z)
		var u := aq.cross(ac) / det
		var v := ab.cross(aq) / det
		if u >= -0.001 and v >= -0.001 and u + v <= 1.001:
			out.append([a.y + (b.y - a.y) * u + (c.y - a.y) * v, roles[t]])
	out.sort_custom(func(p: Array, r: Array) -> bool: return float(p[0]) < float(r[0]))
	# A point on an edge two triangles share is in both: one surface, not two.
	var kept: Array = []
	for s: Array in out:
		if kept.is_empty() or float(s[0]) - float(kept[kept.size() - 1][0]) > 0.01 or s[1] != kept[kept.size() - 1][1]:
			kept.append(s)
	return kept


func triangle_count() -> int:
	return faces.size() / 3
