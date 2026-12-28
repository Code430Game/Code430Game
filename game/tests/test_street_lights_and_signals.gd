extends GdUnitTestSuite
## add-street-lights-and-signals: signal masts on the far side with a head per incoming lane,
## walk signals, and street lights along the curbs.

const Signals := preload("res://world/traffic/signal_controller.gd")


## A cross of four arms 150 m long meeting at the origin, each two-way with `lanes` lanes each
## way, of `road_class`. Arms: w (from the west), e, n, s. A signalised centre when `signals`.
func _cross(lanes: int, road_class: String, width: float, signals: bool = true, crossings: Array = []) -> RoadGraph:
	var nodes := {"c": {"id": "c", "position": [0, 0, 0], "ground_y": 0, "junction_type": "junction", "control": "signals" if signals else "none"}}
	var edges := []
	var ends := {"w": [-150, 0], "e": [150, 0], "n": [0, -150], "s": [0, 150]}
	for k: String in ends:
		var p: Array = ends[k]
		nodes[k] = {"id": k, "position": [p[0], 0, p[1]], "ground_y": 0, "junction_type": "end", "control": "none"}
		edges.append({
			"id": "%s.0" % k, "from": k, "to": "c", "polyline": [[p[0], 0, p[1]], [0, 0, 0]], "class": road_class,
			"lanes_forward": lanes, "lanes_backward": lanes, "oneway": false, "speed_kph": 50, "width_m": width,
			"layer": 0, "bridge": false, "tunnel": false, "name": k, "osm_way_id": 1, "defaulted_fields": [], "access": null, "length_m": 150.0,
		})
	return RoadGraph.from_dict({"meta": {}, "nodes": nodes.values(), "edges": edges, "pedestrian_ways": crossings})


func _signals(graph: RoadGraph) -> Signals:
	var s := Signals.new()
	s.setup(graph, {})
	return s


func _masts_for(masts: Array[SignalPlacement.Mast], edge_id: String) -> Array:
	var out := []
	for m in masts:
		if m.edge_id == edge_id:
			out.append(m)
	return out


func test_a_wide_approach_has_a_mast_arm_over_its_lanes_on_the_far_side() -> void:
	var g := _cross(2, "secondary", 14.0)
	var j := JunctionBuilder.build_all(g)
	var masts := SignalPlacement.masts(g, j, _signals(g))
	var from_west := _masts_for(masts, "w.0")
	assert_int(from_west.size()).is_equal(1)
	var m: SignalPlacement.Mast = from_west[0]
	# Traffic from the west drives east (+x); its right is south (+z).
	assert_float(m.base.x).override_failure_message("the pole is not past the junction").is_greater(5.0)
	assert_float(m.base.z).override_failure_message("the pole is not on the right-hand corner").is_greater(7.0)
	assert_float(m.arm_m).is_greater(3.0)
	assert_int(m.heads.size()).is_equal(2)  # one per incoming lane
	for h in m.heads:
		assert_float(h.x).is_equal_approx(m.base.x, 0.01)
		assert_float(h.z).override_failure_message("a head is not over an incoming lane").is_between(0.0, 7.0)
		assert_float(h.y).is_greater(4.5)
	assert_float(absf(m.heads[0].z - m.heads[1].z)).is_greater(2.5)  # over two different lanes
	# The heads' fronts (+Z) face the drivers coming in from the west (-x).
	var front := Basis(Vector3.UP, m.yaw) * Vector3.BACK
	assert_float(front.x).is_less(-0.99)


func test_a_small_approach_has_a_head_on_a_post() -> void:
	var g := _cross(1, "residential", 7.0)
	var masts := SignalPlacement.masts(g, JunctionBuilder.build_all(g), _signals(g))
	var from_north := _masts_for(masts, "n.0")
	assert_int(from_north.size()).is_equal(1)
	var m: SignalPlacement.Mast = from_north[0]
	assert_float(m.arm_m).is_equal(0.0)
	assert_int(m.heads.size()).is_equal(1)
	# From the north traffic drives south (+z), its right is west (-x): the far right corner.
	assert_float(m.base.z).is_greater(3.0)
	assert_float(m.base.x).is_less(-3.0)


