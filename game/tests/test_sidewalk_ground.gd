extends GdUnitTestSuite

const CENTRETOWN := "code430.ottawa-centretown"
const HEIGHT_EPS_M := 0.001
const TEST_TOP := 72.0
const TRIANGLE_EPSILON := 0.00001
const DALY_CYCLEWAY_ID := "p1262999613"
const DALY_SIDEWALK_ID := "p1279520029"
const CENTRETOWN_WITHOUT_DALY_FIX := "0.7.0"

var _pack: MapPack


func before() -> void:
	_pack = SharedPacks.get_pack(CENTRETOWN)
	assert_object(_pack).is_not_null()


func test_metcalfe_walks_clear_the_embankment() -> void:
	# The east sidewalk is around 67.24 m at the curb above Metcalfe's 67.11 m
	# street grade. The terrain checks below still cover every LOD.
	for p: Vector2 in [Vector2(624.5918, 1022.288), Vector2(606.70, 1026.02)]:
		var coord := RoadGeometry.chunk_of(Vector3(p.x, 0.0, p.y))
		var chunk := auto_free(_build(coord)) as Node3D
		_assert_clear(chunk, p, 67.2, 67.6)


func test_world_exchange_walk_stays_at_street_height() -> void:
	var chunk := auto_free(_build(Vector2i(-2, -1))) as Node3D
	for p: Vector2 in [Vector2(-281.4, -151.3), Vector2(-280.565, -150.0312)]:
		_assert_clear(chunk, p, 71.1, 71.7)
	add_child(chunk)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var x := -280.565
	var z := -150.0312
	var ray := PhysicsRayQueryParameters3D.create(Vector3(x, TEST_TOP, z), Vector3(x, 60.0, z))
	var hit := chunk.get_world_3d().direct_space_state.intersect_ray(ray)
	assert_bool(hit.has("position")).is_true()
	if hit.has("position"):
		var p: Vector3 = hit["position"]
		assert_float(p.y).is_between(71.1, 71.7)

	var found := false
	for w in _pack.graph.pedestrian:
		if w.id == "p680384041":
			found = true
			for i in range(w.polyline.size() - 1):
				var a := w.polyline[i]
				var b := w.polyline[i + 1]
				var run := Vector2(a.x - b.x, a.z - b.z).length()
				assert_float(absf(a.y - b.y)).is_less_equal(run * SidewalkBuilder.MAX_WALK_GRADE + HEIGHT_EPS_M)
	assert_bool(found).is_true()


## Check the exported and loaded surfaces where the cycleway joins the Daly sidewalk.
func test_daly_cycleway_meets_the_sidewalk() -> void:
	var exported := RoadGraph.load_from_file(_pack.pack_dir.path_join("road_graph.v0.json"))
	assert_object(exported).is_not_null()
	var graphs: Array[RoadGraph] = [exported, _pack.graph]
	for graph in graphs:
		var cycleway: RoadGraph.PedestrianWay
		var sidewalk: RoadGraph.PedestrianWay
		for way in graph.pedestrian:
			if way.id == DALY_CYCLEWAY_ID:
				cycleway = way
			elif way.id == DALY_SIDEWALK_ID:
				sidewalk = way
		assert_object(cycleway).is_not_null()
		assert_object(sidewalk).is_not_null()
		var bike_end := cycleway.polyline[-1]
		var walk_end := sidewalk.polyline[0]
		assert_float(Vector2(bike_end.x - walk_end.x, bike_end.z - walk_end.z).length()).is_less_equal(HEIGHT_EPS_M)

		# The height and grade assertions require the re-exported Centretown pack.
		if _pack.manifest["version"] == CENTRETOWN_WITHOUT_DALY_FIX:
			continue
		assert_float(absf(bike_end.y - walk_end.y)).is_less_equal(HEIGHT_EPS_M)
		_assert_walk_grade(cycleway.polyline[-2], bike_end)
		_assert_walk_grade(walk_end, sidewalk.polyline[1])


func _assert_walk_grade(a: Vector3, b: Vector3) -> void:
	var run := Vector2(a.x - b.x, a.z - b.z).length()
	assert_float(run).is_greater(0.0)
	assert_float(absf(a.y - b.y)).is_less_equal(run * SidewalkBuilder.MAX_WALK_GRADE + HEIGHT_EPS_M)


