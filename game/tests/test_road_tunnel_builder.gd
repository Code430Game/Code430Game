extends GdUnitTestSuite
## add-road-tunnels: a road edge with the tunnel profile is built as a passage: walls beside the
## road, a ceiling HEADROOM_M over it (the cover where lower), a headwall over each portal up
## to the cover, a roof over the cut, and a terrain strip cut out of the ground.


func _edge(top: Array) -> RoadGraph.RoadEdge:
	var e := RoadGraph.RoadEdge.new()
	e.id = "t"
	e.width_m = 7.0
	e.profile = "tunnel"
	e.tunnel = true
	e.polyline = PackedVector3Array([Vector3(0, 50, 0), Vector3(0, 50, -20), Vector3(0, 50, -40)])
	for t: float in top:
		e.top.append(t)
	return e


func _faces(edges: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	for tri: RoadMeshBuilder.ChunkTriangles in RoadTunnelBuilder.build(edges).values():
		out.append_array(tri.vertices)
	return out


## The nearest hit along from -> to, as a distance from `from` (INF: none).
func _hit(faces: PackedVector3Array, from: Vector3, to: Vector3) -> float:
	var best := INF
	for i in range(0, faces.size(), 3):
		var p: Variant = Geometry3D.segment_intersects_triangle(from, to, faces[i], faces[i + 1], faces[i + 2])
		if p != null:
			best = minf(best, from.distance_to(p))
	return best


func test_a_tunnel_has_headroom_walls_and_a_roof_under_its_cover() -> void:
	var faces := _faces({"t": _edge([62.0, 62.0, 62.0])})
	assert_int(faces.size()).is_greater(0)
	# Up from the road: the ceiling at HEADROOM_M, under the 12 m of cover.
	assert_float(_hit(faces, Vector3(0, 50.5, -20), Vector3(0, 70, -20))).is_equal_approx(RoadTunnelBuilder.HEADROOM_M - 0.5, 0.01)
	# Down from the sky: the roof top at the cover, not the ceiling.
	assert_float(_hit(faces, Vector3(0, 80, -20), Vector3(0, 40, -20))).is_equal_approx(18.0, 0.01)
	# Across: the wall just outside the road edge, both sides.
	var edge := 3.5 + RoadTunnelBuilder.WALL_IN_M
	assert_float(_hit(faces, Vector3(0, 52, -20), Vector3(20, 52, -20))).is_equal_approx(edge, 0.01)
	assert_float(_hit(faces, Vector3(0, 52, -20), Vector3(-20, 52, -20))).is_equal_approx(edge, 0.01)
	# The mouth is open: a car drives in along the road below the ceiling.
	assert_float(_hit(faces, Vector3(0, 51, 10), Vector3(0, 51, -50))).is_equal(INF)
	# Above the mouth the headwall closes the passage up to the cover.
	assert_float(_hit(faces, Vector3(0, 58, 10), Vector3(0, 58, -20))).is_equal_approx(10.0, 0.01)


func test_the_ceiling_comes_down_to_a_shallow_cover() -> void:
	assert_float(RoadTunnelBuilder.ceiling(50.0, 62.0)).is_equal_approx(50.0 + RoadTunnelBuilder.HEADROOM_M, 0.001)
	assert_float(RoadTunnelBuilder.ceiling(50.0, 53.0)).is_equal_approx(53.0, 0.001)


func test_the_terrain_strip_is_cut_wider_than_the_road() -> void:
	var holes := RoadTunnelBuilder.holes_by_chunk({"t": _edge([62.0, 62.0, 62.0])})
	assert_int(holes.size()).is_greater(0)
	for list: Array in holes.values():
		for h: Dictionary in list:
			assert_float(h["half"]).is_equal_approx(3.5 + RoadTunnelBuilder.HOLE_HALF_M, 0.001)


func test_only_profiled_edges_with_a_top_per_point_are_built() -> void:
	var plain := _edge([62.0, 62.0, 62.0])
	plain.profile = ""
	var short_top := _edge([62.0])
	assert_int(RoadTunnelBuilder.build({"a": plain, "b": short_top}).size()).is_equal(0)
	assert_int(RoadTunnelBuilder.holes_by_chunk({"a": plain}).size()).is_equal(0)


## A deep tunnel: cut at its two portal segments, buried in between (z -10..-30).
func _deep() -> RoadGraph.RoadEdge:
	var e := _edge([62.0, 62.0, 62.0, 62.0, 62.0])
	e.polyline = PackedVector3Array([Vector3(0, 50, 0), Vector3(0, 50, -10), Vector3(0, 50, -20), Vector3(0, 50, -30), Vector3(0, 50, -40)])
	e.cut = [true, false, false, true]
	return e


func test_a_buried_stretch_leaves_the_ground_alone() -> void:
	var e := _deep()
	var faces := _faces({"t": e})
	# Over the buried middle nothing shows above the ground: from the sky the ceiling is the first hit.
	assert_float(_hit(faces, Vector3(0, 80, -20), Vector3(0, 40, -20))).is_equal_approx(80.0 - 50.0 - RoadTunnelBuilder.HEADROOM_M, 0.01)
	# Nor beside it, where the cut's thick walls and roof stand over the portals.
	assert_float(_hit(faces, Vector3(6, 80, -20), Vector3(6, 40, -20))).is_equal(INF)
	# The walls still stand beside the road inside.
	assert_float(_hit(faces, Vector3(0, 52, -20), Vector3(20, 52, -20))).is_equal_approx(3.5 + RoadTunnelBuilder.WALL_IN_M, 0.01)
	# A headwall where the cut meets the ground, from the ceiling up to the cover.
	assert_float(_hit(faces, Vector3(0, 58, -5), Vector3(0, 58, -20))).is_equal_approx(5.0, 0.01)
	# The road runs through clear.
	assert_float(_hit(faces, Vector3(0, 51, 10), Vector3(0, 51, -50))).is_equal(INF)
	# Only the portal segments cut the terrain.
	var strips := {}  # a strip is listed in every chunk it touches
	for list: Array in RoadTunnelBuilder.holes_by_chunk({"t": e}).values():
		for h: Dictionary in list:
			strips[[h["a"], h["b"]]] = (h["a"] as Vector2).distance_to(h["b"])
	var cut_len := 0.0
	for d: float in strips.values():
		cut_len += d
	assert_float(cut_len).is_equal_approx(20.0, 0.01)


func test_a_bend_inside_a_cut_leaves_no_terrain_in_the_passage() -> void:
	# 90 degrees at (40, 20): the outside corner (42, 18) is inside the mitered passage.
	var e := _edge([55.5, 55.5, 55.5])
	e.polyline = PackedVector3Array([Vector3(20, 50, 20), Vector3(40, 50, 20), Vector3(40, 50, 40)])
	var holes: Array = []
	for list: Array in RoadTunnelBuilder.holes_by_chunk({"t": e}).values():
		holes.append_array(list)
	assert_bool(TerrainBuilder.in_hole_strip(Vector3(42, 0, 18), holes)).is_true()
	# Every tunnel hole is near-only: the far terrain LODs keep the ground.
	for h: Dictionary in holes:
		assert_bool(h.get("near_only", false)).is_true()


## update-playground: strips that only touched left a sliver of ground across the lane (heading
## a fraction of a degree apart, as real edges do), which stopped a car dead.
func test_neighbouring_cuts_overlap_but_never_reach_past_a_portal() -> void:
	var e := _edge([62.0, 62.0, 62.0])
	e.polyline = PackedVector3Array([Vector3(0, 50, 0), Vector3(0.0004, 50, -20), Vector3(0, 50, -40)])
	var strips := {}
	for list: Array in RoadTunnelBuilder.holes_by_chunk({"t": e}).values():
		for h: Dictionary in list:
			strips[[h["a"], h["b"]]] = h
	assert_int(strips.size()).is_equal(2)
	var first: Dictionary = strips.values()[0]
	var second: Dictionary = strips.values()[1]
	assert_float((second["a"] as Vector2).y - (first["b"] as Vector2).y).is_equal_approx(2.0 * RoadTunnelBuilder.HOLE_OVERLAP_M, 0.001)
	assert_float((first["a"] as Vector2).y).is_equal_approx(0.0, 0.001)
	assert_float((second["b"] as Vector2).y).is_equal_approx(-40.0, 0.001)


## update-tunnel-looks: full headroom gives an arch, highest over the road's centre, that
## still clears a vehicle over every lane.
func test_a_deep_tunnel_has_an_arched_ceiling() -> void:
	var faces := _faces({"t": _deep()})
	var crown := _hit(faces, Vector3(0, 50.1, -20), Vector3(0, 70, -20))
	assert_float(crown).is_equal_approx(RoadTunnelBuilder.HEADROOM_M - 0.1, 0.01)
	var x := -3.5
	while x <= 3.5:
		var up := _hit(faces, Vector3(x, 50.1, -20), Vector3(x, 70, -20))
		assert_float(up).is_greater_equal(RoadTunnelBuilder.SPRING_M - 0.1)
		assert_float(up).is_less_equal(crown + 0.001)
		x += 0.5
	# Near the wall the arch is lower than the crown: across at 4.5 m up, it is hit before the wall.
	assert_float(_hit(faces, Vector3(0, 54.5, -20), Vector3(20, 54.5, -20))).is_less(3.5 + RoadTunnelBuilder.WALL_IN_M - 0.5)


func test_a_shallow_stretch_keeps_a_flat_ceiling() -> void:
	var faces := _faces({"t": _edge([53.5, 53.5, 53.5])})
	assert_float(_hit(faces, Vector3(0, 50.1, -20), Vector3(0, 70, -20))).is_equal_approx(3.4, 0.01)
	assert_float(_hit(faces, Vector3(3.0, 50.1, -20), Vector3(3.0, 70, -20))).is_equal_approx(3.4, 0.01)


func test_no_gap_where_an_arch_meets_a_flat_ceiling() -> void:
	# Arched from z 0 to -20, flat from -20 (full headroom) to -40 (cover 3.5 m).
	var e := _edge([62.0, 62.0, 53.5])
	e.cut = [false, false]
	var faces := _faces({"t": e})
	assert_bool(RoadTunnelBuilder.is_arched(e, 0)).is_true()
	assert_bool(RoadTunnelBuilder.is_arched(e, 1)).is_false()
	# Under the flat ceiling near the joint, above the arch's haunch: the fill closes it.
	assert_float(_hit(faces, Vector3(3.0, 54.3, -25), Vector3(3.0, 54.3, -10))).is_equal_approx(5.0, 0.01)


func test_a_portal_has_a_trim_ring_and_wing_walls() -> void:
	var faces := _faces({"t": _deep()})
	# The trim stands proud of the portal face, beside the opening.
	var beside := 3.5 + RoadTunnelBuilder.WALL_IN_M + RoadTunnelBuilder.TRIM_W * 0.5
	assert_float(_hit(faces, Vector3(beside, 52, 5), Vector3(beside, 52, -5))).is_equal_approx(5.0 - RoadTunnelBuilder.TRIM_PROUD, 0.01)
	# A wing wall flares out from the outer face: at 3 m out of the portal it is tan(flare) * 3 further out.
	var outer := 3.5 + RoadTunnelBuilder.HOLE_HALF_M
	var at := outer + tan(deg_to_rad(RoadTunnelBuilder.WING_FLARE_DEG)) * 3.0
	assert_float(_hit(faces, Vector3(0, 51, 3), Vector3(20, 51, 3))).is_equal_approx(at, 0.01)
	assert_float(_hit(faces, Vector3(0, 51, 3), Vector3(-20, 51, 3))).is_equal_approx(at, 0.01)
	# The road in stays clear.
	assert_float(_hit(faces, Vector3(0, 51, 10), Vector3(0, 51, -50))).is_equal(INF)


func test_lights_run_along_the_ceiling() -> void:
	var lights := RoadTunnelBuilder.lights_by_chunk({"t": _deep()})
	var verts := PackedVector3Array()
	for tri: RoadMeshBuilder.ChunkTriangles in lights.values():
		verts.append_array(tri.vertices)
	# One panel every LIGHT_EVERY_M along 40 m (from half a spacing in): 7, of 4 triangles each.
	assert_int(verts.size()).is_equal(7 * 12)
	for v in verts:
		assert_float(v.y).is_equal_approx(50.0 + RoadTunnelBuilder.HEADROOM_M - RoadTunnelBuilder.LIGHT_DROP_M, 0.001)
		assert_float(absf(v.x)).is_less_equal(RoadTunnelBuilder.LIGHT_HALF_W + 0.001)


func _light_verts(e: RoadGraph.RoadEdge) -> PackedVector3Array:
	var verts := PackedVector3Array()
	for tri: RoadMeshBuilder.ChunkTriangles in RoadTunnelBuilder.lights_by_chunk({"t": e}).values():
		verts.append_array(tri.vertices)
	return verts


func test_lights_stay_inside_a_short_tunnel() -> void:
	# 15 m: panels at 3 and 9 m; one at 15 m would hang out of the portal.
	var e := _edge([62.0, 62.0])
	e.polyline = PackedVector3Array([Vector3(0, 50, 0), Vector3(0, 50, -15)])
	var verts := _light_verts(e)
	assert_int(verts.size()).is_equal(2 * 12)
	for v in verts:
		assert_float(v.z).is_between(-15.0, 0.0)


func test_lights_follow_a_graded_ceiling() -> void:
	# 10% grade: every panel corner stays under the ceiling there.
	var e := _edge([62.0, 60.0, 58.0])
	e.polyline = PackedVector3Array([Vector3(0, 50, 0), Vector3(0, 48, -20), Vector3(0, 46, -40)])
	var verts := _light_verts(e)
	assert_int(verts.size()).is_greater(0)
	for v in verts:
		var road_y := 50.0 + v.z * 0.1
		assert_float(v.y).is_less(RoadTunnelBuilder.ceiling(road_y, 99.0))
		assert_float(v.y).is_greater(RoadTunnelBuilder.ceiling(road_y, 99.0) - 2.0 * RoadTunnelBuilder.LIGHT_DROP_M)
