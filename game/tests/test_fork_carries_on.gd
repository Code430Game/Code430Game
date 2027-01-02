extends GdUnitTestSuite
## At a fork or merge the wide road carries on into the wide road, never into the ramp, however
## straight the ramp leaves it. Centretown's Highway 417 pinched to one lane at such an exit.


func _edge(id: String, from: String, to: String, pts: Array, road_class: String, lanes: int) -> Dictionary:
	return {"id": id, "from": from, "to": to, "name": id, "class": road_class, "oneway": true, "lanes_forward": lanes, "lanes_backward": 0,
		"width_m": lanes * 3.5, "length_m": 200.0, "speed_kph": 100, "layer": 0, "bridge": false, "tunnel": false, "osm_way_id": 1, "polyline": pts}


## A five-lane highway forks at x = 0: four lanes bend away a little and the exit runs dead straight.
func _fork(exit_class: String = "motorway_link") -> RoadGraph:
	return RoadGraph.from_dict({"nodes": [
		{"id": "a", "position": [-200, 0, 0]}, {"id": "n", "position": [0, 0, 0], "junction_type": "fork"},
		{"id": "b", "position": [200, 0, 6]}, {"id": "c", "position": [200, 0, 0]}],
		"edges": [
			_edge("in", "a", "n", [[-200, 0, 0], [0, 0, 0]], "motorway", 5),
			_edge("main", "n", "b", [[0, 0, 0], [200, 0, 6]], "motorway", 4),
			_edge("exit", "n", "c", [[0, 0, 0], [200, 0, 0]], exit_class, 1)],
		"pedestrian_ways": [], "bus_stops": []})


func test_the_highway_carries_on_into_the_highway_not_the_straighter_exit() -> void:
	for exit_class: String in ["motorway_link", "motorway"]:
		var g := _fork(exit_class)
		assert_str(g.through_partner(g.edges["in"], "n")).is_equal("main")
		assert_str(g.through_partner(g.edges["main"], "n")).is_equal("in")
		assert_str(g.through_partner(g.edges["exit"], "n")).is_equal("")


func test_a_link_wider_than_the_road_beside_it_carries_on() -> void:
	var g := _fork()
	g.edges["main"].width_m = 3.5
	g.edges["exit"].width_m = 10.5
	assert_str(g.through_partner(g.edges["in"], "n")).is_equal("exit")
	g.edges["main"].width_m = 10.5  # as wide: the link is the ramp
	assert_str(g.through_partner(g.edges["in"], "n")).is_equal("main")


func test_its_lanes_stay_side_by_side_up_to_the_fork() -> void:
	var g := _fork()
	var lanes := LaneGraph.build(g, JunctionBuilder.build_all(g))
	var ends: Array[float] = []
	for lp in lanes.paths:
		if lp.edge_id == "in":
			ends.append(lp.points[-1].z)
	ends.sort()
	assert_int(ends.size()).is_equal(5)
	assert_float(ends[-1] - ends[0]).is_greater(10.0)
