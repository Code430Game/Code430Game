extends GdUnitTestSuite
## Lane paths: offsets, directions, legal connectors, dead-end U-turns.


func _graph(specs: Array) -> RoadGraph:
	var nodes := {}
	var edges := []
	for spec in specs:
		var pl: Array = spec["pl"]
		for p in [pl[0], pl[pl.size() - 1]]:
			var id := "n_%d_%d" % [int(p[0]), int(p[2])]
			nodes[id] = {"id": id, "position": p, "ground_y": 0, "junction_type": "junction"}
		edges.append({
			"id": spec["id"], "from": "n_%d_%d" % [int(pl[0][0]), int(pl[0][2])], "to": "n_%d_%d" % [int(pl[pl.size() - 1][0]), int(pl[pl.size() - 1][2])],
			"polyline": pl, "class": spec.get("class", "secondary"), "lanes_forward": spec.get("lf", 1), "lanes_backward": spec.get("lb", 1),
			"oneway": spec.get("lb", 1) == 0, "speed_kph": 50, "width_m": spec.get("w", 7.0), "layer": 0, "bridge": false, "tunnel": false,
			"name": spec["id"], "osm_way_id": 1, "defaulted_fields": [], "access": null, "length_m": 100.0,
		})
	return RoadGraph.from_dict({"meta": {}, "nodes": nodes.values(), "edges": edges, "pedestrian_ways": []})


func test_two_way_road_lanes_on_the_right() -> void:
	var g := _graph([{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 1, "lb": 1, "w": 7.0}])
	var lg := LaneGraph.build(g, {})
	var lanes := lg.paths.filter(func(p: LaneGraph.LanePath) -> bool: return not p.is_connector)
	assert_int(lanes.size()).is_equal(2)
	var fwd: LaneGraph.LanePath = lanes[0]
	var back: LaneGraph.LanePath = lanes[1]
	# Travelling +x, right of travel is +z (south): the forward lane sits at z = +1.75.
	assert_float(fwd.points[0].z).is_equal_approx(1.75, 1e-4)
	assert_float(fwd.points[0].x).is_less(fwd.points[fwd.points.size() - 1].x)
	assert_float(back.points[0].z).is_equal_approx(-1.75, 1e-4)
	assert_float(back.points[0].x).is_greater(back.points[back.points.size() - 1].x)
	assert_float(fwd.length).is_equal_approx(100.0, 1e-3)


func test_one_way_three_lanes() -> void:
	var g := _graph([{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 3, "lb": 0, "w": 10.5}])
	var lg := LaneGraph.build(g, {})
	var zs := []
	for p in lg.paths:
		if not p.is_connector:
			zs.append(snappedf(p.points[0].z, 0.01))
			assert_float(p.points[0].x).is_less(p.points[1].x)
	assert_array(zs).contains_exactly_in_any_order([-3.5, 0.0, 3.5])


func test_cross_connectors_are_legal_and_prefer_straight() -> void:
	# Two-way east-west, one-way northbound (toward -z) north-south.
	var g := _graph([
		{"id": "w1.0", "pl": [[-100, 0, 0], [0, 0, 0]]},
		{"id": "w2.0", "pl": [[0, 0, 0], [100, 0, 0]]},
		{"id": "w3.0", "pl": [[0, 0, 100], [0, 0, 0]], "lf": 1, "lb": 0},
		{"id": "w4.0", "pl": [[0, 0, 0], [0, 0, -100]], "lf": 1, "lb": 0},
	])
	var lg := LaneGraph.build(g, JunctionBuilder.build_all(g))
	# The eastbound lane of w1 arriving at the centre may go: straight (w2 fwd), left/north (w4), but not w3 (one-way toward the centre).
	var east: LaneGraph.LanePath = null
	for p in lg.paths:
		if p.edge_id == "w1.0" and p.points[0].x < p.points[p.points.size() - 1].x:
			east = p
	assert_object(east).is_not_null()
	var targets := []
	var best_straight := -2.0
	var best_target := ""
	for cid in east.next:
		var c: LaneGraph.LanePath = lg.paths[cid]
		assert_bool(c.is_connector).is_true()
		var t: LaneGraph.LanePath = lg.paths[c.next[0]]
		targets.append(t.edge_id)
		if c.straightness > best_straight:
			best_straight = c.straightness
			best_target = t.edge_id
	assert_array(targets).contains_exactly_in_any_order(["w2.0", "w4.0"])  # no U-turn while other exits exist
	assert_str(best_target).is_equal("w2.0")


