extends GdUnitTestSuite
## Contracts for footprint coverage, stable query order and frame reset.


func test_footprint_spans_cells_and_queries_filter_in_insertion_order() -> void:
	var grid := WorldOccupancy.new()
	var first := WorldOccupancy.person_footprint(Vector3(8.0, 0.0, 8.0), 1.0)
	first.kind = WorldOccupancy.Kind.PLAYER_FOOT
	grid.add(first)
	for x: float in [7.5, 8.5]:
		for z: float in [7.5, 8.5]:
			assert_array(Array(grid.query_circle(Vector3(x, 0, z), 0.0, first.kind))).is_equal([0])
	assert_int(grid.entries_added).is_equal(1)
	assert_int(grid.cells_touched).is_equal(4)
	assert_int(grid.cells_visited).is_equal(4)
	assert_int(grid.query_calls).is_equal(4)
	assert_int(grid.candidates_tested).is_equal(4)
	grid.add_person(Vector3(4, 0, 4), WorldOccupancy.Kind.PLAYER_FOOT)
	grid.add_person(Vector3(5, 0, 5), WorldOccupancy.Kind.OFFICER)
	assert_array(Array(grid.query_circle(Vector3(6, 0, 6), 4.0, first.kind))).is_equal([0, 1])
	assert_array(Array(grid.query_circle(Vector3(6, 0, 6), 4.0, WorldOccupancy.Kind.OFFICER))).is_equal([2])
	assert_object(grid.entry(0)).is_same(first)
	grid.begin_frame()
	assert_int(grid.entries_added).is_equal(0)
	assert_int(grid.query_calls).is_equal(0)
	assert_int(grid._cells.size()).is_equal(4)
	assert_array(Array(grid.query_circle(first.centre, 1.0, first.kind))).is_empty()
	var pooled := grid.acquire()
	grid.add_person(Vector3(32, 0, 32), first.kind)
	assert_array(Array(grid.query_circle(Vector3(32, 0, 32), 0.0, first.kind))).is_equal([0])
	assert_object(grid.entry(0)).is_same(pooled)
	grid.begin_frame()
	grid.add_person(Vector3.ZERO, first.kind)
	assert_object(grid.entry(0)).is_same(pooled)
	assert_array(Array(grid.query_circle(Vector3(32, 0, 32), 0.0, first.kind))).is_empty()


func test_tilted_vehicle_projects_height_onto_its_footprint() -> void:
	var grid := WorldOccupancy.new()
	var body: VehicleBody3D = auto_free(VehicleBody3D.new())
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 4, 6)
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	body.rotation.z = PI / 4.0
	var footprint := grid.vehicle_footprint(body)
	assert_float(footprint.half_size.x).is_equal_approx(3.0 * sqrt(0.5), 0.0001)
	assert_float(footprint.half_size.y).is_equal_approx(3.0, 0.0001)
	assert_float(footprint.height.y).is_equal_approx(3.0 * sqrt(0.5), 0.0001)
	shape.size.z = 10.0
	grid.add_body(body, WorldOccupancy.Kind.PLAYER_CAR)
	assert_float(grid.entry(0).half_size.y).is_equal_approx(5.0, 0.0001)


func test_binary_lane_lookup_matches_linear_sampling() -> void:
	for id: String in ["code430.proving-ground", "code430.ottawa-centretown"]:
		var pack := SharedPacks.get_pack(id)
		assert_object(pack).is_not_null()
		var graph := LaneGraph.build(pack.graph, pack.junctions)
		var straight: LaneGraph.LanePath
		var curved: LaneGraph.LanePath
		for path in graph.paths:
			if path.is_connector and not path.curve_handles.is_empty():
				curved = path
			elif not path.is_connector and path.points.size() > 2:
				straight = path
			if straight != null and curved != null:
				break
		assert_object(straight).is_not_null()
		if straight != null:
			_check_lane_lookup(straight)
		if curved != null:
			_check_lane_lookup(curved)


