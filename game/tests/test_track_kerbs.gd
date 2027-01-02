extends GdUnitTestSuite
## Race track kerbs (add-track-kerbs): where they go, their shape, and a car driving over one.

const CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")
const WIDTH := 10.0


func _edge(id: String, from: String, to: String, pts: Array, name: Variant = "Track", way: int = 1, extra: Dictionary = {}) -> Dictionary:
	var length := 0.0
	for i in range(pts.size() - 1):
		length += Vector2(pts[i][0], pts[i][2]).distance_to(Vector2(pts[i + 1][0], pts[i + 1][2]))
	var e := {"id": id, "from": from, "to": to, "name": name, "class": "raceway", "oneway": true, "lanes_forward": 3, "lanes_backward": 0,
		"width_m": WIDTH, "length_m": length, "speed_kph": 200, "layer": 0, "bridge": false, "tunnel": false, "osm_way_id": way, "polyline": pts}
	e.merge(extra, true)
	return e


func _graph(edges: Array) -> RoadGraph:
	var nodes := {}
	for e: Dictionary in edges:
		nodes[e["from"]] = {"id": e["from"], "position": e["polyline"][0]}
		nodes[e["to"]] = {"id": e["to"], "position": e["polyline"][-1]}
	return RoadGraph.from_dict({"nodes": nodes.values(), "edges": edges, "pedestrian_ways": [], "bus_stops": []})


## An arc of `radius` about (cx, cz) between two angles (degrees, clockwise from east on the map).
func _arc(cx: float, cz: float, radius: float, from_deg: float, to_deg: float) -> Array:
	var out: Array = []
	for k in range(13):
		var a := deg_to_rad(lerpf(from_deg, to_deg, k / 12.0))
		out.append([cx + radius * cos(a), 5.0, cz + radius * sin(a)])
	return out


## East 200 m, a right-hand quarter turn of 40 m radius, then south 200 m.
func _right_turn() -> Array:
	return [[-200.0, 5.0, 0.0]] + _arc(0.0, 40.0, 40.0, -90.0, 0.0) + [[40.0, 5.0, 240.0]]


## A lap: two straights and two half turns, driven clockwise, in two pieces.
func _lap() -> Array:
	var east := [[-150.0, 5.0, 0.0]] + _arc(0.0, 60.0, 60.0, -90.0, 90.0) + [[-150.0, 5.0, 120.0]]
	return [_edge("w1.0", "a", "b", east), _edge("w1.1", "b", "a", _arc(-150.0, 60.0, 60.0, 90.0, 270.0))]


func test_a_straight_has_no_kerbs() -> void:
	assert_array(TrackKerbs.build(_graph([_edge("w1.0", "a", "b", [[0.0, 0.0, 0.0], [100.0, 0.0, 0.0], [300.0, 0.0, 0.0]])])).strips).is_empty()


func test_a_corner_gets_one_inside_and_one_on_the_way_out() -> void:
	var k := TrackKerbs.build(_graph([_edge("w1.0", "a", "b", _right_turn())]))
	assert_int(k.strips.size()).is_equal(2)
	var inside: Dictionary = k.strips.filter(func(s: Dictionary) -> bool: return s["side"] > 0.0)[0]
	var outside: Dictionary = k.strips.filter(func(s: Dictionary) -> bool: return s["side"] < 0.0)[0]
	# The inside one hugs the middle of the turn, 5 m in from the centreline.
	var middle: Vector3 = inside["points"][(inside["points"] as PackedVector3Array).size() / 2]
	assert_float(Vector2(middle.x, middle.z).distance_to(Vector2(0, 40))).is_equal_approx(35.0, 0.5)
	assert_float(rad_to_deg(atan2(middle.z - 40.0, middle.x))).is_between(-55.0, -35.0)
	# The outside one runs on past the end of the turn, on the east edge going south.
	var last: Vector3 = outside["points"][-1]
	assert_float(last.x).is_equal_approx(45.0, 0.3)
	assert_float(last.z).is_between(48.0, 75.0)