func test_dead_end_gets_a_u_turn() -> void:
	var g := _graph([{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]]}])
	var lg := LaneGraph.build(g, {})
	var fwd: LaneGraph.LanePath = lg.paths[0]
	assert_int(fwd.next.size()).is_equal(1)
	var u: LaneGraph.LanePath = lg.paths[fwd.next[0]]
	assert_bool(u.is_connector).is_true()
	var back: LaneGraph.LanePath = lg.paths[u.next[0]]
	assert_str(back.edge_id).is_equal("w1.0")
	assert_float(back.points[0].x).is_greater(back.points[back.points.size() - 1].x)


func test_a_short_road_between_two_junctions_keeps_its_lanes() -> void:
	# George Street at a lot entrance: 6 m of road between two crossroads, both trimming more
	# than half of it. Traffic must drive through, not see two dead ends and U-turn.
	var g := _graph([
		{"id": "w1.0", "pl": [[-100, 0, 0], [0, 0, 0]]},
		{"id": "w2.0", "pl": [[0, 0, 0], [6, 0, 0]]},
		{"id": "w3.0", "pl": [[6, 0, 0], [100, 0, 0]]},
		{"id": "w4.0", "pl": [[0, 0, 0], [0, 0, -60]]},
		{"id": "w5.0", "pl": [[6, 0, 0], [6, 0, 60]]},
	])
	var junctions := JunctionBuilder.build_all(g)
	var trims := float(junctions["n_0_0"].trims.get("w2.0", 0.0)) + float(junctions["n_6_0"].trims.get("w2.0", 0.0))
	assert_float(trims).is_greater(6.0)
	var lg := LaneGraph.build(g, junctions)
	var short := lg.paths.filter(func(p: LaneGraph.LanePath) -> bool: return p.edge_id == "w2.0")
	assert_int(short.size()).is_equal(2)
	for p: LaneGraph.LanePath in lg.paths:
		if p.is_connector:
			var a := p.points[1] - p.points[0]
			var b := p.points[-1] - p.points[-2]
			assert_float(Vector2(a.x, a.z).normalized().dot(Vector2(b.x, b.z).normalized())) \
				.override_failure_message("a U-turn at %s" % p.junction_node).is_greater(-0.5)
	# Eastbound from w1 reaches w3 through the short road.
	var east: LaneGraph.LanePath = lg.paths.filter(func(p: LaneGraph.LanePath) -> bool: return p.edge_id == "w1.0" and p.points[-1].x > p.points[0].x)[0]
	var reached := {}
	var frontier: Array[int] = [east.id]
	while not frontier.is_empty():
		var id: int = frontier.pop_back()
		if reached.has(id):
			continue
		reached[id] = true
		frontier.append_array(Array(lg.paths[id].next))
	var edges := {}
	for id: int in reached:
		edges[lg.paths[id].edge_id] = true
	assert_bool(edges.has("w3.0")).is_true()


func test_position_and_direction_along_path() -> void:
	var g := _graph([{"id": "w1.0", "pl": [[0, 0, 0], [50, 0, 0], [50, 0, 50]], "lf": 1, "lb": 0, "w": 3.0}])
	var lg := LaneGraph.build(g, {})
	var p: LaneGraph.LanePath = lg.paths[0]
	assert_float(p.length).is_equal_approx(100.0, 0.5)
	assert_that(p.position_at(25.0)).is_equal_approx(Vector3(25, 0, 0), Vector3(0.6, 0.1, 0.6))
	assert_that(p.direction_at(80.0)).is_equal_approx(Vector3(0, 0, 1), Vector3(0.05, 0.05, 0.05))


