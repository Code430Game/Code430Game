extends GdUnitTestSuite
## Vehicle clearance on a sloped fixture and on the released Ottawa district set.

const DISTRICTS := ["code430.ottawa-centretown", "code430.ottawa-glebe", "code430.ottawa-hintonburg"]
const ALBERT := "w76423452.0"
const STATION := "w668491623.0"
const ALBERT_MARKER := Vector2(-2112.3, 1190.1)


class Audit:
	# Clip each collision triangle to the road cross-section in barycentric
	# coordinates. This checks the whole face, including when every vertex is outside.
	# Exclude a 25 mm band inside exposed edges (those without a reverse edge) to
	# allow walls flush with the ribbon. The cutter pads the ribbon by up to 10 mm.
	const CELL_M := 32.0
	const EDGE_MARGIN_M := 0.025
	const HEIGHT_EPSILON_M := 0.003
	const CLEARANCE_M := 2.5
	var cells: Dictionary[Vector2i, Array] = {}

	class Boundary:
		var section: Section
		var margin_axis: int

	class Section:
		var source: RoadMeshBuilder.SurfaceSource
		var a: Vector3
		var u: Vector3
		var v: Vector3
		var inverse_det: float
		var margin: Vector3
		var bounds: AABB

	func _init(roads: RoadMeshBuilder.Result) -> void:
		var boundaries: Dictionary[Vector3, Dictionary] = {}
		for chunks: Dictionary in [roads.roads, roads.junctions]:
			for mesh: RoadMeshBuilder.ChunkTriangles in chunks.values():
				var source: RoadMeshBuilder.SurfaceSource
				for i in range(0, mesh.vertices.size(), 3):
					source = mesh.road_surfaces.get(i, source)
					var a := mesh.vertices[i]
					var b := mesh.vertices[i + 1]
					var c := mesh.vertices[i + 2]
					var u := b - a
					var v := c - a
					var det := u.x * v.z - u.z * v.x
					if absf(det) < 1e-8:
						continue
					var section := Section.new()
					section.source = source
					section.a = a
					section.u = u
					section.v = v
					section.inverse_det = 1.0 / det
					section.margin = Vector3(Vector2(v.x, v.z).length(), Vector2(u.x, u.z).length(),
						Vector2(c.x - b.x, c.z - b.z).length()) * (EDGE_MARGIN_M / absf(det))
					if det > 0.0:
						_mark_boundary(boundaries, a, b, section, 1)
						_mark_boundary(boundaries, b, c, section, 2)
						_mark_boundary(boundaries, c, a, section, 0)
					else:
						_mark_boundary(boundaries, b, a, section, 1)
						_mark_boundary(boundaries, c, b, section, 2)
						_mark_boundary(boundaries, a, c, section, 0)
					section.bounds = AABB(a, Vector3.ZERO).expand(b).expand(c)
					section.bounds.size.y += CLEARANCE_M
					var low := _cell(section.bounds.position)
					var high := _cell(section.bounds.end)
					for x in range(low.x, high.x + 1):
						for z in range(low.y, high.y + 1):
							var cell := Vector2i(x, z)
							if not cells.has(cell):
								cells[cell] = []
							cells[cell].append(section)

	static func _mark_boundary(boundaries: Dictionary[Vector3, Dictionary], a: Vector3, b: Vector3,
			section: Section, axis: int) -> void:
		var reverse: Boundary = boundaries.get(b, {}).get(a)
		if reverse != null:
			# The shared diagonal of two road triangles is inside the ribbon.
			section.margin[axis] = 0.0
			reverse.section.margin[reverse.margin_axis] = 0.0
		if not boundaries.has(a):
			boundaries[a] = {}
		var edge := Boundary.new()
		edge.section = section
		edge.margin_axis = axis
		boundaries[a][b] = edge

	static func _cell(p: Vector3) -> Vector2i:
		return Vector2i(floori(p.x / CELL_M), floori(p.z / CELL_M))

	static func _road_coordinates(p: Vector3, section: Section) -> Vector3:
		var d := p - section.a
		var s := (d.x * section.v.z - d.z * section.v.x) * section.inverse_det
		var t := (section.u.x * d.z - section.u.z * d.x) * section.inverse_det
		return Vector3(s, t, d.y - s * section.u.y - t * section.v.y)

	static func _inside(a: Vector3, b: Vector3, c: Vector3, section: Section) -> bool:
		var poly := PackedVector3Array([
			_road_coordinates(a, section), _road_coordinates(b, section), _road_coordinates(c, section),
		])
		var directions := [Vector3.RIGHT, Vector3.UP, Vector3(-1, -1, 0), Vector3.BACK, Vector3.FORWARD]
		var limits := [section.margin.x, section.margin.y, section.margin.z - 1.0,
			HEIGHT_EPSILON_M, HEIGHT_EPSILON_M - CLEARANCE_M]
		for i in range(directions.size()):
			var axis: Vector3 = directions[i]
			var limit: float = limits[i]
			var clipped := PackedVector3Array()
			for j in range(poly.size()):
				var p := poly[j]
				var q := poly[(j + 1) % poly.size()]
				var start := axis.dot(p) - limit
				var end := axis.dot(q) - limit
				if start >= 0.0:
					clipped.append(p)
				if (start >= 0.0) != (end >= 0.0):
					clipped.append(p.lerp(q, start / (start - end)))
			if clipped.size() < 3:
				return false
			poly = clipped
		for j in range(1, poly.size() - 1):
			if (poly[j] - poly[0]).cross(poly[j + 1] - poly[0]).length_squared() > 1e-12:
				return true
		return false

	## Counts each intersecting face once, even when it crosses multiple ribbons.
	func count(vertices: PackedVector3Array, through: Dictionary = {}, elevated_only: bool = false) -> Vector2i:
		var hits := Vector2i.ZERO
		for i in range(0, vertices.size(), 3):
			var a := vertices[i]
			var b := vertices[i + 1]
			var c := vertices[i + 2]
			var bounds := AABB(a, Vector3.ZERO).expand(b).expand(c)
			var low := _cell(bounds.position)
			var high := _cell(bounds.end)
			var elevated := false
			var ground := false
			for x in range(low.x, high.x + 1):
				for z in range(low.y, high.y + 1):
					for section: Section in cells.get(Vector2i(x, z), []):
						var source := section.source
						var record := not source.elevated and source.road_class in ["primary", "secondary"] and not through.has(source.id)
						if source.elevated and elevated or not source.elevated and (elevated_only or ground and not record):
							continue
						if not section.bounds.intersects(bounds) or not _inside(a, b, c, section):
							continue
						if source.elevated:
							elevated = true
						else:
							ground = true
							if record:
								through[source.id] = true
			hits += Vector2i(int(elevated), int(ground))
		return hits