func test_the_inside_kerb_is_deeper_and_both_ends_are_cut_at_45_degrees() -> void:
	var k := TrackKerbs.build(_graph([_edge("w1.0", "a", "b", _right_turn())]))
	assert_float(_side(k, 1.0)[0]["width_m"]).is_equal_approx(1.7, 0.001)
	assert_float(_side(k, -1.0)[0]["width_m"]).is_equal_approx(1.15, 0.001)
	# Along a straight, a kerb from 100 m to 140 m: how far out it is solid, metres from its ends.
	var graph := _graph([_edge("w1.0", "a", "b", [[0.0, 5.0, 0.0], [300.0, 5.0, 0.0]])])
	var strip := TrackKerbs.new()
	strip._add_strip(TrackKerbs._chain([[graph.edges["w1.0"], true]]), 1.0, 100.0, 140.0, 1.7)
	for from_end: float in [0.5, 1.0, 1.5, 5.0]:
		var depth := minf(from_end, 1.7)
		for x: float in [100.0 + from_end, 140.0 - from_end]:
			assert_bool(strip.contains(Vector3(x, 5.0, 5.0 + depth - 0.1))).is_true()
			assert_bool(strip.contains(Vector3(x, 5.0, 5.0 + depth + 0.1))).is_false()


func test_a_lap_in_pieces_has_kerbs_at_both_turns_and_the_same_every_time() -> void:
	var k := TrackKerbs.build(_graph(_lap()))
	assert_int(k.strips.filter(func(s: Dictionary) -> bool: return s["side"] > 0.0).size()).is_equal(2)
	assert_int(k.strips.filter(func(s: Dictionary) -> bool: return s["side"] < 0.0).size()).is_equal(2)
	var again := TrackKerbs.build(_graph(_lap()))
	assert_array(again.chunks.keys()).is_equal(k.chunks.keys())
	for coord in k.chunks:
		assert_bool(again.chunks[coord].vertices == k.chunks[coord].vertices).is_true()


func _side(k: TrackKerbs, side: float) -> Array:
	return k.strips.filter(func(s: Dictionary) -> bool: return s["side"] == side)


func test_an_s_bend_gets_kerbs_for_both_turns() -> void:
	# The right turn, 60 m south, then a left turn back to the east.
	var s_bend: Array = [[-200.0, 5.0, 0.0]] + _arc(0.0, 40.0, 40.0, -90.0, 0.0) + _arc(80.0, 160.0, 40.0, 180.0, 90.0) + [[280.0, 5.0, 200.0]]
	var k := TrackKerbs.build(_graph([_edge("w1.0", "a", "b", s_bend)]))
	var near := func(strip: Dictionary, x: float, z: float, r: float) -> bool:
		var line: PackedVector3Array = strip["points"]
		var m := line[line.size() / 2]
		return absf(Vector2(m.x - x, m.z - z).length() - r) < 0.5
	# 5 m in from each turn's centreline, on the side it bends to.
	assert_int(_side(k, 1.0).filter(func(s: Dictionary) -> bool: return near.call(s, 0.0, 40.0, 35.0)).size()).is_equal(1)
	assert_int(_side(k, -1.0).filter(func(s: Dictionary) -> bool: return near.call(s, 80.0, 160.0, 35.0)).size()).is_equal(1)


func test_kerbs_stop_short_of_a_pit_lane_and_a_pit_lane_has_none() -> void:
	# A pit lane leaves the outside of the turn's end and runs beside the track, named or not.
	var turn := _right_turn()
	var bare := TrackKerbs.build(_graph([_edge("w1.0", "a", "b", turn)]))
	var bent: Array = [[40.0, 5.0, 62.0], [52.0, 5.0, 80.0]] + _arc(92.0, 100.0, 40.0, 180.0, 90.0)
	for name: Variant in [null, "Pit Lane"]:
		var graph := _graph([_edge("w1.0", "a", "b", turn), _edge("w2.0", "c", "d", bent, name, 2, {"width_m": 5.0})])
		var k := TrackKerbs.build(graph)
		assert_int(k.strips.size()).is_equal(2)
		assert_array(Array(_side(k, 1.0)[0]["points"])).is_equal(Array(_side(bare, 1.0)[0]["points"]))
		assert_float(_side(k, -1.0)[0]["length_m"]).is_less(float(_side(bare, -1.0)[0]["length_m"]))
		assert_float(_clearance(k, graph, "w2.0")).is_greater_equal(3.0)
	assert_bool(TrackKerbs._is_pit_lane("Pit Straight")).is_false()


