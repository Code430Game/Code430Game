extends GdUnitTestSuite
## add-map-survey: the geometry pass finds holes, steps, ledges, obstacles and sidewalk gaps,
## and stays quiet on a clean stretch.


func _quad(x0: float, x1: float, z0: float, z1: float, y: float) -> PackedVector3Array:
	return PackedVector3Array([
		Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1),
		Vector3(x0, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1)])


func test_the_index_finds_every_surface_over_a_point_lowest_first() -> void:
	var idx := SurfaceIndex.new()
	idx.add(_quad(0, 10, 0, 10, 0.0), "terrain")
	idx.add(_quad(2, 4, 2, 4, 1.0), "barriers")
	var at := idx.at(3, 3)
	assert_int(at.size()).is_equal(2)
	assert_float(at[0][0]).is_equal_approx(0.0, 0.001)
	assert_str(at[1][1]).is_equal("barriers")
	assert_int(idx.at(8, 8).size()).is_equal(1)
	assert_int(idx.at(20, 20).size()).is_equal(0)


func test_walls_are_left_out() -> void:
	var idx := SurfaceIndex.new()
	idx.add(PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 3, 0)]), "buildings")
	assert_int(idx.triangle_count()).is_equal(0)


func test_resample_keeps_both_ends_and_spaces_points_evenly() -> void:
	var pts := GeometrySurvey.resample(PackedVector3Array([Vector3.ZERO, Vector3(2.2, 1.1, 0)]), 0.5)
	assert_int(pts.size()).is_equal(6)  # 0, .5, 1, 1.5, 2, 2.2
	assert_float(pts[2].x).is_equal_approx(1.0, 0.001)
	assert_float(pts[2].y).is_equal_approx(0.5, 0.001)
	assert_float(pts[5].x).is_equal_approx(2.2, 0.001)


## A line through crafted support heights, as _resolve would leave it.
func _line(mode: String, support: Array, obstacle: Array = []) -> Dictionary:
	var pts := PackedVector3Array()
	var role := []
	var below := []
	for i in range(support.size()):
		pts.append(Vector3(i * 0.5, 0.0, 0.0))
		role.append("roads")
		below.append(2.0 if is_nan(float(support[i])) else 0.0)
	var obs := obstacle.duplicate()
	obs.resize(support.size())
	for i in range(obs.size()):
		if obs[i] == null:
			obs[i] = ""
	return {"mode": mode, "kind": "cycleway", "id": "w1", "name": "Laurier Avenue", "pts": pts,
		"support": support, "role": role, "obstacle": obs, "below": below}


func _survey() -> GeometrySurvey:
	var pack := MapPack.new()
	pack.graph = RoadGraph.new()
	return GeometrySurvey.new(pack)


func _types(s: GeometrySurvey) -> Array:
	return s.hits.map(func(h: Dictionary) -> String: return h["type"])


func test_a_clean_stretch_reports_nothing() -> void:
	var s := _survey()
	s._check_line(_line("car", [0.0, 0.02, 0.05, 0.06, 0.05, 0.03]))
	assert_array(s.hits).is_empty()


func test_a_lane_end_that_steps_up_is_a_ledge_and_a_small_one_a_step() -> void:
	var s := _survey()
	s._check_line(_line("car", [0.0, 0.0, 0.35, 0.35, 0.35, 0.5]))
	assert_array(_types(s)).contains_exactly(["ledge", "step"])
	assert_float(float(s.hits[0]["value"])).is_equal_approx(0.35, 0.01)
	assert_str(s.hits[0]["struck"]).is_equal("roads up")
	assert_str(s.hits[0]["name"]).is_equal("Laurier Avenue")


func test_nothing_underneath_is_a_hole() -> void:
	var s := _survey()
	s._check_line(_line("car", [0.0, NAN, 0.0]))
	assert_array(_types(s)).contains_exactly(["hole"])
	assert_float(float(s.hits[0]["value"])).is_equal_approx(2.0, 0.01)


func test_something_at_body_height_is_an_obstacle() -> void:
	var s := _survey()
	s._check_line(_line("car", [0.0, 0.0, 0.0], ["", "barriers +0.85", ""]))
	assert_array(_types(s)).contains_exactly(["obstacle"])
	assert_str(s.hits[0]["struck"]).is_equal("barriers")