func _rectangle(id: String, ground: float, height: float, along: float,
		half_width: float = 10.0, half_depth: float = 12.0) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.id = id
	b.kind = "shed"
	b.ground_y = ground
	b.height_m = height
	b.roof_shape = "flat"
	var ring := PackedVector2Array([
		Vector2(along - half_width, 20.0 - half_depth), Vector2(along + half_width, 20.0 - half_depth),
		Vector2(along + half_width, 20.0 + half_depth), Vector2(along - half_width, 20.0 + half_depth),
	])
	b.rings.append(ring)
	b.roof_vertices = ring
	b.roof_triangles = PackedInt32Array([0, 1, 2, 0, 2, 3])
	return b


func _sloped_road(road_class: String, bridge: bool, layer: int = 0) -> RoadMeshBuilder.Result:
	var graph := RoadGraph.new()
	var edge := RoadGraph.RoadEdge.new()
	edge.id = "fixture"
	edge.from_node = "west"
	edge.to_node = "east"
	edge.road_class = road_class
	edge.bridge = bridge
	edge.layer = layer
	edge.width_m = 8.0
	edge.polyline = PackedVector3Array([Vector3(0, 10, 20), Vector3(120, 12, 20)])
	graph.edges[edge.id] = edge
	graph.nodes[edge.from_node] = RoadGraph.RoadNode.new()
	graph.nodes[edge.to_node] = RoadGraph.RoadNode.new()
	return RoadMeshBuilder.build(graph, {})