func test_a_wide_small_road_also_gets_a_far_left_post() -> void:
	var g := _cross(1, "residential", 11.0)
	var masts := SignalPlacement.masts(g, JunctionBuilder.build_all(g), _signals(g))
	assert_int(_masts_for(masts, "e.0").size()).is_equal(2)


func test_lanes_beyond_the_arms_reach_get_a_far_left_post() -> void:
	var g := _cross(4, "primary", 28.0)
	var masts := SignalPlacement.masts(g, JunctionBuilder.build_all(g), _signals(g), {"signal_arm_max_m": 8.0})
	var from_west := _masts_for(masts, "w.0")
	assert_int(from_west.size()).is_equal(2)
	var heads := 0
	for m: SignalPlacement.Mast in from_west:
		heads += m.heads.size()
		assert_float(m.arm_m).is_less_equal(8.0)
	assert_int(heads).is_greater_equal(3)


func test_incoming_lanes_sit_right_of_the_centreline() -> void:
	var g := _cross(2, "secondary", 14.0)
	var e: RoadGraph.RoadEdge = g.edges["w.0"]
	var offs := SignalPlacement.incoming_lane_offsets(e, "c")
	assert_int(offs.size()).is_equal(2)
	assert_float(offs[0]).is_equal_approx(1.75, 0.01)
	assert_float(offs[1]).is_equal_approx(5.25, 0.01)


func test_heads_show_their_approachs_light_as_the_lit_lens() -> void:
	var g := _cross(2, "secondary", 14.0)
	var sig := _signals(g)
	var heads: SignalHeads = auto_free(SignalHeads.new())
	add_child(heads)
	heads.setup(g, JunctionBuilder.build_all(g), sig)
	assert_int(heads.count()).is_equal(4)
	assert_int(heads.head_count()).is_equal(8)
	assert_int(heads.chunk_count()).is_greater(0)
	for t: float in [0.0, 5.0, 15.5, 20.0, 30.0]:
		sig.time = t
		heads._refresh(true)
		for c in range(heads.chunk_count()):
			var state: Array = heads.chunk_state(c)
			for i in range(state[0].size()):
				var src := heads.head_source(c, i)
				var want: int = SignalHeads.LIGHT_LENS[sig.light(src[0], src[1])]
				assert_int(roundi(heads.head_custom(c, i).r * 10.0)).is_equal(want)


func test_walk_signals_follow_the_parallel_traffic() -> void:
	assert_array(SignalHeads.walk_lens(Signals.Light.GREEN)).is_equal([SignalHeads.LENS_WALK, false])
	assert_array(SignalHeads.walk_lens(Signals.Light.AMBER)).is_equal([SignalHeads.LENS_HAND, true])
	assert_array(SignalHeads.walk_lens(Signals.Light.RED)).is_equal([SignalHeads.LENS_HAND, false])
	# A crossing over the west arm runs north-south: parallel to the n and s arms.
	var crossing := {"id": "x1", "polyline": [[-12, 0, -6], [-12, 0, 6]], "class": "footway", "kind": "crossing", "width_m": 3.0}
	var g := _cross(1, "residential", 9.0, true, [crossing])
	var sig := _signals(g)
	var walks := SignalPlacement.walk_heads(g, JunctionBuilder.build_all(g), sig)
	assert_int(walks.size()).is_equal(2)
	for w in walks:
		assert_int(w.phase).is_equal(sig.phase_of("c", "n.0"))
		assert_float(w.at.y).is_greater(2.0)


func test_no_heads_where_the_junction_is_not_signalised() -> void:
	var g := _cross(1, "residential", 7.0, false)
	assert_int(SignalPlacement.masts(g, JunctionBuilder.build_all(g), _signals(g)).size()).is_equal(0)