func test_a_walker_takes_a_curb_but_not_a_wall() -> void:
	var s := _survey()
	s._check_line(_line("walk", [0.0, 0.12, 0.12, 0.6]))
	assert_array(_types(s)).contains_exactly(["walk step"])


func _way(kind: String, pts: Array) -> RoadGraph.PedestrianWay:
	var w := RoadGraph.PedestrianWay.new()
	w.id = "%s%d" % [kind, pts.size()]
	w.kind = kind
	w.width_m = 2.0
	w.polyline = PackedVector3Array(pts)
	return w


func test_a_sidewalk_that_stops_short_of_the_crossing_is_a_gap() -> void:
	var s := _survey()
	var sidewalk := _way("sidewalk", [Vector3(0, 0, 0), Vector3(20, 0, 0)])
	var crossing := _way("crossing", [Vector3(21.2, 0, -5), Vector3(21.2, 0, 5), Vector3(21.2, 0, 6)])
	s.pack.graph.pedestrian.append(sidewalk)
	s.pack.graph.pedestrian.append(crossing)
	s._sidewalk_gaps(Vector3.ZERO)
	var gaps := s.hits.filter(func(h: Dictionary) -> bool: return h["type"] == "sidewalk gap")
	assert_int(gaps.size()).is_equal(1)
	assert_float(float(gaps[0]["x"])).is_equal_approx(20.0, 0.01)
	assert_float(float(gaps[0]["value"])).is_equal_approx(1.2, 0.01)


func test_a_sidewalk_that_meets_is_not_a_gap() -> void:
	var s := _survey()
	s.pack.graph.pedestrian.append(_way("sidewalk", [Vector3(0, 0, 0), Vector3(20, 0, 0)]))
	s.pack.graph.pedestrian.append(_way("crossing", [Vector3(20.3, 0, -5), Vector3(20.3, 0, 5)]))
	s._sidewalk_gaps(Vector3.ZERO)
	assert_array(s.hits).is_empty()


## The real thing on the proving ground's 5 Lane junction: runs, and every hit is well formed.
func test_a_survey_of_the_proving_ground_runs() -> void:
	var pack := SharedPacks.get_pack("code430.proving-ground")
	assert_object(pack).is_not_null()
	var s := GeometrySurvey.new(pack)
	var hits := s.run(Vector3(-48, 385, 60))
	assert_int(int(s.counts["lines"])).is_greater(0)
	for h: Dictionary in hits:
		for k in ["type", "x", "y", "z", "value", "line", "name", "struck"]:
			assert_bool(h.has(k)).override_failure_message("%s missing %s" % [h, k]).is_true()


func test_spots_become_legend_places_grouped_by_how_bad() -> void:
	var spots := [
		{"type": "hole", "x": 208.0, "y": 47.0, "z": 1170.0, "value": 2.0, "count": 3, "name": "Catherine Street", "struck": "nothing"},
		{"type": "ledge", "x": 10.0, "y": 70.0, "z": 5.0, "value": 0.35, "count": 1, "name": "Laurier Avenue", "struck": "junctions up"},
		{"type": "sidewalk gap", "x": 0.0, "y": 70.0, "z": 0.0, "value": 1.2, "count": 1, "name": "sidewalk", "struck": "end"},
	]
	var places := SurveySpots.to_places(spots)
	assert_array(places.map(func(p: Services.Place) -> String: return p.kind)).contains_exactly(["survey_stop", "survey_hurt", "survey_rough"])
	assert_str(places[0].name).is_equal("#1 Hole 2.00 (3 hits)")
	assert_str(places[1].address).contains("Laurier Avenue")
	assert_vector(places[0].at).is_equal(Vector3(208, 47, 1170))
	assert_str(PlaceIcons.label("survey_hurt")).is_equal("Map problems: damage")
	var m := SurveySpots.markers(spots)
	assert_int(m.get_child_count()).is_equal(3)
	m.free()


