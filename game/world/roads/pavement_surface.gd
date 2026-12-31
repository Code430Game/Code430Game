class_name PavementSurface
extends RefCounted
## Indexes the built road triangles in XZ. Each triangle bounds a sloped prism
## above the pavement. Subtracting that prism leaves sidewalk heights and UVs
## intact outside the driving space, even where a crossing spans several slopes.

const MAX_LIP_M := 0.03
const CLIP_LIP_M := MAX_LIP_M - 0.01  # margin for intersection and collider precision
const DRIVE_CLEARANCE_M := 2.5  # same vehicle headroom as garage approaches
const CELL_M := 16.0
const EDGE_MARGIN_M := 0.002  # avoid overlapping slivers at shared float32 edges
const MIN_AREA_SQUARED := 1e-10
const CURB_FACE_COLOR := Color(0.62, 0.62, 0.60)  # the importer's curbs
const CURB_FACE_MAX_M := 0.5  # a road farther below an edge is another level, not its gutter
const CURB_FACE_REACH_M := 0.05  # how far beyond an edge its road may start
const CURB_FACE_BED_M := 0.02  # the face goes this far into the road, so no light shows under it
const CURB_FACE_OFFSET_M := 0.003  # in front of the ground's own bank under the edge
const CURB_FACE_STEP_M := 4.0  # a long edge is checked for a road this often


class Face:
	var bounds: Rect2
	var origin: Vector3
	var slope: Vector3  # plane normal scaled so its Y component is one
	var edges: Array[Vector3] = []
	var points: PackedVector3Array

var _cells: Dictionary = {}


## Index built LOD0 faces near the chunk's pedestrian geometry, including overhanging faces.
func _init(roads: RoadMeshBuilder.Result, bounds: Rect2) -> void:
	var region := bounds.grow(CURB_FACE_REACH_M + EDGE_MARGIN_M)  # as far as add_curb_faces looks
	for bucket: RoadMeshBuilder.ChunkTriangles in roads.pavement_buckets_in(region):
		_index(bucket, region)


func _index(bucket: RoadMeshBuilder.ChunkTriangles, region: Rect2) -> void:
	for i in range(0, bucket.vertices.size(), 3):
		var a := bucket.vertices[i]
		var b := bucket.vertices[i + 1]
		var c := bucket.vertices[i + 2]
		var bounds := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(b.x, b.z)).expand(Vector2(c.x, c.z))
		if not bounds.intersects(region):
			continue
		var normal := (c - a).cross(b - a)
		if normal.y <= 0.0:
			continue
		var face := Face.new()
		face.origin = a
		face.slope = normal / normal.y
		face.points = PackedVector3Array([a, b, c])
		face.bounds = bounds
		for j in range(3):
			var edge := face.points[(j + 1) % 3] - face.points[j]
			face.edges.append(Vector3(-edge.z, 0.0, edge.x).normalized())
		var first := _cell(face.bounds.position)
		var last := _cell(face.bounds.end)
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var key := Vector2i(x, z)
				if not _cells.has(key):
					_cells[key] = []
				_cells[key].append(face)


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i((p / CELL_M).floor())


static func _bounds(poly: PackedVector3Array) -> Rect2:
	var bounds := Rect2(Vector2(poly[0].x, poly[0].z), Vector2.ZERO)
	for i in range(1, poly.size()):
		bounds = bounds.expand(Vector2(poly[i].x, poly[i].z))
	return bounds


func _overlaps(triangle: PackedVector3Array, min_gap: float, max_gap: float, margin: float = 0.0) -> Array[Face]:
	var box := _bounds(triangle)
	var search := box.grow(margin)
	var first := _cell(search.position)
	var last := _cell(search.end)
	var min_y := minf(triangle[0].y, minf(triangle[1].y, triangle[2].y))
	var max_y := maxf(triangle[0].y, maxf(triangle[1].y, triangle[2].y))
	var centre := box.get_center()
	var half := box.size * 0.5
	var seen := {}
	var out: Array[Face] = []
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			for face: Face in _cells.get(Vector2i(x, z), []):
				if seen.has(face) or not search.intersects(face.bounds):
					continue
				seen[face] = true
				# A sloped face's height range across the source bounds encloses the clipped piece.
				var surface := face.origin.y - face.slope.x * (centre.x - face.origin.x) - face.slope.z * (centre.y - face.origin.z)
				var extent := absf(face.slope.x) * half.x + absf(face.slope.z) * half.y + EDGE_MARGIN_M
				if max_y >= surface - extent + min_gap and min_y <= surface + extent + max_gap:
					out.append(face)
	return out