# --- Street lights -------------------------------------------------------------------------


func _cfg() -> Dictionary:
	return StreetLights.load_config()


func test_lamps_stand_along_the_right_curb_every_spacing_clear_of_the_junction() -> void:
	var g := _cross(1, "residential", 8.0, false)
	var lamps := StreetLights.place(g, JunctionBuilder.build_all(g), null, _cfg())
	var on_w := []
	for l in lamps:
		if l.base.x < -1.0 and absf(l.base.z) < 10.0:
			on_w.append(l)
	# 150 m less the junction clearance at the centre: four or five lamps at 30 m.
	assert_int(on_w.size()).is_between(3, 5)
	for l: StreetLights.Lamp in on_w:
		# The w arm runs east (from w to c): its right is +z, at half the width plus the curb back.
		assert_float(l.base.z).is_equal_approx(4.0 + float(_cfg()["lamp_curb_back_m"]), 0.01)
		assert_float(l.base.x).is_less(-6.0)  # clear of the junction mouth
		var toward := Basis(Vector3.UP, l.yaw) * Vector3.BACK
		assert_float(toward.z).is_less(-0.99)  # the arm reaches over the road
	on_w.sort_custom(func(a: StreetLights.Lamp, b: StreetLights.Lamp) -> bool: return a.base.x < b.base.x)
	for i in range(on_w.size() - 1):
		assert_float(on_w[i + 1].base.x - on_w[i].base.x).is_equal_approx(30.0, 0.01)


func test_wide_roads_have_lamps_on_both_sides_staggered() -> void:
	var g := _cross(2, "primary", 16.0, false)
	var lamps := StreetLights.place(g, JunctionBuilder.build_all(g), null, _cfg())
	var north := 0
	var south := 0
	for l in lamps:
		if l.base.x < -10.0 and absf(l.base.z) < 12.0:
			if l.base.z > 0.0:
				south += 1
			else:
				north += 1
	assert_int(north).is_greater(2)
	assert_int(south).is_greater(2)


func test_no_lamp_on_a_crossing_and_placement_is_deterministic() -> void:
	var crossing := {"id": "x1", "polyline": [[-60, 0, -8], [-60, 0, 8]], "class": "footway", "kind": "crossing", "width_m": 3.0}
	var g := _cross(1, "residential", 8.0, false, [crossing])
	var a := StreetLights.place(g, JunctionBuilder.build_all(g), null, _cfg())
	var b := StreetLights.place(g, JunctionBuilder.build_all(g), null, _cfg())
	assert_int(a.size()).is_equal(b.size())
	for i in range(a.size()):
		assert_bool(a[i].base.is_equal_approx(b[i].base)).is_true()
		assert_float(Vector2(a[i].base.x, a[i].base.z).distance_to(Vector2(-60.0, a[i].base.z))).override_failure_message("a lamp stands on the crossing").is_greater_equal(float(_cfg()["lamp_clear_crossing_m"]) - 0.01 if absf(a[i].base.z) < 9.0 else 0.0)


func test_service_roads_and_tunnels_have_no_lamps() -> void:
	var g := _cross(1, "service", 6.0, false)
	assert_int(StreetLights.place(g, JunctionBuilder.build_all(g), null, _cfg()).size()).is_equal(0)


