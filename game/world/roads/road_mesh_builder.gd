class_name RoadMeshBuilder
extends RefCounted
## Builds road ribbons and junction polygons as triangle lists grouped by chunk.
##
## Approach: each edge is trimmed at its junctions, split at chunk boundaries,
## then extruded to a ribbon using mitered normals. Every quad goes into the
## chunk of its midpoint; shared vertices are bit-identical so chunk seams are
## watertight. Junction polygons are triangulated and go to the node's chunk.

const SURFACE_LIFT_M := 0.02
## When a road changes width at a pass-through node (lane count changes), the wider
## side narrows to the neighbour's width over this distance instead of stepping.
const TAPER_MIN_M := 25.0
const TAPER_MAX_M := 80.0
const TAPER_SLOW_KPH := 50.0
const TAPER_FAST_KPH := 100.0
## Links (ramps) sit this much lower than other roads, so where a ramp's ribbon overlaps the road
## it leaves or joins, the through road's surface and markings win, and the overlap does not
## z-fight. (Until 2026-10-07 links sat higher, which laid the ramp over the motorway.)
const LINK_UNDER_M := 0.015
const LOD1_TOLERANCE_M := 1.5

const CLASS_COLORS := {
	"motorway": Color(0.22, 0.22, 0.24),
	"motorway_link": Color(0.26, 0.26, 0.28),
	"trunk": Color(0.24, 0.24, 0.26),
	"trunk_link": Color(0.27, 0.27, 0.29),
	"primary": Color(0.30, 0.30, 0.32),
	"primary_link": Color(0.32, 0.32, 0.34),
	"secondary": Color(0.34, 0.34, 0.36),
	"secondary_link": Color(0.35, 0.35, 0.37),
	"tertiary": Color(0.37, 0.37, 0.39),
	"tertiary_link": Color(0.38, 0.38, 0.40),
	"unclassified": Color(0.40, 0.40, 0.42),
	"residential": Color(0.42, 0.42, 0.44),
	"living_street": Color(0.46, 0.44, 0.42),
	"raceway": Color(0.25, 0.25, 0.27),
	"service": Color(0.48, 0.48, 0.48),
	"parking": Color(0.36, 0.36, 0.37),  # near the lot asphalt, so aisles do not read as pale stripes
}
const JUNCTION_COLOR := Color(0.33, 0.33, 0.35)
## Paved gores (add-road-shoulders 1.4) sit under the ribbons they meet, ramps included, so their
## overlap with the road edges never z-fights; asphalt like the ramp beside them.
const GORE_LIFT_M := -0.005
const GORE_COLOR := Color(0.25, 0.25, 0.27)


## Source of a contiguous run of near pavement triangles.
class SurfaceSource:
	var id: String
	var road_class: String
	var elevated: bool

	func _init(source_id: String, source_class: String, is_elevated: bool) -> void:
		id = source_id
		road_class = source_class
		elevated = is_elevated


## Accumulates triangles for one chunk.
class ChunkTriangles:
	extends RefCounted
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()  # optional, same length as vertices when used
	var uv2s := PackedVector2Array()
	# Vertex offset -> source, in emission order. Only near road meshes mark runs.
	var road_surfaces: Dictionary[int, SurfaceSource] = {}
	var _last_surface: SurfaceSource

	## Marks the source of the following pavement faces before they are appended.
	func mark_road_surface(source: SurfaceSource) -> void:
		if source != null and source != _last_surface:
			road_surfaces[vertices.size()] = source
			_last_surface = source

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		colors.append(color)
		colors.append(color)
		colors.append(color)
		if uvs.size() > 0:
			_pad_uvs()

	## Triangle with per-vertex UV (metres) and a shared UV2 (treatment, seed).
	func add_triangle_uv(a: Vector3, b: Vector3, c: Vector3, color: Color, ua: Vector2, ub: Vector2, uc: Vector2, uv2: Vector2) -> void:
		_pad_uvs()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		for i in range(3):
			colors.append(color)
			uv2s.append(uv2)
		uvs.append(ua)
		uvs.append(ub)
		uvs.append(uc)

	## Brings the UV arrays up to the vertex count with placeholders (plain triangles added earlier).
	func _pad_uvs() -> void:
		while uvs.size() < vertices.size():
			uvs.append(Vector2.ZERO)
			uv2s.append(Vector2(-1.0, 0.0))

	func add_quad(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, color: Color) -> void:
		add_triangle(a0, b0, a1, color)
		add_triangle(a1, b0, b1, color)

	func is_empty() -> bool:
		return vertices.size() == 0

	## Actual footprint in world coordinates, including faces that overhang a chunk boundary.
	func xz_bounds() -> Rect2:
		if vertices.is_empty():
			return Rect2()
		var box := Rect2(Vector2(vertices[0].x, vertices[0].z), Vector2.ZERO)
		for p: Vector3 in vertices:
			box = box.expand(Vector2(p.x, p.z))
		return box


	## Builds an ArrayMesh with generated normals.
	func to_mesh() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var with_uv := uvs.size() == vertices.size()
		for i in range(vertices.size()):
			st.set_color(colors[i])
			if with_uv:
				st.set_uv(uvs[i])
				st.set_uv2(uv2s[i])
			st.add_vertex(vertices[i])
		st.generate_normals()
		return st.commit()