func _junction_roads(south_layer: int) -> RoadMeshBuilder.Result:
	var centre: Array[float] = [30.0, 10.0, 20.0]
	var nodes: Array[Dictionary] = [{"id": "centre", "position": centre}]
	var edges: Array[Dictionary] = []
	for arm: Array in [["west", [0.0, 10.0, 20.0], 1], ["east", [60.0, 10.0, 20.0], 1],
			["south", [30.0, 10.0, 50.0], south_layer]]:
		nodes.append({"id": arm[0], "position": arm[1], "junction_type": "dead_end"})
		edges.append({
			"id": arm[0], "from": "centre", "to": arm[0], "polyline": [centre, arm[1]],
			"class": "residential", "lanes_forward": 1, "lanes_backward": 1,
			"oneway": false, "speed_kph": 40, "width_m": 8.0, "layer": arm[2],
			"bridge": false, "tunnel": false, "name": "", "osm_way_id": 0, "length_m": 30.0,
		})
	var graph := RoadGraph.from_dict({"nodes": nodes, "edges": edges})
	return RoadMeshBuilder.build(graph, JunctionBuilder.build_all(graph))


func test_clearance_cuts_a_sloped_crossing_and_keeps_separated_buildings() -> void:
	var roads := _sloped_road("residential", true)
	var audit := Audit.new(roads)
	var clearance := BuildingRoadClearance.new(roads)
	var deck_crossing := _rectangle("crossing", 9.0, 6.0, 20.0)
	var roof_in_the_road := _rectangle("roof", 8.0, 3.0, 50.0)
	var canopy := _rectangle("canopy", 11.0, 6.0, 80.0)
	canopy.kind = "roof"
	# Move two canopy posts into the road while keeping the overhead slab clear.
	var canopy_ring := canopy.rings[0]
	canopy_ring[0].y = 19.0
	canopy_ring[1].y = 19.0
	canopy_ring[2].y = 35.0
	canopy_ring[3].y = 35.0
	canopy.rings[0] = canopy_ring
	canopy.roof_vertices = canopy_ring
	var below := _rectangle("below", 5.0, 3.0, 105.0)
	var buildings: Array[BuildingBuilder.Building] = [deck_crossing, roof_in_the_road, canopy, below]
	var original: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build(buildings)["lod0"][Vector2i.ZERO]
	assert_int(audit.count(original.vertices).x).is_greater(0)
	var clear := BuildingBuilder.build(buildings, {}, clearance)
	for lod: String in ["lod0", "lod1"]:
		var mesh: RoadMeshBuilder.ChunkTriangles = clear[lod][Vector2i.ZERO]
		assert_int(audit.count(mesh.vertices).x).is_equal(0)
		# The station-like shed still has its full-height wing and a roof below the deck.
		assert_float(_roof_at(mesh.vertices, Vector2(18, 10))).is_equal_approx(15.0, 0.01)
		assert_float(_roof_at(mesh.vertices, Vector2(18, 20))).is_equal_approx(10.31, 0.02)
		assert_float(_roof_at(mesh.vertices, Vector2(50, 20))).is_equal_approx(10.84, 0.02)
		assert_float(_roof_at(mesh.vertices, Vector2(80, 20))).is_equal_approx(17.0, 0.01)
		assert_float(_roof_at(mesh.vertices, Vector2(105, 20))).is_equal_approx(8.0, 0.01)


## Checks that the low-building rule removes the entire roof over the deck.
func test_narrow_gabled_roof_opens_to_the_sky_over_the_deck() -> void:
	var house := _rectangle("gable", 6.0, 6.0, 20.0, 2.0)
	house.kind = "detached"
	house.roof_shape = "gabled"
	# The ridge at 13.4 m qualifies for the low-building cut, but the 16.5 m bounds do not.
	assert_float(_roof_at(_faces_for(house, {}), Vector2(20, 20))).is_equal_approx(13.4, 0.001)
	var clearance := BuildingRoadClearance.new(_sloped_road("residential", true))
	var faces := _faces_for(house, {}, clearance)
	assert_float(_roof_at(faces, Vector2(20, 10))).is_equal_approx(13.4, 0.001)
	# The whole house is inside the road's x span. Clip each face to the ribbon's z span.
	var highest_above_deck := -INF
	for i in range(0, faces.size(), 3):
		var overlap := Geometry3D.clip_polygon(faces.slice(i, i + 3), Plane(Vector3.FORWARD, -16.0))
		if overlap.is_empty():
			continue
		overlap = Geometry3D.clip_polygon(overlap, Plane(Vector3.BACK, 24.0))
		for vertex: Vector3 in overlap:
			var deck_y := 10.0 + vertex.x / 60.0 + RoadMeshBuilder.SURFACE_LIFT_M
			highest_above_deck = maxf(highest_above_deck, vertex.y - deck_y)
	assert_float(highest_above_deck).is_less(0.0)


