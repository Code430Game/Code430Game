extends GdUnitTestSuite
## add-story-pack 2.1 and 2.3a: missions parse from data, texts follow the tone, and the step
## rules move a mission on against a hand-made world: places, driving, timers, following, the
## deadline, abandonment, grab and escape, and the item dropping when its carrier is caught.


var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


func _mission(objectives: Array, fail: Dictionary = {}) -> Mission:
	return Mission.from_dict({"id": "m", "descriptors": {}, "giver": {"x": 0, "z": 0}, "objectives": objectives, "fail": fail,
		"variants": {"fallback": {"title": "M", "objectives": {"a": "Go to A"}}}}, "test.pack")


func _world(at: Vector3, peer: int = 1) -> MissionWorld:
	var w := MissionWorld.new()
	w.positions[peer] = at
	return w


func _events(list: Array[Dictionary]) -> PackedStringArray:
	var out := PackedStringArray()
	for e in list:
		out.append(str(e["event"]))
	return out


func test_the_bone_parses_with_a_variant_per_tone() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../packs/code430-story-the-bone/missions.v1.json").simplify_path()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var m := Mission.from_dict(data["missions"][0], "code430.story-the-bone")
	assert_str(m.key()).is_equal("code430.story-the-bone:the-bone")
	assert_int(m.objectives.size()).is_equal(4)
	assert_int(m.grab_index()).is_equal(1)
	assert_str(m.item_model()).is_equal("bone")
	ContentMode.set_mode("clean", false)
	assert_str(m.lines()[0]).contains("cats")
	ContentMode.set_mode("dystopia", false)
	assert_str(m.lines()[0]).contains("Repossessed")
	ContentMode.set_mode("gritty", false)
	assert_str(m.objective_text(0)).contains("Alley Cats")


func test_go_to_then_deliver_succeeds() -> void:
	var m := _mission([{"id": "a", "type": "go_to", "x": 50, "z": 0, "radius_m": 5}, {"id": "b", "type": "deliver", "x": 0, "z": 0, "radius_m": 4}])
	var s := MissionState.new(m)
	s.start(1)
	assert_int(s.holder).is_equal(1)  # no grab: the one who accepted carries it
	assert_array(_events(s.tick(_world(Vector3(10, 0, 0)), 0.1))).is_empty()
	assert_array(_events(s.tick(_world(Vector3(48, 0, 0)), 0.1))).contains_exactly(["advanced"])
	assert_array(_events(s.tick(_world(Vector3(1, 0, 1)), 0.1))).contains_exactly(["succeeded"])
	assert_bool(s.phase == MissionState.Phase.SUCCEEDED).is_true()


func test_deadline_fails() -> void:
	var s := MissionState.new(_mission([{"id": "a", "type": "go_to", "x": 500, "z": 0, "radius_m": 5}], {"deadline_s": 1.0}))
	s.start(1)
	s.tick(_world(Vector3.ZERO), 0.6)
	var ev := s.tick(_world(Vector3.ZERO), 0.6)
	assert_str(str(ev[0]["event"])).is_equal("failed")
	assert_str(str(ev[0]["reason"])).is_equal("deadline")


func test_abandoning_fails_after_the_grace() -> void:
	var s := MissionState.new(_mission([{"id": "a", "type": "go_to", "x": 0, "z": 0, "radius_m": 5}], {"abandon_radius_m": 100.0}))
	s.start(1)
	var far := _world(Vector3(500, 0, 0))
	for i in range(29):
		assert_array(s.tick(far, 1.0)).is_empty()
	s.tick(_world(Vector3(50, 0, 0)), 1.0)  # coming back resets the clock
	for i in range(29):
		s.tick(far, 1.0)
	assert_bool(s.active()).is_true()
	assert_str(str(s.tick(far, 1.0)[0]["reason"])).is_equal("abandoned")


func test_enter_vehicle_and_survive() -> void:
	var s := MissionState.new(_mission([{"id": "a", "type": "enter_vehicle"}, {"id": "b", "type": "survive_until", "s": 2.0}]))
	s.start(1)
	var w := _world(Vector3.ZERO)
	assert_array(s.tick(w, 0.1)).is_empty()
	w.driving[1] = true
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["advanced"])
	s.tick(w, 1.5)
	assert_array(_events(s.tick(w, 0.6))).contains_exactly(["succeeded"])