## Result of a build: chunk -> ChunkTriangles, plus counters.
class Result:
	extends RefCounted
	var roads: Dictionary = {}  # Vector2i -> ChunkTriangles (LOD0)
	var roads_lod1: Dictionary = {}
	var junctions: Dictionary = {}  # Vector2i -> ChunkTriangles
	var edges_built: int = 0
	var edges_skipped_inside_junctions: int = 0
	var junctions_built: int = 0
	var junctions_fallback: int = 0

	var _pavement_mutex := Mutex.new()
	var _pavement_entries: Array[Array] = []
	var _has_pavement_entries := false

	## Returns completed LOD0 buckets meeting these world bounds, in build order.
	func pavement_buckets_in(bounds: Rect2) -> Array[ChunkTriangles]:
		# Multiple streaming workers can request the first generated chunk together.
		_pavement_mutex.lock()
		if not _has_pavement_entries:
			for buckets: Dictionary in [roads, junctions]:
				for bucket: ChunkTriangles in buckets.values():
					if not bucket.is_empty():
						_pavement_entries.append([bucket.xz_bounds(), bucket])
			_has_pavement_entries = true
		_pavement_mutex.unlock()

		var candidates: Array[ChunkTriangles] = []
		for entry: Array in _pavement_entries:
			var footprint: Rect2 = entry[0]
			if footprint.intersects(bounds):
				candidates.append(entry[1])
		return candidates


	func get_bucket(dict: Dictionary, chunk: Vector2i) -> ChunkTriangles:
		if not dict.has(chunk):
			dict[chunk] = ChunkTriangles.new()
		return dict[chunk]


## Builds everything for a graph. `junctions` comes from JunctionBuilder.build_all.
static func build(graph: RoadGraph, junctions: Dictionary) -> Result:
	var result := Result.new()
	for eid in graph.sorted_edge_ids():
		var edge: RoadGraph.RoadEdge = graph.edges[eid]
		var trim_start := 0.0
		var trim_end := 0.0
		if junctions.has(edge.from_node):
			trim_start = junctions[edge.from_node].trims.get(eid, 0.0)
		if junctions.has(edge.to_node):
			trim_end = junctions[edge.to_node].trims.get(eid, 0.0)
		var pl := RoadGeometry.trim(edge.polyline, trim_start, trim_end)
		if pl.size() < 2:
			result.edges_skipped_inside_junctions += 1
			continue
		var dir_start := continuation_dir(graph, edge, edge.from_node, junctions)
		var dir_end := continuation_dir(graph, edge, edge.to_node, junctions)
		var color: Color = CLASS_COLORS.get(edge.road_class, Color(0.5, 0.5, 0.5))
		var lift := surface_lift(edge)
		var taper := taper_for(graph, edge, junctions)
		var lod1 := RoadGeometry.simplify(pl, LOD1_TOLERANCE_M)
		if float(taper["start"]) >= 0.0 or float(taper["end"]) >= 0.0:
			pl = RoadGeometry.densify_ends(pl, taper["length"], 5.0)
			lod1 = RoadGeometry.densify_ends(lod1, taper["length"], INF)
		var source := SurfaceSource.new(eid, edge.road_class, _is_elevated(edge))
		_extrude(RoadGeometry.split_at_chunk_bounds(pl), edge.width_m * 0.5, dir_start, dir_end, color, lift, result.roads, result, taper, source)
		_extrude(RoadGeometry.split_at_chunk_bounds(lod1), edge.width_m * 0.5, dir_start, dir_end, color, lift, result.roads_lod1, result, taper)
		result.edges_built += 1
	for nid in junctions.keys():
		var j: JunctionBuilder.Junction = junctions[nid]
		var incident := graph.incident(nid)
		var elevated := not incident.is_empty()
		for eid: String in incident:
			elevated = elevated and _is_elevated(graph.edges[eid])
		_add_junction(j, result, SurfaceSource.new(nid, j.dominant_class, elevated))
	for gore: Dictionary in graph.gores:
		_add_gore(gore["points"], gore["half_m"], result.roads, result,
			SurfaceSource.new(gore["id"], "gore", false))
		_add_gore(gore["points"], gore["half_m"], result.roads_lod1, result)
	return result