func test_textured_cut_caps_keep_the_wall_tint_and_seed() -> void:
	var b := _rectangle("tinted", 0.0, 20.0, 20.0)
	b.kind = "office"
	b.facade = BuildingBuilder.Facade.new()
	b.facade.style = "office_precast"
	b.facade.variant = 7
	b.facade.colour = Color.CORNFLOWER_BLUE
	var clearance := BuildingRoadClearance.new(_sloped_road("residential", true))
	var built := BuildingBuilder.build([b], {}, clearance, FacadeTiler.new([b]))
	var faces: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
	var wall_flag := BuildingBuilder.KIT_WALL_FLAG + FacadeTiler.wall_texture(b.facade)
	var normal_seed := INF
	var cap_indices := PackedInt32Array()
	for i: int in range(0, faces.vertices.size(), 3):
		if int(faces.uv2s[i].x) != wall_flag:
			continue
		var a := faces.vertices[i]
		var q := faces.vertices[i + 1]
		var c := faces.vertices[i + 2]
		# The cut's side walls are inside the footprint and run along the road.
		if a.z > 9.0 and a.z < 31.0 and is_equal_approx(a.z, q.z) and is_equal_approx(a.z, c.z):
			cap_indices.append(i)
		elif is_equal_approx(a.z, 8.0):
			normal_seed = faces.uv2s[i].y
	assert_bool(is_finite(normal_seed)).is_true()
	assert_int(cap_indices.size()).is_greater(0)
	for i: int in cap_indices:
		assert_that(faces.colors[i]).is_equal(b.facade.colour)
		assert_float(faces.uv2s[i].y).is_equal_approx(normal_seed, 0.001)
		assert_float(faces.uv2s[i].y).is_greater_equal(BuildingBuilder.FACADE_TINT_FLAG)


func test_house_road_cut_slate_caps_have_upward_winding_and_normals() -> void:
	var house := _rectangle("slate-under-deck", 9.0, 6.0, 20.0)
	house.kind = "house"
	var clearance := BuildingRoadClearance.new(_sloped_road("residential", true))
	var faces: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build([house], {}, clearance)["lod0"][Vector2i.ZERO]
	var arrays: Array = FacadeTiler.pack_walls(faces)[0]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var live_normals: PackedVector3Array = BuildingBuilder.to_mesh(faces).surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var cap_area := 0.0
	for i: int in range(0, faces.vertices.size(), 3):
		if faces.uv2s[i].x != BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE:
			continue
		var a := faces.vertices[i]
		var b := faces.vertices[i + 1]
		var c := faces.vertices[i + 2]
		if maxf(a.y, maxf(b.y, c.y)) >= house.ground_y + house.height_m:
			continue
		var cross := (c - a).cross(b - a)
		assert_float(cross.y).is_greater(0)
		for j: int in range(i, i + 3):
			assert_float(cross.normalized().dot(normals[j])).is_greater(0.999)
			assert_float(cross.normalized().dot(live_normals[j])).is_greater(0.999)
		cap_area += cross.y * 0.5
	assert_float(cap_area).is_greater(0.0)


func test_road_dressing_keeps_windows_above_a_tunnel_but_omits_them_above_an_open_cut() -> void:
	var clearance := BuildingRoadClearance.new(_sloped_road("residential", true))
	for height: float in [20.0, 15.0]:
		var b := _rectangle("road_windows", 0.0, height, 20.0)
		b.kind = "office"
		b.levels = 8.0
		b.facade = BuildingBuilder.Facade.new()
		b.facade.style = "office_precast"
		var built := BuildingBuilder.build([b], {}, clearance, FacadeTiler.new([b]))
		var faces: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
		var above := 0
		var elsewhere := 0
		for i: int in range(0, faces.vertices.size(), 3):
			if int(faces.uv2s[i].x) < FacadeWindows.PANE_FLAG:
				continue
			var centre := (faces.vertices[i] + faces.vertices[i + 1] + faces.vertices[i + 2]) / 3.0
			if centre.z > 17.0 and centre.z < 23.0:
				assert_bool(centre.y < 10.0 or centre.y > 13.0).is_true()
				if centre.y > 13.0:
					above += 1
			elif centre.y > 13.0:
				elsewhere += 1
		assert_int(elsewhere).is_greater(0)
		if height == 20.0:
			assert_int(above).is_greater(0)
		else:
			assert_int(above).is_equal(0)