func test_the_tone_sets_which_lamps_are_out_the_same_every_time() -> void:
	var g := _cross(2, "primary", 16.0, false)
	var lights: StreetLights = auto_free(StreetLights.new())
	add_child(lights)
	lights.setup(g, JunctionBuilder.build_all(g), null, 0, {"lamps_out_share": 0.0, "lamps_flicker_share": 0.0})
	for l in lights.lamps:
		assert_bool(l.lamp_out or l.flicker).is_false()
	lights.apply_tone({"lamps_out_share": 0.5, "lamps_flicker_share": 0.0})
	var out_a := []
	for l in lights.lamps:
		out_a.append(l.lamp_out)
	assert_int(out_a.count(true)).is_greater(0)
	assert_int(out_a.count(false)).is_greater(0)
	lights.apply_tone({"lamps_out_share": 0.5, "lamps_flicker_share": 0.0})
	for i in range(lights.lamps.size()):
		assert_bool(lights.lamps[i].lamp_out).is_equal(out_a[i])
	for id: String in ["clean", "gritty", "dystopia"]:
		var mode: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://core/content/modes/%s.json" % id))
		var w: Dictionary = mode.get("world", {})
		if id == "clean":
			assert_float(float(w.get("lamps_out_share", 0.0))).is_equal(0.0)
		else:
			assert_float(float(w.get("lamps_out_share", 0.0))).is_greater(0.0)


func test_real_lights_go_on_the_nearest_lamps_only_at_night() -> void:
	var g := _cross(1, "residential", 8.0, false)
	var lights: StreetLights = auto_free(StreetLights.new())
	add_child(lights)
	lights.setup(g, JunctionBuilder.build_all(g), null, 2)
	lights.anchors = PackedVector3Array([Vector3(-40, 0, 0)])
	StreetLights.lamp_material().set_shader_parameter("night", 0.0)
	lights.update_real_lights()
	assert_int(lights.real_lights_on()).is_equal(0)
	StreetLights.lamp_material().set_shader_parameter("night", 1.0)
	lights.update_real_lights()
	assert_int(lights.real_lights_on()).is_equal(2)
	StreetLights.lamp_material().set_shader_parameter("night", 0.0)


func test_a_skewed_crossing_keeps_the_hand_when_every_phase_crosses_it() -> void:
	# Arms at 0, 40, 180 and 220 degrees all share phase 0; a crossing square to the 40 degree
	# arm crosses traffic that its only parallel phase also releases.
	var nodes := [{"id": "c", "position": [0, 0, 0], "ground_y": 0, "junction_type": "junction", "control": "signals"}]
	var edges := []
	for deg: float in [0.0, 40.0, 180.0, 220.0]:
		var k := "a%d" % int(deg)
		var p := Vector2(cos(deg_to_rad(deg)), sin(deg_to_rad(deg))) * 150.0
		nodes.append({"id": k, "position": [p.x, 0, p.y], "ground_y": 0, "junction_type": "end", "control": "none"})
		edges.append({
			"id": k + ".0", "from": k, "to": "c", "polyline": [[p.x, 0, p.y], [0, 0, 0]], "class": "residential",
			"lanes_forward": 1, "lanes_backward": 1, "oneway": false, "speed_kph": 50, "width_m": 8.0,
			"layer": 0, "bridge": false, "tunnel": false, "name": k, "osm_way_id": 1, "defaulted_fields": [], "access": null, "length_m": 150.0,
		})
	var along := Vector2(cos(deg_to_rad(40.0)), sin(deg_to_rad(40.0)))
	var mid := along * 12.0
	var across := Vector2(-along.y, along.x) * 5.0
	var crossing := {"id": "x1", "polyline": [[mid.x - across.x, 0, mid.y - across.y], [mid.x + across.x, 0, mid.y + across.y]], "class": "footway", "kind": "crossing", "width_m": 3.0}
	var g := RoadGraph.from_dict({"meta": {}, "nodes": nodes, "edges": edges, "pedestrian_ways": [crossing]})
	var sig := _signals(g)
	var crossed := sig.phase_of("c", "a40.0")
	var walks := SignalPlacement.walk_heads(g, JunctionBuilder.build_all(g), sig)
	assert_int(walks.size()).is_equal(2)
	for w in walks:
		assert_bool(w.phase == crossed).is_false()
		if w.phase == SignalPlacement.NO_WALK:
			continue
		# Any phase it does use releases no arm the crossing crosses.
		for eid: String in ["a40.0", "a220.0"]:
			assert_int(sig.phase_of("c", eid)).is_not_equal(w.phase)