## The least distance from any kerb's surface to the paved edge of road `id`.
func _clearance(k: TrackKerbs, graph: RoadGraph, id: String) -> float:
	var least := INF
	var only := func(e: RoadGraph.RoadEdge) -> bool: return e.id == id
	for coord in k.chunks:
		for p: Vector3 in (k.chunks[coord] as RoadMeshBuilder.ChunkTriangles).vertices:
			var hit := graph.nearest_edge(p, 60.0, INF, only)
			if not hit.is_empty():
				least = minf(least, float(hit["distance"]) - graph.edges[id].width_m * 0.5)
	return least


func test_the_whole_strip_keeps_clear_of_a_road_beside_it() -> void:
	# A road 2.45 m from the exit kerb's outer edge: too near, though 3 m from its middle.
	var beside := _edge("w2.0", "c", "d", [[51.1, 5.0, 0.0], [51.1, 5.0, 240.0]], "Street", 2, {"class": "service", "width_m": 5.0})
	var graph := _graph([_edge("w1.0", "a", "b", _right_turn()), beside])
	var k := TrackKerbs.build(graph)
	assert_int(_side(k, 1.0).size()).is_equal(1)
	assert_float(_clearance(k, graph, "w2.0")).is_greater_equal(3.0)
	# On the track's side, the kerb reaches a little way in under the asphalt.
	var within := _edge("w2.0", "c", "d", [[39.44, 5.0, 45.0], [39.44, 5.0, 240.0]], "Street", 2, {"class": "service", "width_m": 5.0})
	graph = _graph([_edge("w1.0", "a", "b", _right_turn()), within])
	assert_float(_clearance(TrackKerbs.build(graph), graph, "w2.0")).is_greater_equal(3.0)


func test_a_two_way_lap_mapped_in_mixed_directions_has_all_its_kerbs() -> void:
	var pieces := _lap()
	var plain := TrackKerbs.build(_graph(pieces))
	var turned: Array = (pieces[1]["polyline"] as Array).duplicate()
	turned.reverse()
	var mixed := _graph([_edge("w1.0", "a", "b", pieces[0]["polyline"], "Track", 1, {"oneway": false}), _edge("w2.0", "a", "b", turned, "Track", 2, {"oneway": false})])
	assert_int(TrackKerbs.build(mixed).strips.size()).is_equal(plain.strips.size())
	assert_bool(TrackKerbs._chains(mixed)[0].closed).is_true()


func test_a_branch_off_the_start_does_not_open_the_lap() -> void:
	var branch := _edge("w5.0", "a", "x", [[-150.0, 5.0, 0.0], [-150.0, 5.0, -200.0]], "Track", 5)
	var chains := TrackKerbs._chains(_graph(_lap() + [branch]))
	assert_int(chains.size()).is_equal(2)
	assert_bool(chains[0].closed).is_true()
	assert_int(chains[0].edge_ids.size()).is_equal(2)


func test_other_roads_get_none() -> void:
	assert_array(TrackKerbs.build(_graph([_edge("w1.0", "a", "b", _right_turn(), "Street", 1, {"class": "residential"})])).strips).is_empty()