func test_a_summary_file_loads() -> void:
	var path := "user://survey_test_summary.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"pack": "x", "spots": [{"type": "hole", "x": 1, "y": 2, "z": 3, "value": 1, "count": 1}]}))
	f.close()
	assert_int(SurveySpots.load_spots("no-such-pack", path).size()).is_equal(1)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_a_cycleway_beside_a_road_is_a_bike_lane_and_one_in_a_park_a_path() -> void:
	var g := RoadGraph.new()
	var e := RoadGraph.RoadEdge.new()
	e.id = "e1"
	e.polyline = PackedVector3Array([Vector3(0, 0, 0), Vector3(100, 0, 0)])
	e.width_m = 10.0
	g.edges["e1"] = e
	var lane := _way("cycleway", [Vector3(0, 0.1, 6.5), Vector3(100, 0.1, 6.5)])
	var park := _way("cycleway", [Vector3(0, 0.1, 40), Vector3(100, 0.1, 40)])
	assert_bool(GeometrySurvey.roadside(g, lane)).is_true()
	assert_bool(GeometrySurvey.roadside(g, park)).is_false()


## Review (#416): a barrier's top is never what a car rests on; it is the obstacle.
class FixedSurfaces extends GeometrySurvey:
	var surfaces: Array = []

	func _surfaces_at(_p: Vector3, _c: Vector2i) -> Array:
		return surfaces


func test_a_barrier_top_is_an_obstacle_not_support() -> void:
	var pack := MapPack.new()
	pack.graph = RoadGraph.new()
	var s := FixedSurfaces.new(pack)
	s.surfaces = [[0.0, "roads"], [0.5, "barriers"]]
	var line := _line("car", [0.0])
	s._resolve_sample(line, 0, Vector2i.ZERO)
	assert_float(float(line["support"][0])).is_equal_approx(0.0, 0.001)
	assert_str(str(line["obstacle"][0])).is_equal("barriers +0.50")


func test_each_run_starts_fresh() -> void:
	var s := _survey()
	s.hits.append({"type": "hole"})
	s.counts["hits"] = 9
	var got := s.run(Vector3(100000, 100000, 1))
	assert_array(got).is_empty()
	assert_int(int(s.counts["hits"])).is_equal(0)


func test_a_route_that_crosses_the_near_circle_counts() -> void:
	var pl := PackedVector3Array([Vector3(-50, 0, 0), Vector3(50, 0, 0)])
	assert_bool(GeometrySurvey._touches(pl, Vector3(0, 0, 10))).is_true()
	assert_bool(GeometrySurvey._touches(pl, Vector3(0, 30, 10))).is_false()
	assert_bool(GeometrySurvey._touches(pl, Vector3.ZERO)).is_true()


func test_a_bike_lane_is_followed_past_its_ends() -> void:
	var pl := GeometrySurvey.extend(PackedVector3Array([Vector3(0, 1, 0), Vector3(10, 1, 0)]), 1.0)
	assert_int(pl.size()).is_equal(4)
	assert_vector(pl[0]).is_equal_approx(Vector3(-1, 1, 0), Vector3.ONE * 0.001)
	assert_vector(pl[3]).is_equal_approx(Vector3(11, 1, 0), Vector3.ONE * 0.001)


func test_a_cycleway_down_the_middle_of_a_wide_road_is_not_a_bike_lane() -> void:
	var g := RoadGraph.new()
	var e := RoadGraph.RoadEdge.new()
	e.id = "e1"
	e.polyline = PackedVector3Array([Vector3(0, 0, 0), Vector3(100, 0, 0)])
	e.width_m = 16.0
	g.edges["e1"] = e
	assert_bool(GeometrySurvey.roadside(g, _way("cycleway", [Vector3(0, 0.1, 0.5), Vector3(100, 0.1, 0.5)]))).is_false()


func test_a_walker_trips_on_a_step_over_a_curb() -> void:
	var s := _survey()
	s._check_line(_line("walk", [0.0, 0.2]))
	assert_array(_types(s)).contains_exactly(["walk step"])


func test_a_sidewalk_just_over_half_a_metre_short_is_a_gap() -> void:
	var s := _survey()
	s.pack.graph.pedestrian.append(_way("sidewalk", [Vector3(0, 0, 0), Vector3(20, 0, 0)]))
	s.pack.graph.pedestrian.append(_way("crossing", [Vector3(20.55, 0, -5), Vector3(20.55, 0, 5)]))
	s._sidewalk_gaps(Vector3.ZERO)
	assert_int(s.hits.size()).is_equal(1)