## Cut ribbons and kerbs out of the driving space, preserving the rest of each triangle.
func clear_pedestrian_surface(source: RoadMeshBuilder.ChunkTriangles) -> RoadMeshBuilder.ChunkTriangles:
	var result := RoadMeshBuilder.ChunkTriangles.new()
	var textured := not source.uvs.is_empty()
	for i in range(0, source.vertices.size(), 3):
		var triangle := source.vertices.slice(i, i + 3)
		var pieces: Array[PackedVector3Array] = [triangle]
		for face: Face in _overlaps(triangle, CLIP_LIP_M, DRIVE_CLEARANCE_M, EDGE_MARGIN_M):
			var remaining: Array[PackedVector3Array] = []
			for piece: PackedVector3Array in pieces:
				remaining.append_array(_subtract_drive_space(piece, face))
			pieces = remaining
			if pieces.is_empty():
				break
		if pieces.size() == 1 and pieces[0] == triangle and textured:
			result.add_triangle_uv(triangle[0], triangle[1], triangle[2], source.colors[i],
				source.uvs[i], source.uvs[i + 1], source.uvs[i + 2], source.uv2s[i])
			continue
		for piece: PackedVector3Array in pieces:
			for j in range(1, piece.size() - 1):
				var a := piece[0]
				var b := piece[j]
				var c := piece[j + 1]
				if (b - a).cross(c - a).length_squared() <= MIN_AREA_SQUARED:
					continue
				if textured:
					_add_sidewalk_triangle(result, source, i, a, b, c)
				else:
					result.add_triangle(a, b, c, source.colors[i])
	return result


## The upright faces of the curbs: `surface` (a cleared sidewalk or kerb) is open where the driving
## space was cut out of it, and the grass inside showed as a green line along the road. Every outer
## edge of its top with a road just beyond and below gets a face down to that road. Only for
## drawing: cars go on meeting the same shapes as before.
func add_curb_faces(surface: RoadMeshBuilder.ChunkTriangles, out: RoadMeshBuilder.ChunkTriangles) -> void:
	var edges := {}  # [end, end] on a millimetre grid -> [a, b, the triangle's third corner], or null when shared
	for i in range(0, surface.vertices.size(), 3):
		var tri := surface.vertices.slice(i, i + 3)
		if (tri[2] - tri[0]).cross(tri[1] - tri[0]).normalized().y < 0.7:
			continue  # a side
		for j in range(3):
			var a := tri[j]
			var b := tri[(j + 1) % 3]
			var ka := Vector3i((a * 1000.0).round())
			var kb := Vector3i((b * 1000.0).round())
			var key := [ka, kb] if ka < kb else [kb, ka]
			edges[key] = null if edges.has(key) else [a, b, tri[(j + 2) % 3]]
	for edge: Variant in edges.values():
		if edge != null:
			_add_curb_face(edge[0], edge[1], edge[2], out)


func _add_curb_face(a: Vector3, b: Vector3, inner: Vector3, out: RoadMeshBuilder.ChunkTriangles) -> void:
	var along := Vector2(b.x - a.x, b.z - a.z)
	if along.length() < 0.01:
		return
	var outward := Vector3(-along.y, 0.0, along.x).normalized()
	if outward.dot(inner - a) > 0.0:
		outward = -outward
	var steps := maxi(1, ceili(along.length() / CURB_FACE_STEP_M))
	for i in range(steps):
		var p := a.lerp(b, float(i) / steps)
		var q := a.lerp(b, float(i + 1) / steps)
		var reach := outward * CURB_FACE_REACH_M
		var road := _road_below((p + q) * 0.5 + reach)
		if road == null:
			continue
		# Each end goes down to the road there: the road may slope where the sidewalk does not.
		var p_low := p + Vector3.DOWN * _face_height(p + reach, road)
		var q_low := q + Vector3.DOWN * _face_height(q + reach, road)
		var front := outward * CURB_FACE_OFFSET_M
		# Clockwise as seen from the road.
		if (q - p).cross(Vector3.DOWN).dot(outward) > 0.0:
			out.add_quad(p + front, q + front, p_low + front, q_low + front, CURB_FACE_COLOR)
		else:
			out.add_quad(q + front, p + front, q_low + front, p_low + front, CURB_FACE_COLOR)


## How tall a curb face is at `p`: down into the road there, or into `beside` carried on to `p`
## where the road ends short of it.
func _face_height(p: Vector3, beside: Face) -> float:
	var here := _road_below(p)
	var face := here if here != null else beside
	return clampf(face.slope.dot(p - face.origin), 0.0, CURB_FACE_MAX_M) + CURB_FACE_BED_M