func test_follow_resets_its_clock_when_left_behind() -> void:
	var s := MissionState.new(_mission([{"id": "a", "type": "follow", "target": "nearest_traffic", "keep_within_m": 10, "for_s": 3.0}]))
	s.start(1)
	var w := _world(Vector3.ZERO)
	w.traffic = {7: Vector3(5, 0, 0), 8: Vector3(80, 0, 0)}
	s.tick(w, 2.0)
	assert_that(s.follow_id).is_equal(7)
	w.traffic[7] = Vector3(40, 0, 0)  # it got away
	s.tick(w, 1.0)
	assert_float(s.step_t).is_equal(0.0)
	w.traffic[7] = Vector3(3, 0, 0)
	s.tick(w, 2.0)
	assert_array(_events(s.tick(w, 1.5))).contains_exactly(["succeeded"])


func _grab_escape() -> MissionState:
	var m := _mission([{"id": "g", "type": "grab", "x": 100, "z": 0, "radius_m": 2, "guarded_by": "alley-cats"},
		{"id": "e", "type": "escape"}, {"id": "d", "type": "deliver", "x": 0, "z": 0, "radius_m": 4}])
	var s := MissionState.new(m)
	s.start(1)
	return s


func test_grab_needs_interact_in_reach() -> void:
	var s := _grab_escape()
	assert_int(s.holder).is_equal(0)
	assert_that(s.item_at).is_equal(Vector3(100, 0, 0))
	var w := _world(Vector3(101, 0, 0))
	assert_array(s.tick(w, 0.1)).is_empty()  # not pressing interact
	w.interacting = [1]
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["picked", "advanced"])
	assert_int(s.holder).is_equal(1)


func test_escape_needs_no_stars_no_heat_and_out_of_turf() -> void:
	var s := _grab_escape()
	var w := _world(Vector3(100, 0, 0))
	w.interacting = [1]
	s.tick(w, 0.1)
	w.interacting = []
	w.stars[1] = 1
	w.in_turf = func(p: Vector3) -> bool: return p.x > 50.0
	assert_array(s.tick(w, 0.1)).is_empty()
	w.stars[1] = 0
	w.heat[1] = 0.5
	assert_array(s.tick(w, 0.1)).is_empty()
	w.heat[1] = 0.0
	assert_array(s.tick(w, 0.1)).is_empty()  # still in the turf
	w.positions[1] = Vector3(20, 0, 0)
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["advanced"])


func test_the_bone_drops_when_its_carrier_is_busted_and_the_other_player_finishes() -> void:
	var s := _grab_escape()
	var w := MissionWorld.new()
	w.positions = {1: Vector3(100, 0, 0), 2: Vector3(60, 0, 0)}
	w.interacting = [1]
	s.tick(w, 0.1)
	w.interacting = []
	w.positions[1] = Vector3(70, 0, 5)
	w.caught = [1]
	var ev := s.tick(w, 0.1)
	assert_array(_events(ev)).contains(["dropped"])
	assert_bool(s.active()).is_true()  # one player busted: the mission goes on
	assert_int(s.holder).is_equal(0)
	assert_that(s.item_at).is_equal(Vector3(70, 0, 5))
	w.caught = []
	w.positions[2] = Vector3(71, 0, 5)
	w.interacting = [2]
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["picked", "advanced"])  # out of the turf: escaped too
	assert_int(s.holder).is_equal(2)
	w.interacting = []
	w.positions[2] = Vector3(0, 0, 1)
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["succeeded"])


func test_a_cats_trip_throws_the_bone_ahead_and_fails_nothing() -> void:
	var s := _grab_escape()
	var w := MissionWorld.new()
	w.positions = {1: Vector3(100, 0, 0)}
	w.interacting = [1]
	s.tick(w, 0.1)
	w.interacting = []
	assert_int(s.holder).is_equal(1)
	w.tripped = {1: Vector3(103, 0, 0)}
	var ev := s.tick(w, 0.1)
	assert_array(_events(ev)).contains(["dropped"])
	assert_bool(s.active()).is_true()  # alone and tripped: still going, unlike a catch
	assert_that(s.item_at).is_equal(Vector3(103, 0, 0))
	w.tripped = {}
	w.interacting = [1]
	s.tick(w, 0.1)
	assert_int(s.holder).is_equal(0)  # 3 m off: beyond reach from where they fell
	w.positions[1] = Vector3(102.5, 0, 0)
	s.tick(w, 0.1)
	assert_int(s.holder).is_equal(1)  # a step to it and it's theirs again


func test_everyone_caught_at_once_fails() -> void:
	var s := _grab_escape()
	var w := MissionWorld.new()
	w.positions = {1: Vector3(10, 0, 0), 2: Vector3(20, 0, 0)}
	w.caught = [1, 2]
	var ev := s.tick(w, 0.1)
	assert_str(str(ev[-1]["reason"])).is_equal("caught")


