extends GdUnitTestSuite
## The lap timer (add-proving-ground): a crossing starts a lap, the next ends it and keeps the
## best, a reverse does not count, off the loop the readout hides and the lap resets.

const LINE_X := -6.0  # the southbound carriageway
const LINE_Y := 66.0  # it climbs past the start line

var _pack: MapPack
var _timer: LapTimer


func before() -> void:
	var dir := PackLocator.find_pack("code430.proving-ground")
	assert_str(dir).is_not_empty()
	_pack = MapPack.new()
	assert_bool(_pack.load(dir)).is_true()


func before_test() -> void:
	_timer = LapTimer.new()
	assert_bool(_timer.load(_pack.pack_dir)).is_true()


## Drives straight along the vertical from z0 to z1 at x, `seconds` long, in small steps.
func _drive(x: float, z0: float, z1: float, seconds: float) -> void:
	var steps := 20
	for i in range(1, steps + 1):
		var z := lerpf(z0, z1, float(i) / steps)
		_timer.update(Vector3(x, LINE_Y, z), _pack.graph, seconds / steps)


func test_crossing_the_line_starts_a_lap_and_the_next_crossing_keeps_the_best() -> void:
	_drive(LINE_X, -260.0, -200.0, 2.0)  # still north of the line at z = -180
	assert_bool(_timer.visible).is_true()
	assert_float(_timer.current_s).is_equal(-1.0)
	_drive(LINE_X, -200.0, -160.0, 2.0)  # over the line
	assert_float(_timer.current_s).is_between(0.0, 1.0)
	assert_str(_timer.readout()).starts_with("LAP  0:0")
	# Pretend a lap of 90 s passed on the loop road, then come back round and cross again.
	_timer.update(Vector3(LINE_X, LINE_Y, -150.0), _pack.graph, 90.0)
	_drive(LINE_X, -260.0, -200.0, 1.0)
	_drive(LINE_X, -200.0, -160.0, 1.0)
	assert_float(_timer.best_s).is_between(90.0, 95.0)
	assert_float(_timer.last_s).is_between(90.0, 95.0)
	assert_float(_timer.current_s).is_between(0.0, 1.0)
	assert_str(_timer.readout()).contains("BEST 1:3")


func test_a_reverse_over_the_line_does_not_count() -> void:
	_drive(LINE_X, -200.0, -160.0, 2.0)
	assert_float(_timer.current_s).is_between(0.0, 1.0)
	# Back up over the line and forward again straight away: within the re-arm time.
	_drive(LINE_X, -160.0, -200.0, 1.0)
	_drive(LINE_X, -200.0, -160.0, 1.0)
	assert_float(_timer.best_s).is_equal(INF)
	assert_float(_timer.current_s).is_between(2.0, 4.0)


func test_off_the_loop_hides_and_resets() -> void:
	_drive(LINE_X, -200.0, -160.0, 2.0)
	assert_bool(_timer.visible).is_true()
	# Into the main city grid, well away from any loop road.
	_timer.update(Vector3(-320.0, 62.0, -270.0), _pack.graph, LapTimer.OFF_LOOP_GRACE_S + 0.1)
	assert_bool(_timer.visible).is_false()
	assert_float(_timer.current_s).is_equal(-1.0)
	assert_str(_timer.readout()).starts_with("LAP  --:--.-")


func test_a_lap_counts_the_other_way_round_too() -> void:
	# The northbound half of the highway: the loop driven the other way, as traffic there runs.
	_drive(-LINE_X, -150.0, -200.0, 2.0)
	assert_float(_timer.current_s).is_between(0.0, 2.0)
	_timer.update(Vector3(-LINE_X, LINE_Y, -210.0), _pack.graph, 90.0)
	_drive(-LINE_X, -150.0, -200.0, 2.0)
	assert_float(_timer.best_s).is_between(90.0, 95.0)