func _check_lane_lookup(path: LaneGraph.LanePath) -> void:
	for i in range(130):
		var d := path.length * float(i - 1) / 127.0
		assert_float(path._sample_at(d)).is_equal_approx(_linear_sample(path, d), 0.00001)
	for d in path.cumulative:
		assert_float(path._sample_at(d)).is_equal_approx(_linear_sample(path, d), 0.00001)


static func _linear_sample(path: LaneGraph.LanePath, distance: float) -> float:
	if distance >= path.length:
		return path.cumulative.size() - 1
	var d := maxf(distance, 0.0)
	var i := 0
	while i < path.cumulative.size() - 2 and path.cumulative[i + 1] < d:
		i += 1
	var length := path.cumulative[i + 1] - path.cumulative[i]
	return i + (d - path.cumulative[i]) / length if length > 0.0 else i


## update-firefight-cover 3.1: people and boxes along a line, nearest first.
func test_query_segment_finds_people_and_boxes_along_a_line_nearest_first() -> void:
	var grid := WorldOccupancy.new()
	grid.add_person(Vector3(30, 0, 0.3), WorldOccupancy.Kind.PEDESTRIAN)  # 0: far, just beside the line
	grid.add_person(Vector3(10, 0, 0), WorldOccupancy.Kind.PEDESTRIAN)  # 1: near, on the line
	grid.add_person(Vector3(20, 0, 5), WorldOccupancy.Kind.PEDESTRIAN)  # 2: well off the line
	grid.add_person(Vector3(15, 0, 0), WorldOccupancy.Kind.OFFICER)  # 3: another kind
	var car := WorldOccupancy.ObstacleFootprint.new()
	car.centre = Vector3(25, 0, -1.0)
	car.half_size = Vector2(2.2, 0.9)
	car.kind = WorldOccupancy.Kind.TRAFFIC
	grid.add(car)  # 4: its near side is 0.1 m off the line
	var hits := Array(grid.query_segment(Vector3(0, 1, 0), Vector3(40, 1, 0), 0.25, WorldOccupancy.Kind.PEDESTRIAN | WorldOccupancy.Kind.TRAFFIC))
	assert_array(hits).is_equal([1, 4, 0])
	assert_array(Array(grid.query_segment(Vector3(0, 1, 0), Vector3(12, 1, 0), 0.25, WorldOccupancy.Kind.OFFICER))).is_empty()
	assert_array(Array(grid.query_segment(Vector3(0, 1, 0), Vector3(40, 1, 0), 0.25, WorldOccupancy.Kind.OFFICER))).is_equal([3])


## CodeRabbit on #268: circles go by where the line enters them, not by their closest approach,
## and a line past a box corner farther than the radius is not a hit.
func test_segment_order_is_by_entry_and_corners_are_exact() -> void:
	var grid := WorldOccupancy.new()
	grid.add_person(Vector3(10, 0, 0.74), WorldOccupancy.Kind.PEDESTRIAN)  # 0: entered later
	grid.add_person(Vector3(10.2, 0, -0.5), WorldOccupancy.Kind.PEDESTRIAN)  # 1: entered first
	var hits := grid.query_segment_hits(Vector3(0, 0, 0), Vector3(20, 0, 0), 0.25, WorldOccupancy.Kind.PEDESTRIAN)
	assert_int(hits.size()).is_equal(2)
	assert_int(int(hits[0].y)).is_equal(1)
	assert_float(hits[0].x * 20.0).is_equal_approx(9.641, 0.01)
	# A box at (10, 10), half (1, 2): this diagonal passes 0.283 m from its corner.
	var miss := WorldOccupancy.segment_box_t(Vector2(8, 15.4), Vector2(15.4, 8), Vector2(10, 10), Vector2.RIGHT, Vector2.DOWN, Vector2(1, 2), 0.25)
	assert_float(miss).is_equal(-1.0)
	var near := WorldOccupancy.segment_box_t(Vector2(8, 15.4), Vector2(15.4, 8), Vector2(10, 10), Vector2.RIGHT, Vector2.DOWN, Vector2(1, 2), 0.3)
	assert_float(near).is_greater_equal(0.0)
