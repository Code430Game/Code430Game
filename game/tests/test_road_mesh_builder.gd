extends GdUnitTestSuite
## Chunk seams: an edge crossing a chunk boundary shares identical vertices on both sides.


func _graph_one_edge() -> RoadGraph:
	var nodes := [
		{"id": "n_a", "position": [100, 0, 10], "ground_y": 0, "junction_type": "dead_end"},
		{"id": "n_b", "position": [400, 6, 40], "ground_y": 0, "junction_type": "dead_end"},
	]
	var edges := [{
		"id": "w1.0", "from": "n_a", "to": "n_b", "polyline": [[100, 0, 10], [400, 6, 40]], "class": "secondary",
		"lanes_forward": 2, "lanes_backward": 2, "oneway": false, "speed_kph": 50, "width_m": 14.0,
		"layer": 0, "bridge": false, "tunnel": false, "name": "Seam", "osm_way_id": 1, "defaulted_fields": [],
		"access": null, "length_m": 301.5,
	}]
	return RoadGraph.from_dict({"meta": {}, "nodes": nodes, "edges": edges, "pedestrian_ways": []})


func test_seam_vertices_are_shared_exactly() -> void:
	var result := RoadMeshBuilder.build(_graph_one_edge(), {})
	assert_bool(result.roads.has(Vector2i(0, 0))).is_true()
	assert_bool(result.roads.has(Vector2i(1, 0))).is_true()
	var left := {}
	for v in result.roads[Vector2i(0, 0)].vertices:
		left[v] = true
	var shared := {}
	for v in result.roads[Vector2i(1, 0)].vertices:
		if left.has(v):
			shared[v] = true
	# The two ribbon corners on the chunk boundary are bit-identical in both chunks.
	assert_int(shared.size()).is_equal(2)
	for v in shared.keys():
		var centre_x: float = 256.0
		assert_float(absf((v as Vector3).x - centre_x)).is_less(7.5)


func test_mesh_has_normals_and_no_nan() -> void:
	var result := RoadMeshBuilder.build(_graph_one_edge(), {})
	var mesh: ArrayMesh = result.roads[Vector2i(0, 0)].to_mesh()
	var arrays := mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	assert_int(normals.size()).is_greater(0)
	for n in normals:
		assert_bool(is_nan(n.x) or is_nan(n.y) or is_nan(n.z)).is_false()
		assert_float(n.y).is_greater(0.5)


func _two_edges(w_a: float, w_b: float, span: float = 100.0) -> RoadGraph:
	var nodes := [
		{"id": "n_a", "position": [0, 0, 0], "ground_y": 0, "junction_type": "dead_end"},
		{"id": "n_m", "position": [span, 0, 0], "ground_y": 0, "junction_type": "pass_through"},
		{"id": "n_b", "position": [2.0 * span, 0, 0], "ground_y": 0, "junction_type": "dead_end"},
	]
	var edges := []
	for spec in [["w1.0", "n_a", "n_m", [[0, 0, 0], [span, 0, 0]], w_a], ["w2.0", "n_m", "n_b", [[span, 0, 0], [2.0 * span, 0, 0]], w_b]]:
		edges.append({
			"id": spec[0], "from": spec[1], "to": spec[2], "polyline": spec[3], "class": "secondary",
			"lanes_forward": 2, "lanes_backward": 0, "oneway": true, "speed_kph": 50, "width_m": spec[4],
			"layer": 0, "bridge": false, "tunnel": false, "name": "T", "osm_way_id": 1, "defaulted_fields": [],
			"access": null, "length_m": span,
		})
	return RoadGraph.from_dict({"meta": {}, "nodes": nodes, "edges": edges, "pedestrian_ways": []})