func test_masts_on_the_same_spot_facing_the_same_way_become_one() -> void:
	var sig := _signals(_cross(2, "secondary", 14.0))
	var made := func(edge: String, x: float, yaw: float, heads: int) -> SignalPlacement.Mast:
		var m := SignalPlacement.Mast.new()
		m.node_id = "c"
		m.edge_id = edge
		m.base = Vector3(x, 0, 0)
		m.yaw = yaw
		m.heads.resize(heads)
		return m
	var out: Array[SignalPlacement.Mast] = []
	SignalPlacement._add_mast(out, 0, made.call("w.0", 0.0, 0.0, 1), sig, 3.0)
	SignalPlacement._add_mast(out, 0, made.call("w.0", 1.0, 0.2, 2), sig, 3.0)
	assert_int(out.size()).is_equal(1)
	assert_int(out[0].heads.size()).is_equal(2)
	SignalPlacement._add_mast(out, 0, made.call("w.0", 1.0, PI, 2), sig, 3.0)  # faces other drivers
	SignalPlacement._add_mast(out, 0, made.call("n.0", 1.0, 0.2, 2), sig, 3.0)  # another light
	SignalPlacement._add_mast(out, 0, made.call("w.0", 9.0, 0.2, 2), sig, 3.0)  # another corner
	assert_int(out.size()).is_equal(4)


func test_walk_signals_share_a_pole_standing_close_by() -> void:
	var walks: Array[SignalPlacement.WalkHead] = []
	for x: float in [3.0, 20.0, 21.0, 40.0]:
		var w := SignalPlacement.WalkHead.new()
		w.node_id = "c"
		w.base = Vector3(x, 0, 0)
		w.at = Vector3(x, 2.7, 0)
		walks.append(w)
	var mast := SignalPlacement.Mast.new()
	mast.node_id = "c"
	var masts: Array[SignalPlacement.Mast] = [mast]
	SignalPlacement.share_poles(walks, masts)
	assert_array(walks.map(func(w: SignalPlacement.WalkHead) -> bool: return w.own_pole)).is_equal([false, true, false, true])
	assert_vector(walks[0].base).is_equal(mast.base)
	assert_vector(walks[2].base).is_equal(walks[1].base)
	assert_float(walks[2].at.y).is_equal_approx(2.7, 0.001)


func test_poles_stand_beyond_every_incoming_lane() -> void:
	# Three one-way lanes on 10.5 m into a narrow far road: the arm's pole must still clear the
	# rightmost lane, and every head hangs over the arm.
	var nodes := [
		{"id": "c", "position": [0, 0, 0], "ground_y": 0, "junction_type": "junction", "control": "signals"},
		{"id": "w", "position": [-150, 0, 0], "ground_y": 0, "junction_type": "end", "control": "none"},
		{"id": "e", "position": [150, 0, 0], "ground_y": 0, "junction_type": "end", "control": "none"},
		{"id": "n", "position": [0, 0, -150], "ground_y": 0, "junction_type": "end", "control": "none"},
	]
	var base := {"class": "secondary", "speed_kph": 50, "layer": 0, "bridge": false, "tunnel": false, "osm_way_id": 1, "defaulted_fields": [], "access": null, "length_m": 150.0}
	var edges := []
	for spec: Array in [["w.0", "w", "c", [[-150, 0, 0], [0, 0, 0]], 3, 0, true, 10.5], ["e.0", "c", "e", [[0, 0, 0], [150, 0, 0]], 1, 0, true, 4.0], ["n.0", "n", "c", [[0, 0, -150], [0, 0, 0]], 1, 1, false, 8.0]]:
		var d := base.duplicate()
		d.merge({"id": spec[0], "from": spec[1], "to": spec[2], "polyline": spec[3], "lanes_forward": spec[4], "lanes_backward": spec[5], "oneway": spec[6], "width_m": spec[7], "name": spec[0]})
		edges.append(d)
	var g := RoadGraph.from_dict({"meta": {}, "nodes": nodes, "edges": edges, "pedestrian_ways": []})
	var masts := SignalPlacement.masts(g, JunctionBuilder.build_all(g), _signals(g))
	var lanes := SignalPlacement.incoming_lane_offsets(g.edges["w.0"], "c")
	for m: SignalPlacement.Mast in _masts_for(masts, "w.0"):
		if m.arm_m <= 0.0:
			continue
		var right := Vector3(0, 0, 1)  # right of travel heading east
		assert_float(m.base.dot(right)).is_greater(lanes[lanes.size() - 1])
		for h in m.heads:
			var span := (m.base - h).dot(right)
			assert_float(span).is_greater(0.0)
			assert_float(span).is_less_equal(m.arm_m)