func test_the_strip_is_low_faces_up_and_lies_outside_the_track() -> void:
	var graph := _graph(_lap())
	var k := TrackKerbs.build(graph)
	var top := 0.0
	var colours := {}
	for coord in k.chunks:
		var t: RoadMeshBuilder.ChunkTriangles = k.chunks[coord]
		for i in range(0, t.vertices.size(), 3):
			var n := (t.vertices[i + 2] - t.vertices[i]).cross(t.vertices[i + 1] - t.vertices[i])
			if n.length() > 1e-6:
				assert_float(n.normalized().y).is_greater(0.0)
			colours[t.colors[i]] = true
			for j in 3:
				top = maxf(top, t.vertices[i + j].y - 5.0)
				assert_float(graph.nearest_edge(t.vertices[i + j], 40.0)["distance"]).is_greater(WIDTH * 0.5 - 0.3)
	assert_float(top).is_equal_approx(0.05, 0.001)
	assert_int(colours.size()).is_equal(2)


func test_contains_is_true_only_on_a_kerb() -> void:
	var k := TrackKerbs.build(_graph([_edge("w1.0", "a", "b", _right_turn())]))
	var inside := Vector2(1, -1).normalized()
	var at := func(r: float) -> Vector3: return Vector3(inside.x * r, 5.0, 40.0 + inside.y * r)
	assert_bool(k.contains(at.call(34.4))).is_true()
	assert_bool(k.contains(at.call(36.0))).is_false()  # on the track
	assert_bool(k.contains(at.call(32.0))).is_false()  # on the grass
	assert_bool(k.contains(at.call(34.4) + Vector3.UP * 5.0)).is_false()  # a deck above


## Coasts a car north at 100 km/h for 3 s with its right wheels meeting a kerb (or none):
## {"felt", "highest", "lean", "kph", "drift", "after"}.
func _coast(with_kerb: bool) -> Dictionary:
	var world := Node3D.new()
	add_child(world)
	var kerbs := TrackKerbs.new()
	if with_kerb:
		var graph := _graph([_edge("w1.0", "a", "b", [[0.0, 0.0, 200.0], [0.0, 0.0, -400.0]])])
		kerbs._add_strip(TrackKerbs._chain([[graph.edges["w1.0"], true]]), 1.0, 230.0, 270.0)
	var body := StaticBody3D.new()
	var ground := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 1200)
	ground.shape = box
	ground.position.y = -0.5
	body.add_child(ground)
	for coord in kerbs.chunks:
		var shape := CollisionShape3D.new()
		shape.shape = (kerbs.chunks[coord] as RoadMeshBuilder.ChunkTriangles).to_mesh().create_trimesh_shape()
		body.add_child(shape)
	world.add_child(body)
	var car: VehicleBody3D = CAR_SCENE.instantiate()
	car.position = Vector3(4.9, 0.1, 0.0)
	world.add_child(car)
	for i in range(30):
		await get_tree().physics_frame
	car.linear_velocity = Vector3(0, 0, -100.0 / 3.6)
	var rest_y := car.position.y
	var out := {"felt": 0.0, "highest": 0.0, "lean": 0.0}
	for i in range(180):
		await get_tree().physics_frame
		out["highest"] = maxf(out["highest"], car.position.y - rest_y)
		out["felt"] = maxf(out["felt"], KerbFeel.strength(car, kerbs))
		out["lean"] = maxf(out["lean"], rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
	out["kph"] = car.linear_velocity.length() * 3.6
	out["drift"] = absf(car.position.x - 4.9)
	out["after"] = KerbFeel.strength(car, kerbs)
	world.queue_free()
	await get_tree().process_frame
	return out


func test_a_car_crosses_a_kerb_at_100_without_a_jolt() -> void:
	var flat: Dictionary = await _coast(false)
	var over: Dictionary = await _coast(true)
	print("kerb at 100 km/h: ", over, " flat: ", flat)
	assert_float(flat["felt"]).is_equal(0.0)
	assert_float(over["felt"]).is_greater(0.9)
	assert_float(over["after"]).is_equal(0.0)
	assert_float(over["highest"]).is_less(0.12)
	assert_float(over["lean"]).is_less(5.0)
	assert_float(over["drift"]).is_less(1.5)
	assert_float(over["kph"]).is_equal_approx(flat["kph"], 3.0)