## Connectors leaving `lane` as {target lane id: lateral shift in metres}.
func _targets(lg: LaneGraph, lane: LaneGraph.LanePath) -> Dictionary:
	var out := {}
	for cid in lane.next:
		var c: LaneGraph.LanePath = lg.paths[cid]
		var t: LaneGraph.LanePath = lg.paths[c.next[0]]
		out[t.id] = absf(t.points[0].z - lane.points[lane.points.size() - 1].z)
	return out


func _lanes_of(lg: LaneGraph, edge_id: String) -> Array:
	return lg.paths.filter(func(p: LaneGraph.LanePath) -> bool: return not p.is_connector and p.edge_id == edge_id)


func test_a_road_continuing_past_a_node_keeps_each_car_in_its_lane() -> void:
	# #93, #107: two lanes eastbound, split into two edges at x = 100. Each lane goes on into
	# the lane beside it, never across to the other one.
	var g := _graph([
		{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 2, "lb": 0, "w": 7.0},
		{"id": "w2.0", "pl": [[100, 0, 0], [200, 0, 0]], "lf": 2, "lb": 0, "w": 7.0},
	])
	var lg := LaneGraph.build(g, {})
	for lane in _lanes_of(lg, "w1.0"):
		var t := _targets(lg, lane)
		assert_int(t.size()).is_equal(1)
		assert_float(t.values()[0]).is_less(0.1)


func test_an_added_lane_is_fed_and_a_dropped_lane_merges() -> void:
	var g := _graph([
		{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 1, "lb": 0, "w": 3.5},
		{"id": "w2.0", "pl": [[100, 0, 0], [200, 0, 0]], "lf": 2, "lb": 0, "w": 7.0},
		{"id": "w3.0", "pl": [[200, 0, 0], [300, 0, 0]], "lf": 1, "lb": 0, "w": 3.5},
	])
	var lg := LaneGraph.build(g, {})
	var one: LaneGraph.LanePath = _lanes_of(lg, "w1.0")[0]
	assert_int(_targets(lg, one).size()).is_equal(2)  # the new lane starts from the only lane there was
	for lane in _lanes_of(lg, "w2.0"):
		assert_int(_targets(lg, lane).size()).is_equal(1)  # both lanes go on into the single lane


func test_a_turn_still_reaches_every_lane_of_the_road_it_turns_into() -> void:
	var g := _graph([
		{"id": "w1.0", "pl": [[-100, 0, 0], [0, 0, 0]], "lf": 1, "lb": 0, "w": 3.5},
		{"id": "w2.0", "pl": [[0, 0, 0], [0, 0, 100]], "lf": 2, "lb": 0, "w": 7.0},
	])
	var lg := LaneGraph.build(g, {})
	assert_int(_targets(lg, _lanes_of(lg, "w1.0")[0]).size()).is_equal(2)