func test_the_tone_style_swaps_the_head_meshes_keeping_their_state() -> void:
	var g := _cross(2, "secondary", 14.0)
	var sig := _signals(g)
	var heads: SignalHeads = auto_free(SignalHeads.new())
	add_child(heads)
	heads.setup(g, JunctionBuilder.build_all(g), sig)
	sig.time = 5.0
	heads._refresh(true)
	var before := heads.head_custom(0, 0)
	var filled := heads._chunks[0].heads[0]
	assert_str(heads.style()).is_equal(SignalHeads.STYLE_ROUND)
	heads.set_style(SignalHeads.STYLE_SQUARE)
	# A new multimesh, filled after its mesh is set: swapping the mesh of one filled in the same
	# frame lost every head's place, so a game started in dystopia had bare arms.
	assert_object(heads._chunks[0].heads[0]).is_not_same(filled)
	assert_object(heads._chunks[0].head_nodes[0].multimesh).is_same(heads._chunks[0].heads[0])
	assert_int(heads._chunks[0].heads[0].instance_count).is_equal(heads._chunks[0].head_at.size())
	assert_str(heads.style()).is_equal(SignalHeads.STYLE_SQUARE)
	assert_object(heads._chunks[0].heads[0].mesh).is_same(SignalHeads.head_mesh(SignalHeads.STYLE_SQUARE))
	assert_object(heads._chunks[0].heads[1].mesh).is_same(SignalHeads.head_far_mesh(SignalHeads.STYLE_SQUARE))
	assert_that(heads.head_custom(0, 0)).is_equal(before)
	heads.set_style("anything else")
	assert_str(heads.style()).is_equal(SignalHeads.STYLE_ROUND)
	assert_object(heads._chunks[0].heads[0].mesh).is_same(SignalHeads.head_mesh(SignalHeads.STYLE_ROUND))


func test_round_heads_have_round_lenses_and_square_heads_mark_symbol_lenses() -> void:
	for style: String in [SignalHeads.STYLE_ROUND, SignalHeads.STYLE_SQUARE]:
		var arrays := SignalHeads.head_mesh(style).surface_get_arrays(0)
		var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var red_lens := PackedVector3Array()
		for i in range(cols.size()):
			if roundi(cols[i].r * 10.0) == SignalHeads.LENS_RED:
				red_lens.append(verts[i])
				assert_float(cols[i].g).is_equal(1.0 if style == SignalHeads.STYLE_SQUARE else 0.0)
		assert_int(red_lens.size()).is_greater(0)
		# Round: a disc of many rim points; square: a quad's four corners.
		var unique := {}
		for v in red_lens:
			unique[v.snappedf(0.001)] = true
		if style == SignalHeads.STYLE_ROUND:
			assert_int(unique.size()).is_greater_equal(16)
		else:
			assert_int(unique.size()).is_equal(4)