## Keep the bottom of a steep walk on the open road where it meets a tunnel mouth.
func test_height_repair_keeps_a_road_contact_at_its_level() -> void:
	var graph := RoadGraph.new()
	var mouth := Vector3(0.0, 10.0, 0.0)
	var access := RoadGraph.RoadEdge.new()
	access.id = "access"
	access.width_m = 7.0
	access.road_class = "service"
	access.polyline = PackedVector3Array([mouth, Vector3(0.0, 10.0, 20.0)])
	graph.edges[access.id] = access
	var tunnel := RoadGraph.RoadEdge.new()
	tunnel.id = "tunnel"
	tunnel.width_m = 5.5
	tunnel.layer = -1
	tunnel.tunnel = true
	tunnel.road_class = "parking"
	tunnel.polyline = PackedVector3Array([mouth, Vector3(0.0, 10.0, -20.0)])
	graph.edges[tunnel.id] = tunnel
	var upper := RoadGraph.RoadEdge.new()
	upper.id = "upper"
	upper.width_m = 7.0
	upper.road_class = "residential"
	upper.polyline = PackedVector3Array([Vector3(10.0, 17.5, -10.0), Vector3(10.0, 17.5, 10.0)])
	graph.edges[upper.id] = upper
	var w := _way(0, "")
	var contact := Vector3(3.8, 10.12, -1.5)
	var uphill := Vector3(20.0, 17.62, -3.5)
	w.polyline = PackedVector3Array([contact, uphill])
	var approach := _way(0, "")
	var flat := Vector3(5.0, contact.y, contact.z)
	approach.polyline = PackedVector3Array([uphill, flat, contact])
	graph.pedestrian.assign([w, approach])

	SidewalkBuilder.repair_heights(graph)

	assert_vector(w.polyline[0]).is_equal(contact)
	assert_vector(approach.polyline[2]).is_equal(contact)
	var run := Vector2(uphill.x - contact.x, uphill.z - contact.z).length()
	assert_float(w.polyline[1].y).is_equal_approx(contact.y + run * SidewalkBuilder.MAX_WALK_GRADE, HEIGHT_EPS_M)
	var approach_rise := (flat.x - contact.x) * SidewalkBuilder.MAX_WALK_GRADE
	assert_float(approach.polyline[1].y).is_less_equal(contact.y + approach_rise + HEIGHT_EPS_M)


## A same-layer parking approach can identify a bad drop but cannot pin the walk.
func test_height_repair_raises_a_station_next_to_a_parking_approach() -> void:
	var graph := RoadGraph.new()
	_add_road(graph, "parking", 0.0, 10.0)
	_add_road(graph, "residential", 4.0, 19.0)
	var walk := _way(0, "")
	walk.polyline = PackedVector3Array([Vector3(0.0, 10.12, 0.0), Vector3(4.0, 19.12, 0.0)])
	graph.pedestrian.append(walk)

	SidewalkBuilder.repair_heights(graph)

	assert_float(walk.polyline[0].y).is_equal_approx(19.12, HEIGHT_EPS_M)
	assert_float(walk.polyline[1].y).is_equal_approx(19.12, HEIGHT_EPS_M)


## When contacts conflict, the lower one and the grade limit set the higher station.
func test_height_repair_prefers_the_lower_of_two_conflicting_road_contacts() -> void:
	var graph := RoadGraph.new()
	_add_road(graph, "residential", 0.0, 10.0)
	_add_road(graph, "secondary", 8.0, 15.0)
	var walk := _way(0, "")
	var low := Vector3(0.0, 10.12, 0.0)
	var high := Vector3(8.0, 15.12, 0.0)
	walk.polyline = PackedVector3Array([low, high])
	graph.pedestrian.append(walk)

	SidewalkBuilder.repair_heights(graph)

	assert_vector(walk.polyline[0]).is_equal(low)
	var max_rise := (high.x - low.x) * SidewalkBuilder.MAX_WALK_GRADE
	assert_float(walk.polyline[1].y).is_equal_approx(low.y + max_rise, HEIGHT_EPS_M)


## A serialized underground walk keeps its layer, while legacy walks default to zero.
func test_road_graph_loads_pedestrian_layer() -> void:
	var surface := {"id": "p1", "class": "footway", "polyline": [[1, 2, 4], [7, -2, 4]]}
	var underground := surface.merged({"id": "p2", "layer": -1}, true)
	var graph := RoadGraph.from_dict({"pedestrian_ways": [surface, underground]})
	assert_int(graph.pedestrian[0].layer).is_equal(0)
	assert_int(graph.pedestrian[1].layer).is_equal(-1)


