extends GdUnitTestSuite
## Counts work for 600 deterministic steps on the Double Cross and in Ottawa.

const STEPS := 600
const DELTA := 1.0 / 60.0
const BUDGET_PATH := "res://tests/data/occupancy_budget.json"
const METRICS := ["entries", "cells", "queries", "candidates", "lanes_stamped",
	"intervals_stamped", "route_queries", "route_lanes", "intervals_read", "lanes_considered", "segments_tested"]
const TESTBED := preload("res://scenes/play_testbed.gd")
const OTTAWA_TRAFFIC_CAP := 150
const OTTAWA_PEDESTRIAN_CAP := 120
# The lap's roads in driving order (tools/proving_ground/roads.json).
const LAP_WAYS := ["w1110", "w1000", "w1111", "w1115", "w1116", "w1112", "w1001", "w1119", "w1002",
	"w1121", "w1102", "w1103", "w1104"]
const PARK_EDGE := "w1121.2"  # 500 m of highway with no ramps, in the south-east


func test_occupancy_budget_driving_the_lap() -> void:
	_check_budget("lap", _measure(false))


func test_occupancy_budget_parked_across_two_lanes() -> void:
	_check_budget("parked", _measure(true))


@warning_ignore("unused_parameter")
func test_occupancy_budget_ottawa_centretown(timeout := 30000) -> void:
	var pack := SharedPacks.get_pack(TESTBED.PACK_ID)
	assert_object(pack).is_not_null()
	var spawn := pack.spawn_transform()
	var world: Node3D = auto_free(Node3D.new())
	add_child(world)
	var streamer: ChunkStreamer = auto_free(ChunkStreamer.new())
	add_child(streamer)
	streamer.set_process(false)
	streamer.setup(pack, world)
	assert_int(streamer.build_now(spawn.origin)).is_greater(0)

	# Use the testbed's controller and real player car without starting its scene or UI.
	var driver: TESTBED = auto_free(TESTBED.new())
	driver._pack = pack
	driver._autodrive_edge = pack.spawn_edge()
	driver._autodrive_distance = 20.0
	driver._car = TESTBED.CAR_SCENE.instantiate()
	world.add_child(driver._car)
	driver._car.global_transform = spawn
	driver._car.set_spawn(spawn)

	var grid := WorldOccupancy.new()
	grid.measure_cost = true
	var traffic: TrafficManager = auto_free(TrafficManager.new())
	add_child(traffic)
	traffic.enabled = false
	traffic.max_agents = OTTAWA_TRAFFIC_CAP
	traffic.occupancy = grid
	traffic.anchors = PackedVector3Array([spawn.origin])
	traffic.setup(LaneGraph.build(pack.graph, pack.junctions), pack.graph)
	traffic.lane_occupancy.measure_cost = true

	var peds: PedestrianManager = auto_free(PedestrianManager.new())
	add_child(peds)
	peds.enabled = false
	peds.max_agents = OTTAWA_PEDESTRIAN_CAP
	peds.occupancy = grid
	peds.anchors = traffic.anchors
	peds.walk = WalkGraph.build(pack.graph.pedestrian)
	peds.road_graph = pack.graph
	peds.traffic = traffic
	peds._link_crossings()
	for attempt in range(OTTAWA_TRAFFIC_CAP * 10):
		if traffic.agents.size() == traffic.max_agents:
			break
		traffic._spawn_one()
	for attempt in range(OTTAWA_PEDESTRIAN_CAP * 10):
		if peds.agents.size() == peds.max_agents:
			break
		peds._spawn_one()
	assert_int(traffic.agents.size()).is_equal(OTTAWA_TRAFFIC_CAP)
	assert_int(peds.agents.size()).is_equal(OTTAWA_PEDESTRIAN_CAP)

	var totals := PackedFloat64Array()
	totals.resize(METRICS.size())
	var grid_usec := 0
	var rebuild_usec := 0
	var query_usec := 0
	var crossing_frames := 0
	for frame in range(STEPS):
		await get_tree().physics_frame
		driver._autodrive_step()
		var position := driver._car.global_position
		traffic.anchors = PackedVector3Array([position])
		peds.anchors = traffic.anchors
		grid.begin_frame(DELTA)
		grid.add_body(driver._car, WorldOccupancy.Kind.PLAYER_CAR)
		peds.register_occupancy(grid, DELTA)
		for i in range(1, grid.entries_added):
			if grid.entry(i).on_crossing:
				crossing_frames += 1
				break
		traffic._frame += 1
		traffic.signals.time += DELTA
		traffic.step(DELTA)
		peds._frame += 1
		peds.step(DELTA)
		_accumulate(totals, grid, traffic.lane_occupancy)
		grid_usec += grid.cost_usec
		rebuild_usec += traffic.lane_occupancy.rebuild_usec
		query_usec += traffic.lane_occupancy.query_usec
	assert_int(crossing_frames).is_greater(STEPS / 2)
	assert_float(spawn.origin.distance_to(driver._car.global_position)).is_greater(20.0)
	print("occupancy Ottawa timing %.2f µs grid, %.2f µs rebuild, %.2f µs queries per frame (%d crossing frames)" % [
		float(grid_usec) / STEPS, float(rebuild_usec) / STEPS, float(query_usec) / STEPS, crossing_frames])
	_check_budget("ottawa", _means(totals))


