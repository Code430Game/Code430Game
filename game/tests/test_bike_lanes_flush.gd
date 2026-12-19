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
	assert_int(SidewalkBuilder.flush_road_lanes(g)).is_greater(3)
	for p in lane.polyline:
		assert_float(p.y).is_equal_approx(60.02 + p.x / 100.0, 0.001)  # on the road, following its slope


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


## A lane mapped with only its ends, swinging onto the road between them, is flattened where
## it is on the road and nowhere else.
func test_a_lane_that_only_meets_the_road_midway_is_flattened_there() -> void:
	var g := _graph()
	var lane := RoadGraph.PedestrianWay.new()
	lane.kind = "cycleway"
	lane.width_m = 1.5
	lane.polyline = PackedVector3Array([Vector3(0, 61.5, 30), Vector3(50, 61.5, 4.8), Vector3(100, 61.5, 30)])  # 1 m above the road where it meets it
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	assert_int(lane.polyline.size()).is_greater(20)
	var mid := lane.polyline[lane.polyline.size() / 2]
	assert_float(mid.x).is_equal_approx(50.0, 1.0)
	assert_float(mid.y).is_equal_approx(60.52, 0.01)
	assert_float(lane.polyline[0].y).is_equal_approx(61.5, 0.001)  # its far ends stay put


## A lane that is nowhere near a road keeps its points as they were.
func test_a_lane_away_from_roads_keeps_its_points() -> void:
	var g := _graph()
	var park := _lane(40.0, 62.0)
	g.pedestrian.append(park)
	SidewalkBuilder.flush_road_lanes(g)
	assert_int(park.polyline.size()).is_equal(3)