func test_flickering_lamps_get_no_real_light_and_the_preset_resizes_the_real_lights() -> void:
	var g := _cross(1, "residential", 8.0, false)
	var lights: StreetLights = auto_free(StreetLights.new())
	add_child(lights)
	lights.setup(g, JunctionBuilder.build_all(g), null, 2)
	for l in lights.lamps:
		l.flicker = true
	lights.anchors = PackedVector3Array([Vector3(-40, 0, 0)])
	StreetLights.lamp_material().set_shader_parameter("night", 1.0)
	lights.update_real_lights()
	assert_int(lights.real_lights_on()).is_equal(0)
	for l in lights.lamps:
		l.flicker = false
	lights.set_real_lights(5)
	assert_int(lights.real_light_count()).is_equal(5)
	lights.set_real_lights(0)
	assert_int(lights.real_light_count()).is_equal(0)
	assert_int(lights.real_lights_on()).is_equal(0)
	StreetLights.lamp_material().set_shader_parameter("night", 0.0)


func test_the_deck_preset_softens_the_lamps() -> void:
	var presets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://core/settings/presets.json"))
	var cfg := StreetLights.load_config()
	StreetLights.apply_preset(presets["deck"])
	var deck_glow := float(StreetLights.lamp_material().get_shader_parameter("glow_energy"))
	var deck_pool := float(StreetLights.pool_material().get_shader_parameter("strength"))
	StreetLights.apply_preset(presets["high"])
	assert_float(float(StreetLights.lamp_material().get_shader_parameter("glow_energy"))).is_equal_approx(float(cfg["lamp_glow_energy"]), 0.001)
	assert_float(deck_glow).is_less(float(cfg["lamp_glow_energy"]))
	assert_float(deck_pool).is_less(float(cfg["lamp_pool_strength"]))
	for tone: String in ["clean", "gritty", "dystopia"]:
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://core/content/modes/%s.json" % tone))
		assert_str(String(m["world"].get("signal_style", "round"))).is_equal("square" if tone == "dystopia" else "round")


func test_the_keep_clear_grid_blocks_the_same_spots_as_measuring_everything() -> void:
	var cfg := StreetLights.load_config()
	# Crossings and a bus stop straddling grid cells, one far from the origin on the minus side.
	var crossings := [
		{"id": "x1", "polyline": [[-20, 0, -9], [-12, 0, 21]], "class": "footway", "kind": "crossing", "width_m": 3.0},
		{"id": "x2", "polyline": [[14, 0, 15], [40, 0, 17], [44, 0, 30]], "class": "footway", "kind": "crossing", "width_m": 3.0},
	]
	var g := _cross(1, "residential", 8.0, false, crossings)
	g.bus_stops.append({"position": Vector3(-33.0, 0.0, 31.0)})
	var near := StreetLights._keep_clear_grid(g, cfg)
	var blocked := 0
	for xi in range(-60, 61):
		for zi in range(-60, 61):
			var p := Vector2(xi, zi)
			var want := p.distance_to(Vector2(-33.0, 31.0)) >= float(cfg["lamp_clear_bus_stop_m"])
			for w in g.pedestrian:
				for i in range(w.polyline.size() - 1):
					var a := Vector2(w.polyline[i].x, w.polyline[i].z)
					var b := Vector2(w.polyline[i + 1].x, w.polyline[i + 1].z)
					if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < float(cfg["lamp_clear_crossing_m"]):
						want = false
			if not want:
				blocked += 1
			if StreetLights._clear(p, near, null, cfg) != want:
				fail("grid and full search disagree at %s" % p)
				return
	assert_int(blocked).is_greater(100)


## A lamp brightens what is under it and never paints over it: a dark car keeps its colour.
func test_pool_multiplies_the_surface_and_draws_before_headlights() -> void:
	var mat := StreetLights.pool_material()
	assert_str(mat.shader.code).contains("blend_mul")
	assert_str(mat.shader.code).contains("ALBEDO = vec3(1.0) +")
	assert_int(mat.render_priority).is_less(0)