func _accumulate(totals: PackedFloat64Array, grid: WorldOccupancy, lanes: LaneOccupancy) -> void:
	var counts: Array[int] = [grid.entries_added, grid.cells_touched + grid.cells_visited, grid.query_calls,
		grid.candidates_tested, lanes.lanes_stamped, lanes.intervals_stamped, lanes.route_queries,
		lanes.route_lanes, lanes.intervals_read, lanes.lanes_considered, lanes.segments_tested]
	for i in range(totals.size()):
		totals[i] += counts[i]


func _means(totals: PackedFloat64Array) -> PackedFloat64Array:
	for i in range(totals.size()):
		totals[i] /= STEPS
	return totals


func _measure(parked: bool) -> PackedFloat64Array:
	var pack := SharedPacks.get_pack("code430.proving-ground")
	assert_object(pack).is_not_null()
	var traffic: TrafficManager = auto_free(TrafficManager.new())
	add_child(traffic)
	traffic.enabled = false
	traffic.occupancy = WorldOccupancy.new()
	traffic.setup(LaneGraph.build(pack.graph, pack.junctions), pack.graph)
	var lap: Array[LaneGraph.LanePath] = []
	for way: String in LAP_WAYS:
		for path in traffic.lanes.paths:
			if not path.is_connector and path.edge_id.get_slice(".", 0) == way and path.lane_index == 0:
				var edge: RoadGraph.RoadEdge = pack.graph.edges[path.edge_id]
				if path.direction_at(0.0).dot(edge.polyline[1] - edge.polyline[0]) > 0.0:
					lap.append(path)
	var lap_length := 0.0
	var park_lane: LaneGraph.LanePath
	for path in lap:
		lap_length += path.length
		if path.edge_id == PARK_EDGE:
			park_lane = path
	assert_object(park_lane).is_not_null()
	var park_distance := park_lane.length * 0.5
	var park_heading := park_lane.direction_at(park_distance)
	var park_right := park_heading.cross(Vector3.UP)
	var park_position := park_lane.position_at(park_distance) + park_right * 1.75
	var grid := traffic.occupancy
	var totals := PackedFloat64Array()
	totals.resize(METRICS.size())
	_seed_traffic(traffic, lap, lap_length)
	for frame in range(STEPS):
		var station := lap_length * frame / STEPS
		var path := lap[0]
		for section in lap:
			path = section
			if station <= section.length:
				break
			station -= section.length
		var position := park_position if parked else path.position_at(station)
		var heading := park_heading.rotated(Vector3.UP, PI / 3.0) if parked else path.direction_at(station)
		grid.begin_frame()
		var player := WorldOccupancy.ObstacleFootprint.new()
		player.centre = position
		player.kind = WorldOccupancy.Kind.PLAYER_CAR
		player.forward = Vector2(heading.x, heading.z)
		player.right = Vector2(-heading.z, heading.x)
		player.half_size = Vector2(0.9, 4.0 if parked else 2.15)
		player.height = Vector2(position.y, position.y + 1.5)
		player.velocity = Vector3.ZERO if parked else heading * (lap_length / (STEPS * DELTA))
		grid.add(player)
		traffic.anchors = PackedVector3Array([position])
		traffic.signals.time += DELTA
		traffic.step(DELTA)
		grid.query_circle(position + Vector3(4, 0, 4), 25.0, WorldOccupancy.Kind.PLAYER_CAR | WorldOccupancy.Kind.TRAFFIC)
		_accumulate(totals, grid, traffic.lane_occupancy)
	if parked:
		var blocked := 0
		var probe := TrafficAgent.new()
		for path in traffic.lanes.paths:
			if path.edge_id == park_lane.edge_id:
				var approach := maxf(path.closest(park_position).x - 10.0, 0.0)
				if traffic._sidestep_gap(probe, path, approach, 20.0) < INF:
					blocked += 1
		assert_int(blocked).is_equal(2)
	return _means(totals)


func _seed_traffic(traffic: TrafficManager, lap: Array[LaneGraph.LanePath], lap_length: float) -> void:
	var spacing := lap_length / traffic.max_agents
	for i in range(traffic.max_agents):
		var station := (i + traffic.rng.randf_range(0.1, 0.9)) * spacing
		for path in lap:
			if station > path.length:
				station -= path.length
				continue
			var car := TrafficAgent.new()
			car.path_id = path.id
			car.distance = station
			car.speed = path.speed_kph / 3.6 * 0.5
			traffic._place_agent(car, path)
			traffic.agents.append(car)
			break
	assert_int(traffic.agents.size()).is_equal(traffic.max_agents)


func _check_budget(scenario: String, measured: PackedFloat64Array) -> void:
	print("occupancy budget %s %s" % [scenario, measured])
	var budgets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BUDGET_PATH))
	for i in range(METRICS.size()):
		var limit := float(budgets[scenario][METRICS[i]])
		assert_float(measured[i]).override_failure_message(
			"%s %s averaged %.4f, budget %.4f" % [scenario, METRICS[i], measured[i], limit]).is_less_equal(limit)