func test_in_ottawa_a_car_going_straight_on_joins_the_nearest_lane() -> void:
	# Each straight-on connector leads into the lane of the next road that starts nearest where
	# the car's lane ends, or feeds a lane that only starts there (nothing else reaches it).
	# Before #93 / #107 a car could take any lane of the next road, hopping across.
	var pack := MapPack.new()
	assert_bool(pack.load(PackLocator.find_pack("code430.ottawa-centretown"))).is_true()
	var lg := LaneGraph.build(pack.graph, pack.junctions)
	var lanes_of_road := {}
	for p in lg.paths:
		if not p.is_connector:
			if not lanes_of_road.has(p.edge_id):
				lanes_of_road[p.edge_id] = []
			lanes_of_road[p.edge_id].append(p)
	var feeders := {}  # lane id -> lanes whose straight-on connectors reach it
	var from_lane := {}  # connector id -> the lane it leaves
	for p in lg.paths:
		if p.is_connector:
			continue
		for cid in p.next:
			from_lane[cid] = p
			var t: int = lg.paths[cid].next[0]
			var tl: LaneGraph.LanePath = lg.paths[t]
			if tl.edge_id == p.edge_id or p.direction_at(p.length).dot(tl.direction_at(0.0)) < LaneGraph.THROUGH_COS:
				continue  # only straight-on feeders count: a turn may also reach a new lane
			if not feeders.has(t):
				feeders[t] = []
			feeders[t].append(p.id)
	var bad := 0
	var example := ""
	var checked := 0
	for c in lg.paths:
		if not c.is_connector or c.next.is_empty() or not from_lane.has(c.id):
			continue
		var a: LaneGraph.LanePath = from_lane[c.id]
		var b: LaneGraph.LanePath = lg.paths[c.next[0]]
		if b.edge_id == a.edge_id or a.direction_at(a.length).dot(b.direction_at(0.0)) < LaneGraph.THROUGH_COS:
			continue  # a turn or a U-turn
		checked += 1
		var end := a.points[a.points.size() - 1]
		var incoming_heading := a.direction_at(a.length)
		var same_way := (lanes_of_road[b.edge_id] as Array).filter(
			func(l: LaneGraph.LanePath) -> bool: return incoming_heading.dot(l.direction_at(0.0)) >= LaneGraph.THROUGH_COS)
		var nearest: LaneGraph.LanePath = LaneGraph._nearest_start(same_way, end)  # lanes leaving this end of the road
		if nearest != b and (feeders[b.id] as Array).size() > 1:
			bad += 1
			example = "lane %d (%s) into lane %d of %s at %s" % [a.id, a.edge_id, b.id, b.edge_id, end.snapped(Vector3.ONE)]
	assert_int(checked).is_greater(5000)
	assert_int(bad).override_failure_message("%d straight-on connectors hop a lane, e.g. %s" % [bad, example]).is_equal(0)


const REVERSAL_COS := cos(deg_to_rad(150.0))
const HIGHWAY_CLASSES := ["motorway", "motorway_link", "trunk", "trunk_link"]


func test_proving_ground_has_no_illegal_reversal_connectors() -> void:
	_assert_no_illegal_reversals("code430.proving-ground")


func test_ottawa_has_no_illegal_reversal_connectors() -> void:
	_assert_no_illegal_reversals("code430.ottawa-centretown")


func _assert_no_illegal_reversals(pack_id: String) -> void:
	var pack := MapPack.new()
	if not pack.load(PackLocator.find_pack(pack_id)):
		assert_bool(false).override_failure_message("Could not load " + pack_id).is_true()
		return
	var lg := LaneGraph.build(pack.graph, pack.junctions)
	var illegal := 0
	for lane in lg.paths:
		if lane.is_connector or lane.parking_only:
			continue
		var has_other_exit := false
		for connector_id in lane.next:
			var connector: LaneGraph.LanePath = lg.paths[connector_id]
			if not connector.parking_only and connector.straightness >= REVERSAL_COS:
				has_other_exit = true
		for connector_id in lane.next:
			var connector: LaneGraph.LanePath = lg.paths[connector_id]
			var exit: LaneGraph.LanePath = lg.paths[connector.next[0]]
			if exit.edge_id == lane.edge_id or connector.straightness >= REVERSAL_COS:
				continue
			if has_other_exit or lane.road_class in HIGHWAY_CLASSES or exit.road_class in HIGHWAY_CLASSES:
				illegal += 1
	assert_int(illegal).override_failure_message("%s has %d illegal reversal connectors" % [pack_id, illegal]).is_equal(0)