func test_cut_closes_bank_without_a_face_across_the_walk() -> void:
	var ch := _flat_heights()
	var w := _way(0, "")
	var ways: Array[RoadGraph.PedestrianWay] = [w]
	var edges := {}
	var slabs := SidewalkGround.collect(ch, SidewalkBuilder.build(ways, edges), edges)
	for lod in range(TerrainBuilder.LOD_STEPS.size()):
		var mesh := TerrainBuilder.build_mesh(ch, lod, [], slabs)
		assert_float(_top(mesh, Vector2(4.0, 4.0))).is_equal_approx(2.015, HEIGHT_EPS_M)
		assert_float(_top(mesh, Vector2(4.0, 2.0))).is_equal_approx(6.0, HEIGHT_EPS_M)
		var data := mesh.surface_get_arrays(0)
		var colors: PackedColorArray = data[Mesh.ARRAY_COLOR]
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var bank_vertices := 0
		for i in range(colors.size()):
			if colors[i] == Color.BLACK:
				bank_vertices += 1
				var p := vertices[i]
				assert_bool(p.x == 1.0 or p.x == 7.0 or p.z == 3.0 or p.z == 5.0).is_true()
		assert_int(bank_vertices).is_greater(0)


func test_intentional_lower_ways_keep_their_grade_and_terrain() -> void:
	var ch := _flat_heights()
	var covered := _way(0, "")
	covered.covered = true
	var ways: Array[RoadGraph.PedestrianWay] = [covered, _way(-1, ""), _way(0, "trench")]
	var graph := RoadGraph.new()
	for w in ways:
		w.polyline[1].y = -2.0
	graph.pedestrian = ways
	SidewalkBuilder.repair_heights(graph)
	for w in ways:
		assert_float(w.polyline[1].y).is_equal(-2.0)
	var edges := {}
	var slabs := SidewalkGround.collect(ch, SidewalkBuilder.build(ways, edges), edges)
	assert_int(slabs.size()).is_equal(0)


func _build(coord: Vector2i) -> Node3D:
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		if Vector2i(int(entry["cx"]), int(entry["cz"])) == coord:
			return _pack.build_chunk(coord, _pack.terrain_heights(entry), RoadMeshBuilder.Result.new(), true)
	return null


func _assert_clear(chunk: Node3D, p: Vector2, low: float, high: float) -> void:
	var sidewalk := chunk.get_node("sidewalks_lod0") as MeshInstance3D
	var y := _top(sidewalk.mesh, p)
	assert_float(y).override_failure_message("sidewalk at %s is %.3f m" % [p, y]).is_between(low, high)
	for lod in range(TerrainBuilder.LOD_STEPS.size()):
		var terrain := chunk.get_node("terrain_lod%d" % lod) as MeshInstance3D
		var ground := _top(terrain.mesh, p)
		assert_float(ground).override_failure_message("LOD%d terrain at %s is %.3f m over sidewalk %.3f m" % [lod, p, ground, y]).is_less_equal(y + HEIGHT_EPS_M)


func _flat_heights() -> TerrainBuilder.ChunkHeights:
	var h := TerrainBuilder.ChunkHeights.new()
	h.samples = 9
	h.resolution_m = 1.0
	h.heights.resize(h.samples * h.samples)
	h.heights.fill(6.0)
	return h


func _add_road(graph: RoadGraph, road_class: String, x: float, y: float) -> void:
	var edge := RoadGraph.RoadEdge.new()
	edge.id = road_class
	edge.road_class = road_class
	edge.width_m = 5.5
	edge.polyline = PackedVector3Array([Vector3(x, y, -10.0), Vector3(x, y, 10.0)])
	graph.edges[edge.id] = edge


func _way(layer: int, profile: String) -> RoadGraph.PedestrianWay:
	var w := RoadGraph.PedestrianWay.new()
	w.kind = "sidewalk"
	w.width_m = 2.0
	w.polyline = PackedVector3Array([Vector3(1.0, 2.0, 4.0), Vector3(7.0, 2.0, 4.0)])
	w.layer = layer
	w.profile = profile
	return w


func _top(mesh: Mesh, q: Vector2) -> float:
	var height := -INF
	var faces := mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var ab := faces[i + 1] - a
		var ac := faces[i + 2] - a
		var u := Vector2(ab.x, ab.z)
		var v := Vector2(ac.x, ac.z)
		var r := q - Vector2(a.x, a.z)
		var cross := u.cross(v)
		if absf(cross) < TRIANGLE_EPSILON:
			continue
		var s := r.cross(v) / cross
		var t := u.cross(r) / cross
		if s >= -TRIANGLE_EPSILON and t >= -TRIANGLE_EPSILON and s + t <= 1.0 + TRIANGLE_EPSILON:
			height = maxf(height, a.y + ab.y * s + ac.y * t)
	return height
