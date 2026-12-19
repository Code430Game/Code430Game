extends GdUnitTestSuite
## fix/bike-lanes-flush: a bike lane painted on the road sits on the road, not at curb height;
## a cycleway behind the curb or in a park keeps its height.


func _graph() -> RoadGraph:
	var g := RoadGraph.new()
	var e := RoadGraph.RoadEdge.new()
	e.id = "laurier"
	e.polyline = PackedVector3Array([Vector3(0, 60, 0), Vector3(100, 61, 0)])
	e.width_m = 10.0
	e.road_class = "secondary"
	g.edges["laurier"] = e
	return g


func _lane(z: float, y: float, width: float = 1.5) -> RoadGraph.PedestrianWay:
	var w := RoadGraph.PedestrianWay.new()
	w.id = "lane%.0f" % z
	w.kind = "cycleway"
	w.width_m = width
	w.polyline = PackedVector3Array([Vector3(0, y, z), Vector3(50, y + 0.5, z), Vector3(100, y + 1.0, z)])
	return w


func test_a_lane_overlapping_the_road_is_put_on_it() -> void:
	var g := _graph()
	var lane := _lane(4.8, 60.12)  # its ribbon reaches 0.55 m into the road's
	g.pedestrian.append(lane)
	assert_int(SidewalkBuilder.flush_road_lanes(g)).is_equal(3)
	assert_float(lane.polyline[0].y).is_equal_approx(60.02, 0.001)
	assert_float(lane.polyline[1].y).is_equal_approx(60.52, 0.001)  # follows the road's slope


func test_a_lane_touching_the_road_edge_is_put_on_it() -> void:
	var g := _graph()
	var lane := _lane(5.85, 60.12)  # 0.1 m between the ribbons
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	assert_float(lane.polyline[0].y).is_equal_approx(60.02, 0.001)


func test_a_track_behind_the_curb_and_a_park_path_keep_their_height() -> void:
	var g := _graph()
	var behind := _lane(7.5, 60.12)  # a metre and more of sidewalk between it and the road
	var park := _lane(40.0, 62.0)
	g.pedestrian.append(behind)
	g.pedestrian.append(park)
	assert_int(SidewalkBuilder.flush_road_lanes(g)).is_equal(0)
	assert_float(behind.polyline[0].y).is_equal_approx(60.12, 0.001)


func test_sidewalks_are_left_alone() -> void:
	var g := _graph()
	var walk := _lane(4.8, 60.12)
	walk.kind = "sidewalk"
	g.pedestrian.append(walk)
	assert_int(SidewalkBuilder.flush_road_lanes(g)).is_equal(0)