## Checks that a positive layer alone cuts a crossing in both building LODs.
func test_layer_only_road_cuts_both_lods() -> void:
	var shed := _rectangle("layer_crossing", 9.0, 6.0, 20.0)
	var clearance := BuildingRoadClearance.new(_sloped_road("residential", false, 1))
	var original := BuildingBuilder.build([shed])
	var cut := BuildingBuilder.build([shed], {}, clearance)
	for lod: String in ["lod0", "lod1"]:
		var uncut_mesh: RoadMeshBuilder.ChunkTriangles = original[lod][Vector2i.ZERO]
		var cut_mesh: RoadMeshBuilder.ChunkTriangles = cut[lod][Vector2i.ZERO]
		assert_float(_roof_at(uncut_mesh.vertices, Vector2(18, 20))).is_equal_approx(15.0, 0.001)
		assert_float(_roof_at(cut_mesh.vertices, Vector2(18, 20))).is_equal_approx(10.31, 0.002)


## Checks that a junction cuts buildings only when all approaches are elevated.
func test_junction_clearance_requires_all_approaches_to_be_elevated() -> void:
	# This footprint sits inside the junction, away from the trimmed approach ribbons.
	var shed := _rectangle("junction_crossing", 8.0, 4.0, 30.0, 2.0, 2.0)
	var probe := Vector2(30.5, 20.5)
	var original := _faces_for(shed, {})
	assert_float(_roof_at(original, probe)).is_equal_approx(12.0, 0.001)
	var elevated := _junction_roads(1)
	assert_int(elevated.junctions_built).is_equal(1)
	var cut := _faces_for(shed, {}, BuildingRoadClearance.new(elevated))
	assert_float(_roof_at(cut, probe)).is_equal_approx(10.01, 0.002)
	var mixed := _junction_roads(0)
	assert_int(mixed.junctions_built).is_equal(1)
	assert_bool(_faces_for(shed, {}, BuildingRoadClearance.new(mixed)) == original).is_true()


## Checks the audit's exclusion band with wall faces just inside an exposed road edge.
func test_audit_excludes_the_exposed_edge_band() -> void:
	var audit := Audit.new(_sloped_road("residential", true))
	var deck_y := 10.5 + RoadMeshBuilder.SURFACE_LIFT_M
	for sample: Array in [[0.015, 0], [0.030, 1]]:
		var z := 16.0 + float(sample[0])
		var face := PackedVector3Array([
			Vector3(30, deck_y + 0.5, z), Vector3(30, deck_y + 1.0, z),
			Vector3(33, deck_y + 0.55, z),
		])
		assert_int(audit.count(face).x).is_equal(int(sample[1]))


func test_ground_level_driveway_and_parking_aisle_keep_the_house_intact() -> void:
	var house := _rectangle("house", 10.3, 6.0, 20.0)
	house.kind = "detached"
	var original := _faces_for(house, {})
	for road_class: String in ["service", "parking", "secondary"]:
		var roads := _sloped_road(road_class, false)
		assert_int(Audit.new(roads).count(original).y).is_greater(0)
		var clearance := BuildingRoadClearance.new(roads)
		assert_bool(_faces_for(house, {}, clearance) == original).is_true()