## The nearest pavement below `p`, or null when there is none within CURB_FACE_MAX_M.
func _road_below(p: Vector3) -> Face:
	var best := INF
	var found: Face = null
	for face: Face in _cells.get(_cell(Vector2(p.x, p.z)), []):
		var gap := face.slope.dot(p - face.origin)
		if gap <= 0.0 or gap >= minf(best, CURB_FACE_MAX_M):
			continue
		var inside := true
		for j in range(3):
			inside = inside and face.edges[j].dot(p - face.points[j]) >= -EDGE_MARGIN_M
		if inside:
			best = gap
			found = face
	return found


static func _subtract_drive_space(poly: PackedVector3Array, face: Face) -> Array[PackedVector3Array]:
	# Every split keeps the outside fragment. If a separating plane leaves no overlap,
	# discard those fragments and return the original polygon to avoid needless triangles.
	var inside := poly
	var kept: Array[PackedVector3Array] = []
	for j in range(5):
		var normal := face.slope
		var origin := face.origin + Vector3.UP * CLIP_LIP_M
		if j == 1:
			normal = -face.slope
			origin = face.origin + Vector3.UP * DRIVE_CLEARANCE_M
		elif j >= 2:
			normal = face.edges[j - 2]
			origin = face.points[j - 2] - normal * EDGE_MARGIN_M
		var outside := PackedVector3Array()
		inside = _clip(inside, normal, origin, outside)
		if inside.size() < 3:
			return [poly]
		if outside.size() >= 3:
			kept.append(outside)
	return kept


static func _clip(poly: PackedVector3Array, normal: Vector3, origin: Vector3, outside: PackedVector3Array) -> PackedVector3Array:
	var inside := PackedVector3Array()
	var a := poly[-1]
	var da := normal.dot(a - origin)
	for b in poly:
		var db := normal.dot(b - origin)
		if (da > 0.0) != (db > 0.0):
			var point := a.lerp(b, da / (da - db))
			inside.append(point)
			outside.append(point)
		if db > 0.0:
			inside.append(b)
		else:
			outside.append(b)
		a = b
		da = db
	return inside


static func _add_sidewalk_triangle(out: RoadMeshBuilder.ChunkTriangles, source: RoadMeshBuilder.ChunkTriangles, i: int, a: Vector3, b: Vector3, c: Vector3) -> void:
	var origin := source.vertices[i]
	var u := source.vertices[i + 1] - origin
	var v := source.vertices[i + 2] - origin
	var n := u.cross(v)
	var weight_u := v.cross(n) / n.length_squared()
	var weight_v := n.cross(u) / n.length_squared()
	var uv0 := source.uvs[i]
	var uv_u := source.uvs[i + 1] - uv0
	var uv_v := source.uvs[i + 2] - uv0
	var uv := PackedVector2Array()
	for p: Vector3 in [a, b, c]:
		var d := p - origin
		uv.append(uv0 + uv_u * d.dot(weight_u) + uv_v * d.dot(weight_v))
	out.add_triangle_uv(a, b, c, source.colors[i], uv[0], uv[1], uv[2], source.uv2s[i])


## Project crossing paint onto each underlying pavement face at the selected road's level.
func drape_markings(source: RoadMeshBuilder.ChunkTriangles, lift: float) -> RoadMeshBuilder.ChunkTriangles:
	var result := RoadMeshBuilder.ChunkTriangles.new()
	for i in range(0, source.vertices.size(), 3):
		var triangle := source.vertices.slice(i, i + 3)
		for face: Face in _overlaps(triangle, -DRIVE_CLEARANCE_M, DRIVE_CLEARANCE_M):
			var piece := triangle
			for j in range(3):
				piece = _clip(piece, face.edges[j], face.points[j], PackedVector3Array())
				if piece.size() < 3:
					break
			if piece.size() < 3 or absf(face.slope.dot(piece[0] - face.origin)) >= DRIVE_CLEARANCE_M:
				continue
			for j in range(piece.size()):
				var p := piece[j]
				p.y -= face.slope.dot(p - face.origin)
				piece[j] = p + Vector3.UP * lift
			for j in range(1, piece.size() - 1):
				if (piece[j] - piece[0]).cross(piece[j + 1] - piece[0]).length_squared() > MIN_AREA_SQUARED:
					result.add_triangle(piece[0], piece[j], piece[j + 1], source.colors[i])
	return result