func test_motorway_car_crosses_proving_ground_junction_without_reversing() -> void:
	var pack := MapPack.new()
	if not pack.load(PackLocator.find_pack("code430.proving-ground")):
		assert_bool(false).override_failure_message("Could not load proving ground").is_true()
		return
	var lg := LaneGraph.build(pack.graph, pack.junctions)
	var manager: TrafficManager = auto_free(TrafficManager.new())
	add_child(manager)
	manager.setup(lg)
	manager.enabled = false
	var tested := 0
	var failures := 0
	var junction := Vector3(121, 61, -44)
	for lane in lg.paths:
		if lane.is_connector or lane.road_class != "motorway":
			continue
		var endpoint := lane.position_at(lane.length)
		if endpoint.distance_to(junction) > 25.0:
			continue
		tested += 1
		manager.anchors = PackedVector3Array([endpoint])
		for seed_index in range(64):
			manager.rng.seed = seed_index
			var car := TrafficAgent.new()
			car.path_id = lane.id
			car.distance = lane.length - 0.1
			car.speed = 10.0
			car.transform.origin = endpoint
			manager.agents.append(car)
			manager.step(0.05)
			manager.agents.clear()
			var path: LaneGraph.LanePath = lg.paths[car.path_id]
			if path == lane or path.straightness < REVERSAL_COS:
				failures += 1
	assert_int(tested).is_greater(0)
	assert_int(failures).override_failure_message("%d motorway cars failed to cross without reversing" % failures).is_equal(0)


func test_local_reversal_is_kept_when_it_is_the_only_exit() -> void:
	var lg := LaneGraph.build(_graph([
		{"id": "approach", "pl": [[-100, 0, 0], [0, 0, 0]], "lb": 0},
		{"id": "return", "pl": [[0, 0, 0], [-100, 0, 5]], "lb": 0},
	]), {})
	assert_array(_targets(lg, lg.paths[0]).keys()).contains_exactly([lg.paths[1].id])


func test_highway_and_link_reversals_are_blocked_even_without_another_exit() -> void:
	for road_class: String in HIGHWAY_CLASSES:
		for classes: Array in [[road_class, "secondary"], ["secondary", road_class]]:
			var lg := LaneGraph.build(_graph([
				{"id": "approach", "pl": [[-100, 0, 0], [0, 0, 0]], "lb": 0, "class": classes[0]},
				{"id": "return", "pl": [[0, 0, 0], [-100, 0, 5]], "lb": 0, "class": classes[1]},
			]), {})
			assert_int(lg.paths[0].next.size()).is_equal(0)


