class_name BuildingRoadClearance
extends RefCounted
## Index the actual elevated road triangles in x/z. Each triangle sweeps a convex volume
## vertically, so clipping the building faces against its half-planes handles
## slopes, miters, tapers and junctions with the same geometry as the pavement.

const VEHICLE_CLEARANCE_M := 2.5
const SURFACE_GAP_M := 0.01
const SIDE_GAP_M := 0.01
const MAX_MITER_GAP_M := 0.05
const INDEX_CELL_M := 32.0
const PLANE_EPSILON_M := 0.001
const MIN_FACE_AREA_SQUARED := 1e-10


class RoadTriangle:
	var vertices: PackedVector3Array
	var bounds: AABB
	var prism: Prism


class Prism:
	var bounds: AABB
	var open_to_sky: bool = false
	var planes: Array[Plane] = []
	var corners: PackedVector3Array
	var faces: Array[PackedVector3Array] = []
	var face_bounds: Array[AABB] = []

	func _init(a: Vector3, b: Vector3, c: Vector3, low: float, high: float, side_gap: float = 0.0) -> void:
		var ab := b - a
		var ac := c - a
		var up := ac.cross(ab)
		if absf(up.y) <= MIN_FACE_AREA_SQUARED:
			return
		if up.y < 0.0:
			var swap := ab
			ab = ac
			ac = swap
			up = -up
		up = up.normalized()
		var ring := PackedVector3Array([Vector3.ZERO, ab, ac])
		var bottom := Vector3.UP * low
		var top := Vector3.UP * high
		bounds = AABB(a + bottom, Vector3.ZERO)
		var gap := side_gap
		for i in range(ring.size()):
			var p := ring[i]
			var edge := ring[(i + 1) % ring.size()] - p
			var outward := Vector3(edge.z, 0.0, -edge.x).normalized()
			planes.append(Plane(outward, outward.dot(p)))
		if gap > 0.0:
			# Extend both triangles past a shared seam. Limit the miter at
			# acute corners so the padding stays local even on sliver triangles.
			for i in range(3):
				var sum := planes[i].normal + planes[(i + 2) % 3].normal
				gap = minf(gap, MAX_MITER_GAP_M * up.y * sum.length() * 0.5)
		for i in range(ring.size()):
			var p := ring[i]
			if gap > 0.0:
				var sum := planes[i].normal + planes[(i + 2) % 3].normal
				var flat_shift := sum * (2.0 * gap / sum.length_squared())
				p += flat_shift - Vector3.UP * (up.dot(flat_shift) / up.y)
			corners.append(a + p + bottom)
			corners.append(a + p + top)
			bounds = bounds.expand(corners[-2]).expand(corners[-1])
		for i in range(3):
			var normal := planes[i].normal
			planes[i].d += normal.dot(a) + gap
		planes.append(Plane(-up, a + bottom))
		planes.append(Plane(up, a + top))

		# Include full-depth, zero-width bounds for faces on a shared prism edge.
		bounds = bounds.grow(PLANE_EPSILON_M)

	func _open_to(height: float) -> Prism:
		var low := Vector3.UP * SURFACE_GAP_M
		var lowest := minf(corners[0].y, minf(corners[2].y, corners[4].y)) + SURFACE_GAP_M
		var top := maxf(VEHICLE_CLEARANCE_M + SURFACE_GAP_M, height - lowest)
		var opened := Prism.new(corners[0] + low, corners[2] + low, corners[4] + low, -SURFACE_GAP_M, top)
		opened.open_to_sky = true
		return opened

	func _face(index: int) -> PackedVector3Array:
		if index == 3:
			return PackedVector3Array([corners[0], corners[4], corners[2]])
		if index == 4:
			return PackedVector3Array([corners[1], corners[3], corners[5]])
		var a := index * 2
		var b := (a + 2) % corners.size()
		return PackedVector3Array([corners[a], corners[b], corners[b + 1], corners[a + 1]])

	func _prepare_faces() -> void:
		if not faces.is_empty():
			return
		for i in range(planes.size()):
			var face := _face(i)
			faces.append(face)
			face_bounds.append(BuildingRoadClearance._bounds(face))


var _cells: Dictionary[Vector2i, Array] = {}


