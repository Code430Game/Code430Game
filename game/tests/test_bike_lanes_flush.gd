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


## Review (#417): a lane on a wide road is found though the road's centre is far away.
func test_a_lane_on_a_wide_road_is_found() -> void:
	var g := _graph()
	(g.edges["laurier"] as RoadGraph.RoadEdge).width_m = 36.0
	var lane := _lane(18.5, 60.12)
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	assert_float(lane.polyline[0].y).is_equal_approx(60.02, 0.001)


## Review (#417): a lane heading away from the road is measured from its end, not its side.
func test_a_lane_pointing_away_is_measured_from_its_end() -> void:
	var g := _graph()
	var lane := RoadGraph.PedestrianWay.new()
	lane.kind = "cycleway"
	lane.width_m = 1.5
	lane.polyline = PackedVector3Array([Vector3(50, 60.62, 5.8), Vector3(50, 60.62, 30)])
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	assert_float(lane.polyline[0].y).is_equal_approx(60.62, 0.001)  # 0.8 m off the road: kept


## Review (#417): where the lane leaves the road it ramps back up, never a step.
func test_a_lane_leaving_the_road_ramps_up() -> void:
	var g := _graph()
	var lane := RoadGraph.PedestrianWay.new()
	lane.kind = "cycleway"
	lane.width_m = 1.5
	lane.polyline = PackedVector3Array([Vector3(50, 60.62, 5.9), Vector3(50.2, 60.62, 6.1), Vector3(60, 60.72, 6.1)])
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	for i in range(1, lane.polyline.size()):
		var a := lane.polyline[i - 1]
		var b := lane.polyline[i]
		assert_float(absf(b.y - a.y)).is_less_equal(Vector2(a.x - b.x, a.z - b.z).length() * SidewalkBuilder.MAX_WALK_GRADE + 0.001)


## A sidewalk that meets the lane where it is lowered ramps down to it: the two still meet,
## and the walk keeps its grade (fix/bike-lane-joins).
func test_a_sidewalk_meeting_the_lane_ramps_down_to_it() -> void:
	var g := _graph()
	var lane := _lane(4.8, 60.12)
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.polyline = PackedVector3Array([Vector3(0, 60.12, 4.8), Vector3(0, 60.12, 20)])
	g.pedestrian.append(lane)
	g.pedestrian.append(walk)
	SidewalkBuilder.flush_road_lanes(g)
	assert_float(lane.polyline[0].y).is_equal_approx(60.02, 0.001)
	assert_float(walk.polyline[0].y).is_equal_approx(60.02, 0.001)  # meets the lane
	assert_float(walk.polyline[1].y).is_equal_approx(60.12, 0.001)  # its far end is untouched
	_assert_walkable(walk)


func _assert_walkable(w: RoadGraph.PedestrianWay) -> void:
	for i in range(1, w.polyline.size()):
		var a := w.polyline[i - 1]
		var b := w.polyline[i]
		assert_float(absf(b.y - a.y)).is_less_equal(Vector2(a.x - b.x, a.z - b.z).length() * SidewalkBuilder.MAX_WALK_GRADE + 0.001)


func _join_with(walk_points: PackedVector3Array, layer: int = 0) -> RoadGraph.PedestrianWay:
	var g := _graph()
	g.pedestrian.append(_lane(4.8, 60.12))
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.layer = layer
	walk.polyline = walk_points
	g.pedestrian.append(walk)
	SidewalkBuilder.flush_road_lanes(g)
	return walk


## Review (#419): a curb cut on an uphill sidewalk, or one with a very short first segment,
## still keeps the walk's grade.
func test_curb_cuts_keep_the_grade_uphill_and_on_short_segments() -> void:
	_assert_walkable(_join_with(PackedVector3Array([Vector3(0, 60.12, 4.8), Vector3(0, 60.92, 8.8)])))
	var short := _join_with(PackedVector3Array([Vector3(0, 60.12, 4.8), Vector3(0, 60.12, 5.0), Vector3(0, 60.12, 12)]))
	assert_float(short.polyline[0].y).is_equal_approx(60.02, 0.001)
	_assert_walkable(short)