func test_state_round_trips_for_co_op() -> void:
	var s := _grab_escape()
	s.item_at = Vector3(1, 2, 3)
	var copy := MissionState.new(s.mission)
	copy.apply_dict(s.to_dict())
	assert_that(copy.item_at).is_equal(Vector3(1, 2, 3))
	assert_bool(copy.active()).is_true()


# --- review fixes (#382) ---

func test_a_mission_without_usable_steps_is_not_offered() -> void:
	assert_bool(_mission([]).available()).is_false()
	assert_bool(_mission([{"id": "a", "type": "teleport"}]).available()).is_false()


func test_an_item_dropped_in_a_mission_without_a_grab_can_be_picked_up() -> void:
	var m := _mission([{"id": "a", "type": "deliver", "x": 100, "z": 0, "radius_m": 4}])
	var s := MissionState.new(m)
	s.start(1)
	var w := _world(Vector3(10, 0, 0))
	w.positions[2] = Vector3(50, 0, 0)
	w.caught = [1]
	s.tick(w, 0.1)
	assert_int(s.holder).is_equal(0)
	w = _world(Vector3(10, 0, 0))
	w.positions[2] = Vector3(10.5, 0, 0)
	w.interacting = [2]
	assert_array(_events(s.tick(w, 0.1))).contains(["picked"])
	assert_int(s.holder).is_equal(2)


func test_a_second_grab_places_a_new_item_out_of_hand() -> void:
	var m := _mission([
		{"id": "a", "type": "grab", "x": 10, "z": 0, "radius_m": 2},
		{"id": "b", "type": "grab", "x": 40, "z": 0, "radius_m": 2},
		{"id": "c", "type": "deliver", "x": 0, "z": 0, "radius_m": 4}])
	var s := MissionState.new(m)
	s.start(1)
	var w := _world(Vector3(10, 0, 0))
	w.interacting = [1]
	s.tick(w, 0.1)
	assert_int(s.step).is_equal(1)
	assert_int(s.holder).is_equal(0)
	assert_that(s.item_at).is_equal(Vector3(40, 0, 0))


func test_the_first_grab_uses_the_authored_radius() -> void:
	var m := _mission([{"id": "a", "type": "grab", "x": 10, "z": 0, "radius_m": 1},
		{"id": "b", "type": "go_to", "x": 90, "z": 0, "radius_m": 2}])
	var s := MissionState.new(m)
	s.start(1)
	var w := _world(Vector3(12, 0, 0))  # 2 m off: inside the pickup reach, outside the radius
	w.interacting = [1]
	s.tick(w, 0.1)
	assert_int(s.step).is_equal(0)
	w = _world(Vector3(10.5, 0, 0))
	w.interacting = [1]
	s.tick(w, 0.1)
	assert_int(s.step).is_equal(1)


func test_losing_the_followed_agent_restarts_the_clock() -> void:
	var m := _mission([{"id": "a", "type": "follow", "target": "nearest_traffic", "keep_within_m": 20, "for_s": 3},
		{"id": "b", "type": "go_to", "x": 900, "z": 0, "radius_m": 2}])
	var s := MissionState.new(m)
	s.start(1)
	var w := _world(Vector3.ZERO)
	w.traffic = {7: Vector3(5, 0, 0)}
	s.tick(w, 2.0)
	w.traffic = {}
	s.tick(w, 0.1)
	w.traffic = {8: Vector3(6, 0, 0)}
	s.tick(w, 1.0)
	assert_int(s.step).is_equal(0)
	s.tick(w, 2.5)
	assert_int(s.step).is_equal(1)


func test_follow_a_bus_ignores_other_traffic() -> void:
	var m := _mission([{"id": "a", "type": "follow", "target": "bus", "keep_within_m": 20, "for_s": 1},
		{"id": "b", "type": "go_to", "x": 900, "z": 0, "radius_m": 2}])
	var s := MissionState.new(m)
	s.start(1)
	var w := _world(Vector3.ZERO)
	w.traffic = {1: Vector3(3, 0, 0), 2: Vector3(200, 0, 0)}
	w.traffic_kind = {1: "sedan", 2: "bus"}
	s.tick(w, 0.5)
	assert_that(s.follow_id).is_equal(2)
	w.traffic_kind = {1: "sedan"}
	w.traffic = {1: Vector3(3, 0, 0)}
	s.tick(w, 5.0)
	assert_int(s.step).is_equal(0)  # no bus: nothing to follow


## Review on #397: a grab happens where the item lies (placed or dropped), not only at its spot.
func test_a_grab_happens_where_the_item_lies() -> void:
	var s := _grab_escape()
	s.item_at = Vector3(40, 0, 0)
	var w := _world(Vector3(41, 0, 0))
	w.interacting = [1]
	assert_array(_events(s.tick(w, 0.1))).contains_exactly(["picked", "advanced"])