func _roof_at(vertices: PackedVector3Array, point: Vector2) -> float:
	var roof := -INF
	for i in range(0, vertices.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(Vector3(point.x, 100, point.y),
			Vector3(point.x, -100, point.y), vertices[i], vertices[i + 1], vertices[i + 2])
		if hit != null:
			var p: Vector3 = hit
			roof = maxf(roof, p.y)
	return roof


@warning_ignore("unused_parameter")
func test_ottawa_road_clearance_and_albert_lane_probes(timeout := 60000) -> void:
	var dirs := PackedStringArray()
	for id: String in DISTRICTS:
		dirs.append(PackLocator.find_pack(id))
	var pack := MapPack.new()
	assert_bool(pack.load_districts(dirs)).is_true()
	var audit := Audit.new(pack.road_meshes)
	var openings := GarageBuilder.facade_openings(pack.garages, pack.buildings)
	var clearance := BuildingRoadClearance.new(pack.road_meshes)
	var before_buildings := Vector2i.ZERO
	var after_buildings := Vector2i.ZERO
	var before_faces := Vector2i.ZERO
	var after_faces := Vector2i.ZERO
	var changed: Array[Dictionary] = []
	var reported_overlaps := ["w479743350.0", "w483731607.0", "w236995755.0", "w479797724.0", "w977669372.0"]
	for b in pack.buildings:
		var raw := _faces_for(b, openings)
		var through := {}
		var before := audit.count(raw, through)
		before_buildings += _has_hits(before)
		before_faces += before
		var built := _faces_for(b, openings, clearance)
		if reported_overlaps.has(b.id):
			assert_bool(built == raw).override_failure_message("%s changed at a ground-level overlap" % b.id).is_true()
			reported_overlaps.erase(b.id)
		var after := before
		if built != raw:
			after = audit.count(built)
			changed.append({"id": b.id, "at": b.centroid(), "faces": before.x, "built": built.size() / 3})
		for id: String in through:
			var at := b.centroid()
			print("Ottawa through-road overlap %s %s %.2f %.2f" % [b.id, id, at.x, at.y])
		after_buildings += _has_hits(after)
		after_faces += after
	print("Ottawa elevated (buildings, faces) before (%d, %d) after (%d, %d)"
		% [before_buildings.x, before_faces.x, after_buildings.x, after_faces.x])
	print("Ottawa ground (buildings, faces) before (%d, %d) after (%d, %d)"
		% [before_buildings.y, before_faces.y, after_buildings.y, after_faces.y])
	changed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["faces"] > b["faces"] if a["faces"] != b["faces"] else a["id"] < b["id"])
	print("Ottawa buildings cut: %d" % changed.size())
	for i in range(mini(10, changed.size())):
		var row := changed[i]
		var at: Vector2 = row["at"]
		print("Ottawa cut %s %.2f %.2f %d %d" % [row["id"], at.x, at.y, row["faces"], row["built"]])
	var chunk_hits := 0
	for mesh: RoadMeshBuilder.ChunkTriangles in pack.building_chunks["lod0"].values():
		chunk_hits += audit.count(mesh.vertices, {}, true).x
	# Zero covers the audited interior, excluding the 25 mm band inside exposed edges.
	assert_int(after_faces.x).is_equal(0)
	assert_int(chunk_hits).is_equal(0)
	assert_array(reported_overlaps).is_empty()
	await _check_albert(pack)


func _faces_for(b: BuildingBuilder.Building, openings: Dictionary,
		clearance: BuildingRoadClearance = null) -> PackedVector3Array:
	var chunks: Dictionary = BuildingBuilder.build([b], openings, clearance)["lod0"]
	if chunks.is_empty():
		return PackedVector3Array()
	var mesh: RoadMeshBuilder.ChunkTriangles = chunks.values()[0]
	return mesh.vertices


func _has_hits(faces: Vector2i) -> Vector2i:
	return Vector2i(int(faces.x > 0), int(faces.y > 0))


func _check_albert(pack: MapPack) -> void:
	var edge: RoadGraph.RoadEdge = pack.graph.edges[ALBERT]
	var a := edge.polyline[1]
	var b := edge.polyline[2]
	var along := Vector2(b.x - a.x, b.z - a.z)
	var fraction := (ALBERT_MARKER - Vector2(a.x, a.z)).dot(along) / along.length_squared()
	var centre := a.lerp(b, fraction)
	var direction := along.normalized()
	var across := Vector3(-direction.y, 0.0, direction.x)
	var toward_shed := Vector3(-direction.x, 0.0, -direction.y)
	var bodies: Array[Mesh] = []
	for building in pack.buildings:
		if building.id != STATION:
			continue
		var chunk := RoadGeometry.chunk_of(Vector3(building.centroid().x, 0.0, building.centroid().y))
		var mesh: RoadMeshBuilder.ChunkTriangles = pack.building_chunks["lod0"][chunk]
		bodies.append(mesh.to_mesh())
		assert_float(_roof_at(mesh.vertices, Vector2(-2150.0, 1184.0))).is_equal_approx(64.75, 0.01)
	assert_int(bodies.size()).is_equal(1)
	var body := MapPack.build_collision(bodies)
	add_child(auto_free(body))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := body.get_world_3d().direct_space_state
	for offset: float in [-5.25, -1.75, 1.75, 5.25]:
		var start := centre + across * offset + Vector3.UP * 0.5
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, start + toward_shed * 20.0))
		assert_bool(hit.is_empty()).override_failure_message("Albert Street lane %+.2f m hit a building: %s" % [offset, hit]).is_true()