## Review (#419): a footbridge over the lane's join is another level and keeps its height.
func test_a_walk_on_another_level_keeps_its_height() -> void:
	var bridge := _join_with(PackedVector3Array([Vector3(0, 66.12, 4.8), Vector3(0, 66.12, 20)]), 1)
	assert_float(bridge.polyline[0].y).is_equal_approx(66.12, 0.001)


## At a corner the road can be mapped narrower, leaving a lane beside it a little past its edge;
## and inside a junction the nearest road is the cross street. Both are still on the road.
func test_a_lane_at_a_corner_is_put_on_its_own_street() -> void:
	var g := _graph()
	var cross := RoadGraph.RoadEdge.new()
	cross.id = "argyle"
	cross.polyline = PackedVector3Array([Vector3(50, 60.5, -20), Vector3(50, 60.5, 20)])
	cross.width_m = 3.5
	cross.road_class = "residential"
	g.edges["argyle"] = cross
	var lane := _lane(6.2, 60.62)  # 0.45 m past O'Connor's edge
	g.pedestrian.append(lane)
	SidewalkBuilder.flush_road_lanes(g)
	for p in lane.polyline:
		if absf(p.x - 50.0) < 2.0:
			assert_float(p.y).is_less(60.6)  # on a road at the crossing street, not curb height


## A sidewalk strip overlapping a lane on the road (its curb-high edge where the wheels run) is
## cleared: the lane moves toward the road until the two just meet (fix/bike-lane-joins).
func test_a_lane_moves_off_a_sidewalk_overlapping_it() -> void:
	var g := _graph()
	var lane := _lane(5.5, 60.12, 3.0)  # 2 m of its 3 m over the road
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.width_m = 2.0
	walk.polyline = PackedVector3Array([Vector3(-10, 60.12, 7.5), Vector3(110, 61.12, 7.5)])  # its strip reaches z 6.5
	g.pedestrian.append(lane)
	g.pedestrian.append(walk)
	SidewalkBuilder.flush_road_lanes(g)
	for p in lane.polyline:
		assert_float(p.z + 1.5).is_less_equal(6.5 + 0.01)  # the lane's edge meets the strip's
		assert_float(p.z).is_greater(4.0)  # and moved no farther than it had to (1.5 m at most)
	assert_float(walk.polyline[0].z).is_equal(7.5)  # the sidewalk stays put


## A lane's join with a crossing stays where it is, so the walks still meet.
func test_a_lane_keeps_its_joins_when_it_moves() -> void:
	var g := _graph()
	var lane := _lane(5.5, 60.12, 3.0)
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.width_m = 2.0
	walk.polyline = PackedVector3Array([Vector3(-10, 60.12, 7.5), Vector3(110, 61.12, 7.5)])
	var crossing := RoadGraph.PedestrianWay.new()
	crossing.kind = "crossing"
	crossing.polyline = PackedVector3Array([Vector3(50, 60.62, 5.5), Vector3(50, 60.5, -5)])
	g.pedestrian.append(lane)
	g.pedestrian.append(walk)
	g.pedestrian.append(crossing)
	SidewalkBuilder.flush_road_lanes(g)
	var met := false
	for p in lane.polyline:
		if Vector2(p.x, p.z).distance_to(Vector2(50, 5.5)) < 0.01:
			met = true
	assert_bool(met).is_true()




## Review (#419): a sidewalk strip on the far side of the lane (between it and the road) never
## pushes the lane away from its road.
func test_a_lane_is_never_pushed_off_its_road() -> void:
	var g := _graph()
	var lane := _lane(6.2, 60.12, 3.0)  # 0.2 m past the road's edge (z 5)
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.width_m = 2.0
	walk.polyline = PackedVector3Array([Vector3(-10, 60.12, 5.7), Vector3(110, 61.12, 5.7)])
	g.pedestrian.append(lane)
	g.pedestrian.append(walk)
	SidewalkBuilder.flush_road_lanes(g)
	for p in lane.polyline:
		assert_float(p.z).is_less_equal(6.2 + 0.001)