func test_wider_edge_tapers_to_the_narrower_neighbour() -> void:
	var g := _two_edges(14.0, 7.0)
	var taper := RoadMeshBuilder.taper_for(g, g.edges["w1.0"], {})
	assert_float(taper["end"]).is_equal(3.5)
	assert_float(taper["start"]).is_equal(-1.0)
	assert_float(RoadMeshBuilder.half_width_at(7.0, 100.0, 100.0, taper)).is_equal_approx(3.5, 1e-6)
	assert_float(RoadMeshBuilder.half_width_at(7.0, 50.0, 100.0, taper)).is_equal_approx(7.0, 1e-6)
	assert_float(RoadMeshBuilder.half_width_at(7.0, 87.5, 100.0, taper)).is_equal_approx(5.25, 1e-6)
	# The narrower edge does not widen.
	var taper_b := RoadMeshBuilder.taper_for(g, g.edges["w2.0"], {})
	assert_float(taper_b["start"]).is_equal(-1.0)
	# The seam vertices at x=100 match the narrow width on both edges.
	var result := RoadMeshBuilder.build(g, {})
	var seam_z := []
	for chunk in result.roads:
		for v in result.roads[chunk].vertices:
			if absf(v.x - 100.0) < 1e-3:
				seam_z.append(snappedf(absf(v.z), 0.01))
	assert_array(seam_z).contains([3.5])
	assert_bool(seam_z.has(7.0)).is_false()


func test_a_paved_gore_is_drawn_facing_up_just_under_the_ribbons() -> void:
	var data := {"meta": {}, "nodes": [], "edges": [], "pedestrian_ways": [], "gores": [
		{"id": "gore:w1.0:w2.0", "points": [[10, 5, 10], [30, 5, 12], [50, 5, 16]], "half_m": [0.5, 2.0, 4.3]},
	]}
	var g := RoadGraph.from_dict(data)
	assert_int(g.gores.size()).is_equal(1)
	var result := RoadMeshBuilder.build(g, {})
	var tri: RoadMeshBuilder.ChunkTriangles = result.roads[Vector2i(0, 0)]
	assert_int(tri.vertices.size()).is_equal(12)  # two quads
	for i in range(0, tri.vertices.size(), 3):
		var a := tri.vertices[i]
		var face := (tri.vertices[i + 2] - a).cross(tri.vertices[i + 1] - a)
		assert_float(face.y).is_greater(0.0)  # Godot: clockwise is the front, facing up
		assert_float(a.y).is_equal_approx(5.0 + RoadMeshBuilder.GORE_LIFT_M, 1e-4)
		assert_bool(tri.colors[i] == RoadMeshBuilder.GORE_COLOR).is_true()
	assert_bool(result.roads_lod1.has(Vector2i(0, 0))).is_true()


func test_taper_length_scales_with_speed() -> void:
	var expected := {0: 25.0, 30: 25.0, 50: 25.0, 75: 52.5, 100: 80.0, 120: 80.0}
	for speed: int in expected:
		assert_float(RoadMeshBuilder.taper_length_for_speed(speed)).is_equal(expected[speed])


func test_fast_ribbon_is_narrower_sixty_metres_from_the_seam() -> void:
	var graph := _two_edges(14.0, 7.0, 200.0)
	var edge: RoadGraph.RoadEdge = graph.edges["w1.0"]
	for speed: int in [50, 100]:
		edge.speed_kph = speed
		var result := RoadMeshBuilder.build(graph, {})
		var widths := []
		for v: Vector3 in result.roads[Vector2i.ZERO].vertices:
			if is_equal_approx(v.x, 140.0):
				widths.append(absf(v.z))
		assert_int(widths.size()).is_greater(0)
		for width: float in widths:
			assert_float(width).is_equal_approx(7.0 if speed == 50 else 6.125, 0.001)

		var boundary_x := 175.0 if speed == 50 else 120.0
		var lod_has_boundary := false
		for v: Vector3 in result.roads_lod1[Vector2i.ZERO].vertices:
			if is_equal_approx(v.x, boundary_x):
				lod_has_boundary = true
				assert_float(absf(v.z)).is_equal_approx(7.0, 0.001)
		assert_bool(lod_has_boundary).is_true()


func test_fast_taper_is_capped_at_half_the_edge() -> void:
	var graph := _two_edges(14.0, 7.0, 40.0)
	var edge: RoadGraph.RoadEdge = graph.edges["w1.0"]
	edge.speed_kph = 100
	var taper := RoadMeshBuilder.taper_for(graph, edge, {})
	assert_float(RoadMeshBuilder.half_width_at(7.0, 20.0, 40.0, taper)).is_equal(7.0)
	assert_float(RoadMeshBuilder.half_width_at(7.0, 30.0, 40.0, taper)).is_equal(5.25)


func test_taper_without_length_defaults_to_slow_length() -> void:
	assert_float(RoadMeshBuilder.half_width_at(7.0, 87.5, 100.0, {"end": 3.5})).is_equal(5.25)