## Indexes mapped bridge and elevated surfaces from the near road mesh.
func _init(roads: RoadMeshBuilder.Result) -> void:
	for buckets: Dictionary in [roads.roads, roads.junctions]:
		for tris: RoadMeshBuilder.ChunkTriangles in buckets.values():
			var runs := tris.road_surfaces.keys()
			for run in range(runs.size()):
				var first: int = runs[run]
				if not tris.road_surfaces[first].elevated:
					continue
				var end: int = runs[run + 1] if run + 1 < runs.size() else tris.vertices.size()
				for i in range(first, end, 3):
					_index_triangle(tris.vertices.slice(i, i + 3))


func _index_triangle(vertices: PackedVector3Array) -> void:
	var road := RoadTriangle.new()
	road.vertices = vertices
	road.bounds = _bounds(vertices)
	road.bounds.position.y -= SURFACE_GAP_M
	road.bounds.size.y += VEHICLE_CLEARANCE_M + 2.0 * SURFACE_GAP_M
	road.bounds = road.bounds.grow(MAX_MITER_GAP_M)
	var low := _cell(road.bounds.position)
	var high := _cell(road.bounds.end)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var cell := Vector2i(x, z)
			if not _cells.has(cell):
				_cells[cell] = []
			_cells[cell].append(road)


static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / INDEX_CELL_M), floori(p.z / INDEX_CELL_M))


## Open the shallow wall strip above a raised deck through a low building to the sky.
static func extend_low_cuts(cuts: Array[Prism], building: BuildingBuilder.Building, top: float) -> void:
	if building.kind in BuildingBuilder.CANOPY_KINDS:
		return
	for i: int in range(cuts.size()):
		var cut := cuts[i]
		var deck_min := cut.bounds.position.y + SURFACE_GAP_M
		if deck_min > building.ground_y + SURFACE_GAP_M and top <= deck_min + VEHICLE_CLEARANCE_M + BuildingBuilder.STOREY_M:
			cuts[i] = cut._open_to(top + SURFACE_GAP_M)


