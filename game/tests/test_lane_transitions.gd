extends GdUnitTestSuite
## The playground's examples of roads that change lanes at an intersection, as the game draws and
## drives them (add-lane-transitions).

const PACK := "res://../packs/proving-ground/road_graph.v0.json"

var _graph: RoadGraph
var _junctions: Dictionary


func before() -> void:
	_graph = RoadGraph.load_from_file(ProjectSettings.globalize_path(PACK))
	_junctions = JunctionBuilder.build_all(_graph)


## Lanes of River Road between x 250 and 350, where it has two each way.
func _wide_lanes(lanes: LaneGraph) -> Array[LaneGraph.LanePath]:
	var out: Array[LaneGraph.LanePath] = []
	for lp in lanes.paths:
		if lp.is_connector or lp.edge_id == "":
			continue
		var edge: RoadGraph.RoadEdge = _graph.edges[lp.edge_id]
		var mid := lp.position_at(lp.length * 0.5)
		if edge.name == "River Road" and mid.x > 255.0 and mid.x < 345.0 and edge.lanes_forward + edge.lanes_backward == 4:
			out.append(lp)
	return out


func test_the_ending_lane_merges_before_the_intersection() -> void:
	var lanes := _wide_lanes(LaneGraph.build(_graph, _junctions))
	assert_int(lanes.size()).is_equal(4)
	var ending := lanes.filter(func(lp: LaneGraph.LanePath) -> bool: return lp.merge_lane_index >= 0)
	assert_int(ending.size()).override_failure_message("lanes that end: %d" % ending.size()).is_equal(1)
	assert_float(ending[0].merge_taper_start).is_between(1.0, ending[0].length - 10.0)
	assert_bool(ending[0].direction_at(0.0).x < 0.0).is_true()  # westbound: two lanes become one


func test_the_road_is_no_wider_than_what_carries_on_where_it_meets_the_intersection() -> void:
	# 16 Lane crosses River Road at x 250: two lanes to its west, four to its east.
	for nid: String in _junctions:
		var at: Vector3 = _graph.nodes[nid].position
		if absf(at.x - 250.3) > 3.0 or absf(at.z - 249.0) > 3.0:
			continue
		var widths: Array[float] = []
		for eid: String in _graph.incident(nid):
			if _graph.edges[eid].name == "River Road":
				widths.append(_graph.edges[eid].width_m)
		assert_array(widths).contains_exactly([7.0, 7.0])
		return
	fail("no intersection at River Road and 16 Lane")


func test_the_halves_of_the_boulevard_stay_apart_up_to_both_intersections() -> void:
	var halves: Array[RoadGraph.RoadEdge] = []
	for eid: String in _graph.sorted_edge_ids():
		var e: RoadGraph.RoadEdge = _graph.edges[eid]
		if e.name == "Cross Boulevard" and e.oneway and e.polyline[0].z < 330.0 and e.polyline[-1].z < 330.0:
			halves.append(e)
	assert_int(halves.size()).is_equal(2)
	var trimmed: Array[PackedVector3Array] = []
	for e in halves:
		trimmed.append(RoadGeometry.trim(e.polyline, _junctions[e.from_node].trims[e.id], _junctions[e.to_node].trims[e.id]))
	for p in trimmed[0]:
		var nearest := INF
		for i in range(trimmed[1].size() - 1):
			var q := Geometry3D.get_closest_point_to_segment(p, trimmed[1][i], trimmed[1][i + 1])
			nearest = minf(nearest, Vector2(p.x - q.x, p.z - q.z).length())
		assert_float(nearest).override_failure_message("halves %.1f m apart at z %.0f" % [nearest, p.z]).is_greater(6.5)