static func _is_elevated(edge: RoadGraph.RoadEdge) -> bool:
	return edge.bridge or edge.layer > 0


## True for ramps (`*_link` classes): their ribbons and markings give way to the road they meet.
static func is_link(edge: RoadGraph.RoadEdge) -> bool:
	return edge.road_class.ends_with("_link")


## How far an edge's ribbon sits above its polyline: links lower than the roads they meet.
static func surface_lift(edge: RoadGraph.RoadEdge) -> float:
	return SURFACE_LIFT_M - (LINK_UNDER_M if is_link(edge) else 0.0)


## A paved gore: a strip with its own half-width at each point, split at chunk bounds like a ribbon.
static func _add_gore(points: PackedVector3Array, half_m: PackedFloat32Array, buckets: Dictionary,
		result: Result, source: SurfaceSource = null) -> void:
	if points.size() < 2:
		return
	var normals := RoadGeometry.miter_normals(points)
	for i in range(points.size() - 1):
		var a := points[i] + Vector3(0.0, GORE_LIFT_M, 0.0)
		var b := points[i + 1] + Vector3(0.0, GORE_LIFT_M, 0.0)
		var na := normals[i] * half_m[i]
		var nb := normals[i + 1] * half_m[i + 1]
		var bucket := result.get_bucket(buckets, RoadGeometry.chunk_of_segment(points[i], points[i + 1]))
		bucket.mark_road_surface(source)
		bucket.add_quad(a - Vector3(na.x, 0.0, na.y), a + Vector3(na.x, 0.0, na.y), b - Vector3(nb.x, 0.0, nb.y), b + Vector3(nb.x, 0.0, nb.y), GORE_COLOR)


## Nominal taper length in metres for a road's speed, before the half-edge cap.
static func taper_length_for_speed(speed_kph: float) -> float:
	var weight := clampf(inverse_lerp(TAPER_SLOW_KPH, TAPER_FAST_KPH, speed_kph), 0.0, 1.0)
	return lerpf(TAPER_MIN_M, TAPER_MAX_M, weight)


## Nominal taper length and end half-width targets. A target of -1 means no taper.
static func taper_for(graph: RoadGraph, edge: RoadGraph.RoadEdge, junctions: Dictionary) -> Dictionary:
	var out := {"start": -1.0, "end": -1.0, "length": taper_length_for_speed(edge.speed_kph)}
	for side in ["start", "end"]:
		var node_id := edge.from_node if side == "start" else edge.to_node
		if junctions.has(node_id):
			continue
		var partner := partner_across(graph, edge, node_id)
		if partner == "":
			continue
		var other: RoadGraph.RoadEdge = graph.edges[partner]
		if other.width_m < edge.width_m - 0.05:
			out[side] = other.width_m * 0.5
	return out


## The edge continuing beyond `node_id`: the only other edge at a pass-through node, or the
## through partner at a fork or merge. "" when there is none (junctions, dead ends, the ramp).
static func partner_across(graph: RoadGraph, edge: RoadGraph.RoadEdge, node_id: String) -> String:
	if graph.degree(node_id) == 2:
		for other_id in graph.incident(node_id):
			if other_id != edge.id:
				return other_id
		return ""
	return graph.through_partner(edge, node_id)


## Half width at `distance` metres from the start of a polyline of `total` length, with tapers.
static func half_width_at(base: float, distance: float, total: float, taper: Dictionary) -> float:
	var hw := base
	var start_hw: float = taper.get("start", -1.0)
	var end_hw: float = taper.get("end", -1.0)
	var taper_len := minf(taper.get("length", TAPER_MIN_M), total * 0.5)
	if start_hw >= 0.0 and distance < taper_len:
		hw = lerpf(start_hw, base, distance / taper_len)
	if end_hw >= 0.0 and total - distance < taper_len:
		hw = minf(hw, lerpf(end_hw, base, (total - distance) / taper_len))
	return hw