func test_against_traffic_and_turning_back_do_not_finish_a_lap() -> void:
	_drive(LINE_X, -150.0, -200.0, 2.0)  # north on the southbound half
	assert_float(_timer.current_s).is_equal(-1.0)
	_drive(LINE_X, -200.0, -160.0, 2.0)
	_timer.update(Vector3(LINE_X, LINE_Y, -150.0), _pack.graph, 30.0)
	_drive(-LINE_X, -150.0, -200.0, 2.0)  # turned round: a new lap, not the end of this one
	assert_float(_timer.best_s).is_equal(INF)
	assert_float(_timer.current_s).is_between(0.0, 2.0)


func test_a_few_seconds_off_the_loop_keep_the_lap() -> void:
	_drive(LINE_X, -200.0, -160.0, 2.0)
	_timer.update(Vector3(-320.0, 62.0, -120.0), _pack.graph, LapTimer.OFF_LOOP_GRACE_S - 1.0)
	assert_bool(_timer.visible).is_true()
	_timer.update(Vector3(LINE_X, LINE_Y, -150.0), _pack.graph, 0.1)
	assert_float(_timer.current_s).is_greater(LapTimer.OFF_LOOP_GRACE_S - 1.0)


func test_the_street_under_the_viaduct_does_not_end_the_lap() -> void:
	# River Road passes under the viaduct at z = 250; on the deck 6 m above it the player is
	# still on the loop (the autodrive lost its lap here before the level check).
	_drive(LINE_X, -200.0, -160.0, 2.0)
	_timer.update(Vector3(LINE_X, 69.0, 249.0), _pack.graph, 0.1)
	assert_bool(_timer.visible).is_true()
	assert_float(_timer.current_s).is_greater(0.0)


func test_wide_of_the_line_is_not_a_crossing() -> void:
	# 40 m to the side of the start point, past the line's half width, on no loop road.
	_drive(40.0, -200.0, -160.0, 2.0)
	assert_float(_timer.current_s).is_equal(-1.0)


func test_format_time() -> void:
	assert_str(LapTimer.format_time(0.0)).is_equal("0:00.0")
	assert_str(LapTimer.format_time(91.26)).is_equal("1:31.2")
	assert_str(LapTimer.format_time(600.0)).is_equal("10:00.0")


## A race track as the importer writes it (add-race-tracks): a loop whose unmapped names took the
## circuit's, and a pit lane left unnamed.
func test_a_race_tracks_unnamed_pieces_count_and_its_pit_lane_hides_the_readout() -> void:
	var corners := {"a": [0, 0, 0], "b": [400, 0, 0], "c": [400, 0, 300], "d": [0, 0, 300]}
	var nodes: Array = []
	for id: String in corners:
		nodes.append({"id": id, "position": corners[id]})
	var edges: Array = []
	for pair: Array in [["a", "b", "Main Straight"], ["b", "c", "Test Park"], ["c", "d", "Test Park"], ["d", "a", "Test Park"], ["c", "a", null]]:
		edges.append({"id": "w%d.0" % (edges.size() + 1), "from": pair[0], "to": pair[1], "name": pair[2], "class": "raceway", "oneway": true,
			"lanes_forward": 3, "lanes_backward": 0, "width_m": 10.5, "length_m": 300.0, "speed_kph": 200, "layer": 0, "bridge": false,
			"tunnel": false, "osm_way_id": edges.size() + 1, "polyline": [corners[pair[0]], corners[pair[1]]]})
	var graph := RoadGraph.from_dict({"nodes": nodes, "edges": edges, "pedestrian_ways": [], "bus_stops": []})
	var timer := LapTimer.new()
	timer.set_laps([{"id": "test-park", "name": "Test Park", "start": {"x": 400.0, "z": 150.0}, "direction": {"x": 0.0, "z": 1.0},
		"half_width_m": 7.25, "loop_names": ["Main Straight", "Test Park"]}] as Array[Dictionary])
	timer.update(Vector3(400, 0, 140), graph, 0.1)
	assert_bool(timer.visible).is_true()
	timer.update(Vector3(400, 0, 160), graph, 0.1)  # the line is on a piece with no name of its own
	assert_float(timer.current_s).is_equal(0.0)
	timer.update(Vector3(200, 0, 150), graph, LapTimer.OFF_LOOP_GRACE_S + 0.1)  # the pit lane
	assert_bool(timer.visible).is_false()