func test_an_added_lane_starts_on_its_neighbour_inside_the_road_taper() -> void:
	var graph := _graph([
		{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 2, "lb": 0, "w": 7.0},
		{"id": "w2.0", "pl": [[100, 0, 0], [200, 0, 0]], "lf": 3, "lb": 0, "w": 10.5},
	])
	var lg := LaneGraph.build(graph, {})
	var edge: RoadGraph.RoadEdge = graph.edges["w2.0"]
	var taper := RoadMeshBuilder.taper_for(graph, edge, {})
	var wider := _lanes_of(lg, edge.id)
	var neighbour: LaneGraph.LanePath = wider[1]
	var added: LaneGraph.LanePath = wider[2]
	assert_float(added.points[0].distance_to(neighbour.points[0])).is_less(0.5)
	assert_float(added.points[-1].distance_to(neighbour.points[-1])).is_greater(3.0)
	for lane: LaneGraph.LanePath in wider:
		for point in lane.points:
			var half_width := RoadMeshBuilder.half_width_at(5.25, point.x - 100.0, 100.0, taper)
			assert_float(absf(point.z)).is_less_equal(half_width)
	var continuing: LaneGraph.LanePath = lg.paths[1]
	assert_int(continuing.next.size()).is_equal(2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 430
	for sample in range(20):
		var connector: LaneGraph.LanePath = lg.paths[lg.choose_next(continuing, rng)]
		assert_int(connector.next[0]).is_equal(neighbour.id)


func test_an_added_lane_follows_the_fast_road_taper() -> void:
	var graph := _graph([
		{"id": "w1.0", "pl": [[0, 0, 0], [100, 0, 0]], "lf": 2, "lb": 0, "w": 7.0},
		{"id": "w2.0", "pl": [[100, 0, 0], [300, 0, 0]], "lf": 3, "lb": 0, "w": 10.5},
	])
	var edge: RoadGraph.RoadEdge = graph.edges["w2.0"]
	edge.speed_kph = 100
	var lg := LaneGraph.build(graph, {})
	var taper := RoadMeshBuilder.taper_for(graph, edge, {})
	var wider := _lanes_of(lg, edge.id)
	var neighbour: LaneGraph.LanePath = wider[1]
	var added: LaneGraph.LanePath = wider[2]
	assert_float(added.points[0].distance_to(neighbour.points[0])).is_less(0.5)
	assert_float(added.points[-1].distance_to(neighbour.points[-1])).is_greater(3.0)
	for lane: LaneGraph.LanePath in wider:
		for point in lane.points:
			var half_width := RoadMeshBuilder.half_width_at(5.25, point.x - 100.0, 200.0, taper)
			assert_float(absf(point.z)).is_less_equal(half_width)
	var sampled_long_taper := false
	for point: Vector3 in added.points:
		if is_equal_approx(point.x, 160.0):
			sampled_long_taper = true
			assert_float(absf(point.z)).is_less(4.375)
	assert_bool(sampled_long_taper).is_true()


func test_ottawa_through_handoffs_are_within_one_lane_and_five_degrees() -> void:
	_assert_through_connector_geometry("code430.ottawa-centretown")


func test_proving_ground_through_handoffs_are_within_one_lane_and_five_degrees() -> void:
	_assert_through_connector_geometry("code430.proving-ground")


func _assert_through_connector_geometry(pack_id: String) -> void:
	var pack := MapPack.new()
	if not pack.load(PackLocator.find_pack(pack_id)):
		assert_bool(false).override_failure_message("Could not load " + pack_id).is_true()
		return
	var lg := LaneGraph.build(pack.graph, pack.junctions)
	var handoffs := 0
	var curves := 0
	var bad_handoffs := 0
	var bad_curves := 0
	for lane in lg.paths:
		if lane.is_connector or lane.parking_only:
			continue
		var heading := lane.direction_at(lane.length)
		for cid in lane.next:
			var connector: LaneGraph.LanePath = lg.paths[cid]
			var exit: LaneGraph.LanePath = lg.paths[connector.next[0]]
			if exit.parking_only or connector.straightness < LaneGraph.THROUGH_COS:
				continue
			var exit_heading := exit.direction_at(0.0)
			if connector.through_heading != Vector3.ZERO:
				handoffs += 1
				var edge: RoadGraph.RoadEdge = pack.graph.edges[exit.edge_id]
				var width := edge.carriageway_m() / (edge.lanes_forward + edge.lanes_backward)
				var offset := connector.points[-1] - exit.points[0]
				offset.y = 0.0
				var snap := rad_to_deg(connector.through_heading.angle_to(exit_heading))
				if snap > 5.01 or offset.length() > width + 0.001:
					bad_handoffs += 1
			else:
				curves += 1
				if connector.position_at(connector.length).distance_to(exit.points[0]) > 0.001 or (
						rad_to_deg(connector.direction_at(0.0).angle_to(heading)) > 0.05) or (
						rad_to_deg(connector.direction_at(connector.length).angle_to(exit_heading)) > 0.05):
					bad_curves += 1
	assert_int(bad_handoffs).override_failure_message("%s has %d excessive lane-change hand-offs" % [pack_id, bad_handoffs]).is_equal(0)
	assert_int(bad_curves).is_equal(0)
	assert_int(handoffs).is_greater(0)
	assert_int(curves).is_greater(0)