## Direction of the road continuing beyond a pass-through node, pointing into this edge.
static func continuation_dir(graph: RoadGraph, edge: RoadGraph.RoadEdge, node_id: String, junctions: Dictionary) -> Vector2:
	if junctions.has(node_id):
		return Vector2.ZERO
	var partner := partner_across(graph, edge, node_id)
	if partner == "":
		return Vector2.ZERO
	var other: RoadGraph.RoadEdge = graph.edges[partner]
	var away := graph.direction_from(other, node_id)  # points from node into the other edge
	var into_this := -away  # travelling along the other edge toward this node
	if edge.from_node == node_id:
		return into_this
	return -into_this  # at our end, the continuation leaves in the direction we arrive


static func _extrude(pl: PackedVector3Array, half_width: float, dir_start: Vector2, dir_end: Vector2,
		color: Color, lift: float, buckets: Dictionary, result: Result, taper: Dictionary = {},
		source: SurfaceSource = null) -> void:
	if pl.size() < 2:
		return
	var normals := RoadGeometry.miter_normals(pl, dir_start, dir_end)
	var total := RoadGeometry.length_xz(pl)
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var walked := 0.0
	for i in range(pl.size()):
		if i > 0:
			walked += Vector2(pl[i].x - pl[i - 1].x, pl[i].z - pl[i - 1].z).length()
		var hw := half_width_at(half_width, walked, total, taper) if not taper.is_empty() else half_width
		var n := normals[i] * hw
		var p := pl[i] + Vector3(0.0, lift, 0.0)
		left.append(p + Vector3(n.x, 0.0, n.y))
		right.append(p - Vector3(n.x, 0.0, n.y))
	for i in range(pl.size() - 1):
		var chunk := RoadGeometry.chunk_of_segment(pl[i], pl[i + 1])
		var bucket := result.get_bucket(buckets, chunk)
		bucket.mark_road_surface(source)
		bucket.add_quad(right[i], left[i], right[i + 1], left[i + 1], color)


static func _add_junction(j: JunctionBuilder.Junction, result: Result, source: SurfaceSource) -> void:
	var chunk := RoadGeometry.chunk_of(j.centre)
	var bucket := result.get_bucket(result.junctions, chunk)
	var color: Color = CLASS_COLORS.get(j.dominant_class, JUNCTION_COLOR)
	if _fans_from_centre(j):
		# A fan from the node at the node's height. Triangles spanning only the boundary sag
		# across a big junction on a crest (a divided crossing is 30 m wide) and the terrain
		# flattened under the roads shows through the middle.
		var centre := j.centre + Vector3(0.0, SURFACE_LIFT_M, 0.0)
		var n := j.polygon_xz.size()
		bucket.mark_road_surface(source)
		for i in range(n):
			bucket.add_triangle(centre, _lift(j, i), _lift(j, (i + 1) % n), color)
	else:
		var indices := Geometry2D.triangulate_polygon(j.polygon_xz)
		if indices.size() == 0:
			return
		bucket.mark_road_surface(source)
		_add_triangles(j, indices, bucket, color)
	result.junctions_built += 1
	if j.fallback_hull:
		result.junctions_fallback += 1


## True when every fan triangle from the node centre winds like the polygon itself, so the
## fan covers the polygon exactly once (the polygon is star-shaped seen from the node).
static func _fans_from_centre(j: JunctionBuilder.Junction) -> bool:
	var poly := j.polygon_xz
	var n := poly.size()
	if n < 3:
		return false
	var c := Vector2(j.centre.x, j.centre.z)
	var area := 0.0
	for i in range(n):
		area += poly[i].cross(poly[(i + 1) % n])
	if absf(area) < 1e-6:
		return false
	for i in range(n):
		var tri := (poly[i] - c).cross(poly[(i + 1) % n] - c)
		if tri * signf(area) <= 0.0:
			return false
	return true


static func _add_triangles(j: JunctionBuilder.Junction, indices: PackedInt32Array, bucket: ChunkTriangles, color: Color) -> void:
	for t in range(0, indices.size(), 3):
		var a := _lift(j, indices[t])
		var b := _lift(j, indices[t + 1])
		var c := _lift(j, indices[t + 2])
		# The polygon walks the node clockwise seen from above, and triangulate_polygon keeps
		# that winding, which is Godot's front face.
		bucket.add_triangle(a, b, c, color)


static func _lift(j: JunctionBuilder.Junction, i: int) -> Vector3:
	var p := j.polygon_xz[i]
	return Vector3(p.x, j.heights[i] + SURFACE_LIFT_M, p.y)