## Applies effective cuts in place and closes the cut faces while preserving facade UVs.
func clear_mesh(source: RoadMeshBuilder.ChunkTriangles, building: BuildingBuilder.Building,
		cuts: Array[Prism], top: float, openings: Array, wall_texture: int = -1) -> RoadMeshBuilder.ChunkTriangles:
	extend_low_cuts(cuts, building, top)
	var clip_bounds := cuts[0].bounds
	for cut in cuts:
		clip_bounds = clip_bounds.merge(cut.bounds)
	var out := RoadMeshBuilder.ChunkTriangles.new()
	var vertices := source.vertices
	var span_start := 0
	for i in range(0, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		# Many faces on the candidate buildings are balconies and roof details
		# several storeys above every road near that building.
		if minf(a.y, minf(b.y, c.y)) >= clip_bounds.end.y or maxf(a.y, maxf(b.y, c.y)) <= clip_bounds.position.y:
			continue
		var lo := a.min(b).min(c)
		var hi := a.max(b).max(c)
		var face_bounds := AABB(lo, hi - lo)
		if not clip_bounds.intersects(face_bounds):
			continue
		var face := PackedVector3Array([a, b, c])
		var pieces := _subtract_all(face, face_bounds, cuts)
		if pieces.size() == 1 and pieces[0] == face:
			continue
		_append_span(out, source, span_start, i)
		span_start = i + 3
		var ab := b - a
		var ac := c - a
		var n := ab.cross(ac)
		var area := n.length_squared()
		if area <= MIN_FACE_AREA_SQUARED:
			continue
		for piece in pieces:
			for j in range(1, piece.size() - 1):
				var p := piece[0]
				var q := piece[j]
				var r := piece[j + 1]
				if (q - p).cross(r - p).length_squared() <= MIN_FACE_AREA_SQUARED:
					continue
				out.add_triangle_uv(p, q, r, source.colors[i],
					_uv_at(p - a, ab, ac, n, area, source.uvs, i),
					_uv_at(q - a, ab, ac, n, area, source.uvs, i),
					_uv_at(r - a, ab, ac, n, area, source.uvs, i), source.uv2s[i])
	_append_span(out, source, span_start, vertices.size())
	if building.kind not in BuildingBuilder.CANOPY_KINDS:
		_cap_cuts(building, cuts, openings, out, wall_texture)
	return out


## Make every cutter and its faces now, so worker threads tiling chunks only read them.
func prepare() -> void:
	for roads: Array in _cells.values():
		for road: RoadTriangle in roads:
			if road.prism == null:
				road.prism = Prism.new(road.vertices[0], road.vertices[1], road.vertices[2],
					-SURFACE_GAP_M, VEHICLE_CLEARANCE_M + SURFACE_GAP_M, SIDE_GAP_M)
			road.prism._prepare_faces()


## Finds cutters whose bounds touch the building's planned extrusion.
func nearby(bounds: AABB) -> Array[Prism]:
	var seen := {}
	var cuts: Array[Prism] = []
	var low := _cell(bounds.position)
	var high := _cell(bounds.end)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			for road: RoadTriangle in _cells.get(Vector2i(x, z), []):
				if not road.bounds.intersects(bounds) or seen.has(road):
					continue
				seen[road] = true
				if road.prism == null:
					road.prism = Prism.new(road.vertices[0], road.vertices[1], road.vertices[2],
						-SURFACE_GAP_M, VEHICLE_CLEARANCE_M + SURFACE_GAP_M, SIDE_GAP_M)
				if not road.prism.planes.is_empty() and road.prism.bounds.intersects(bounds):
					cuts.append(road.prism)
	return cuts


static func _append_span(out: RoadMeshBuilder.ChunkTriangles, source: RoadMeshBuilder.ChunkTriangles,
		first: int, end: int) -> void:
	if first == end:
		return
	out.vertices.append_array(source.vertices.slice(first, end))
	out.colors.append_array(source.colors.slice(first, end))
	out.uvs.append_array(source.uvs.slice(first, end))
	out.uv2s.append_array(source.uv2s.slice(first, end))


static func _bounds(points: PackedVector3Array) -> AABB:
	var bounds := AABB(points[0], Vector3.ZERO)
	for p in points:
		bounds = bounds.expand(p)
	return bounds


static func _uv_at(p: Vector3, ab: Vector3, ac: Vector3, n: Vector3, area: float, uvs: PackedVector2Array, i: int) -> Vector2:
	var v := p.cross(ac).dot(n) / area
	var w := ab.cross(p).dot(n) / area
	return uvs[i] + (uvs[i + 1] - uvs[i]) * v + (uvs[i + 2] - uvs[i]) * w


# Subtract each convex prism by saving the part outside each successive plane.
# If a plane rejects the entire remainder, the original polygon missed the prism.
static func _subtract_all(face: PackedVector3Array, bounds: AABB, cuts: Array[Prism], cap_index: int = -1,
		cap_normal: Vector3 = Vector3.ZERO) -> Array[PackedVector3Array]:
	var pieces: Array[PackedVector3Array] = [face]
	for i in range(cuts.size()):
		var cut := cuts[i]
		if i == cap_index or not cut.bounds.intersects(bounds):
			continue
		var remaining: Array[PackedVector3Array] = []
		for piece in pieces:
			remaining.append_array(_subtract(piece, cut, cap_index >= 0, cap_normal if i > cap_index else Vector3.ZERO))
		pieces = remaining
		if pieces.is_empty():
			break
	return pieces


static func _subtract(face: PackedVector3Array, cut: Prism, cap: bool, own_normal: Vector3) -> Array[PackedVector3Array]:
	var outside: Array[PackedVector3Array] = []
	var rest := face
	for boundary in cut.planes:
		# Include the neighbour's boundary when removing interior caps. For two
		# coincident road-facing caps, the earlier cutter owns the shared face.
		if cap:
			boundary.d += -PLANE_EPSILON_M if boundary.normal.dot(own_normal) < -0.999 else PLANE_EPSILON_M
		var inside := Geometry3D.clip_polygon(rest, boundary)
		if inside.size() < 3:
			return [face]
		if inside == rest:
			continue
		var outer := Geometry3D.clip_polygon(rest, -boundary)
		if outer.size() >= 3:
			outside.append(outer)
		rest = inside
	return outside


# A cut face is visible where it lies within the building and outside the other
# cuts. Reuse the triangulated footprint so courtyards stay open.
static func _cap_cuts(building: BuildingBuilder.Building, cuts: Array[Prism],
		openings: Array, out: RoadMeshBuilder.ChunkTriangles, wall_texture: int) -> void:
	var base := building.ground_y - BuildingBuilder.WALL_EMBED_M
	var height := building.height_m + BuildingBuilder.WALL_EMBED_M
	var portals := _portal_prisms(openings, base)
	var house := HouseBuilder.is_house(building) and wall_texture >= 0
	if house:
		height = HouseBuilder.eave_of(building) - base
	var color := BuildingBuilder.color_for(building)
	var seed := BuildingBuilder.seed_for(building.id)
	var wall := BuildingBuilder.TREATMENT_PLAIN if wall_texture < 0 else BuildingBuilder.KIT_WALL_FLAG + wall_texture
	var wall_colour := color
	var wall_uv2 := Vector2(wall, seed)
	var scale := Vector2.ONE
	if house:
		wall_colour = HouseBuilder.paint(building, wall_texture)
		wall_uv2 = HouseBuilder.texture_id(wall_texture, wall_colour)
		scale = Vector2.ONE / HouseBuilder.wall_repeat(wall_texture)
	elif wall_texture >= 0:
		var facade := building.facade if building.facade != null else BuildingBuilder.fallback_facade(building)
		wall_colour = BuildingBuilder.facade_wall_colour(building, facade)
		wall_uv2.y = BuildingBuilder.facade_wall_seed(building, facade)
		scale = Vector2(1.0 / float(FacadeTiler.CONFIG.data["bay_m"]),
			FacadeTiler.storey_count(building.height_m, building.levels) / building.height_m)
	for i in range(0, building.roof_triangles.size(), 3):
		var a := building.roof_vertices[building.roof_triangles[i]]
		var b := building.roof_vertices[building.roof_triangles[i + 1]]
		var c := building.roof_vertices[building.roof_triangles[i + 2]]
		var solid := Prism.new(Vector3(a.x, base, a.y), Vector3(b.x, base, b.y), Vector3(c.x, base, c.y), 0.0, height)
		if solid.planes.is_empty():
			continue
		for index in range(cuts.size()):
			var cut := cuts[index]
			if not solid.bounds.intersects(cut.bounds):
				continue
			cut._prepare_faces()
			for side in range(cut.planes.size()):
				if not solid.bounds.intersects(cut.face_bounds[side]):
					continue
				var face := cut.faces[side]
				for plane in solid.planes:
					face = Geometry3D.clip_polygon(face, plane)
					if face.size() < 3:
						break
				if face.size() < 3:
					continue
				var into_road := -cut.planes[side].normal
				for poly in _subtract_all(face, _bounds(face), cuts, index, into_road):
					var roof := into_road.y > 0.5
					var pieces: Array[PackedVector3Array] = [poly]
					if not portals.is_empty():
						pieces = _subtract_all(poly, _bounds(poly), portals)
					for piece in pieces:
						for j in range(1, piece.size() - 1):
							if roof and house:
								HouseBuilder.slate_tri(out, piece[0], piece[j], piece[j + 1], HouseBuilder.roof_tint(building))
							else:
								_add_cap(out, piece[0], piece[j], piece[j + 1], into_road,
									BuildingBuilder.roof_color_for(building, color) if roof else wall_colour,
									Vector2(-1.0, seed) if roof else wall_uv2, scale)


# Garage openings cut the original facade during extrusion. Keep them clear
# when a road cut adds a new face against that building.
static func _portal_prisms(openings: Array, base: float) -> Array[Prism]:
	var portals: Array[Prism] = []
	for opening: BuildingBuilder.Opening in openings:
		if opening.top <= base:
			continue
		var strip := TerrainBuilder.strip_rect({
			"a": opening.start - opening.along * opening.approach,
			"b": opening.start + opening.along * opening.length,
			"half": opening.half,
		})
		if strip.size() != 4:
			continue
		var a := Vector3(strip[0].x, base, strip[0].y)
		var b := Vector3(strip[1].x, base, strip[1].y)
		var c := Vector3(strip[2].x, base, strip[2].y)
		var d := Vector3(strip[3].x, base, strip[3].y)
		portals.append(Prism.new(a, b, c, 0.0, opening.top - base, SIDE_GAP_M))
		portals.append(Prism.new(a, c, d, 0.0, opening.top - base, SIDE_GAP_M))
	return portals


static func _add_cap(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3,
		c: Vector3, into_road: Vector3, color: Color, uv2: Vector2, scale: Vector2) -> void:
	var front := (c - a).cross(b - a)
	if front.length_squared() <= MIN_FACE_AREA_SQUARED:
		return
	if front.dot(into_road) < 0.0:
		var swap := b
		b = c
		c = swap
	var along := Vector3(into_road.z, 0.0, -into_road.x).normalized()
	if absf(into_road.y) > 0.5:
		out.add_triangle_uv(a, b, c, color, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), uv2)
	else:
		out.add_triangle_uv(a, b, c, color, Vector2(a.dot(along), a.y) * scale,
			Vector2(b.dot(along), b.y) * scale, Vector2(c.dot(along), c.y) * scale, uv2)
