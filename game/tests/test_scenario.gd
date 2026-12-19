extends GdUnitTestSuite
## add-trailer-scenarios: the scenario format, the camera track and the step runner.

const SCHEMA := "res://../docs/scenario-format/scenario.schema.v1.json"
const TRAILER := "res://../trailer/scenarios"

var _mode_before: String


## Stands in for the play testbed: what the runner reads and writes.
## A player with the scripted stick (Player's scenario hook), and nothing else.
class StickPlayer extends Node3D:
	var scripted_wish := Vector3.INF
	var scripted_run := true
	var scripted_speed_mps := NAN


class FakeWorld extends Node3D:
	var _player: Node3D = null
	var _car: Node3D = null
	var _police: Node = null
	var _radio: Node = null
	var _wanted: Node = null
	var _day_night: Node = null
	var _fixed_cam: Camera3D = null
	var hud_hidden := false
	var mouse_free := false
	var scenario_anchors := PackedVector3Array()


func before_test() -> void:
	_mode_before = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


func _scenario(steps: Array, camera: Array = [], extra: Dictionary = {}) -> Scenario:
	var d := {"schema_version": 1, "id": "test", "length_s": 60.0, "steps": steps, "camera": camera}
	d.merge(extra, true)
	return Scenario.from_dict(d)


func _runner(s: Scenario, player: Node3D = null) -> ScenarioRunner:
	var w: FakeWorld = auto_free(FakeWorld.new())
	w._player = player
	add_child(w)
	var r: ScenarioRunner = auto_free(ScenarioRunner.new())
	r.setup(w, s)
	w.add_child(r)
	r.set_process(false)
	r.set_physics_process(false)
	r.start()
	return r


func test_trailer_scenarios_are_valid() -> void:
	var dir := ProjectSettings.globalize_path(TRAILER)
	var files := DirAccess.get_files_at(dir)
	assert_int(files.size()).is_greater(0)
	for f in files:
		if f.ends_with(".json"):
			var s := Scenario.load_file(dir.path_join(f))
			assert_array(Array(s.errors())).override_failure_message("%s: %s" % [f, s.errors()]).is_empty()
			assert_str(s.id()).is_equal(f.get_basename())


func test_the_schema_lists_the_runners_actions_events_and_actors() -> void:
	var schema: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(SCHEMA)))
	var step: Dictionary = schema["$defs"]["step"]["properties"]
	assert_array(step["do"]["enum"]).contains_exactly_in_any_order(Scenario.ACTIONS.keys())
	assert_array(step["event"]["enum"]).contains_exactly_in_any_order(Array(Scenario.EVENTS))
	assert_array(schema["$defs"]["actor"]["enum"]).contains_exactly_in_any_order(Array(Scenario.ACTORS))


func test_errors_name_what_is_wrong() -> void:
	var s := _scenario([
		{"do": "dance"},
		{"do": "wait"},
		{"do": "place", "actor": "dog", "at": [0, 0]},
		{"do": "until", "event": "lunch"},
		{"do": "fly_route", "points": [[0, 0, 0]]},
	], [{"t": 2, "pos": [0, 0, 0], "look": [1, 0, 0]}, {"t": 1, "follow": "player1"}], {"styles": ["noir"]})
	var e := " | ".join(s.errors())
	for bit in ["unknown action dance", "wait needs s", "unknown actor dog", "unknown event lunch", "two points", "time order", "needs look", "unknown style noir"]:
		assert_str(e).contains(bit)


func test_camera_eases_between_keys() -> void:
	var keys := [
		{"t": 0, "pos": [0, 0, 0], "look": [0, 0, -10], "fov": 40},
		{"t": 10, "pos": [10, 0, 0], "look": [10, 0, -10], "fov": 60, "ease": "linear"},
		{"t": 20, "pos": [20, 0, 0], "look": [20, 0, -10], "fov": 60},
	]
	var none := func(_a: String) -> Node3D: return null
	var half: Dictionary = CameraTrack.sample(keys, 5.0, none)
	assert_vector(half["pos"]).is_equal_approx(Vector3(5, 0, 0), Vector3.ONE * 0.001)
	assert_float(half["fov"]).is_equal_approx(50.0, 0.001)
	var early: Dictionary = CameraTrack.sample(keys, 12.0, none)
	assert_float((early["pos"] as Vector3).x).is_less(12.0)  # smooth: slow out of the key
	assert_vector(CameraTrack.sample(keys, 99.0, none)["pos"]).is_equal(Vector3(20, 0, 0))
	assert_vector(CameraTrack.sample(keys, -1.0, none)["pos"]).is_equal(Vector3.ZERO)


func test_camera_follows_in_the_actors_heading_frame() -> void:
	var actor: Node3D = auto_free(Node3D.new())
	add_child(actor)
	actor.global_position = Vector3(100, 0, 50)
	actor.global_rotation.y = PI / 2.0  # facing -x
	var resolve := func(a: String) -> Node3D: return actor if a == "car" else null
	var s := CameraTrack.sample([{"t": 0, "follow": "car", "offset": [0, 2, 8], "look_at": "car", "look_offset": [0, 1, 0]}], 0.0, resolve)
	assert_vector(s["pos"]).is_equal_approx(Vector3(108, 2, 50), Vector3.ONE * 0.01)  # behind it is +x now
	assert_vector(s["look"]).is_equal_approx(Vector3(100, 1, 50), Vector3.ONE * 0.01)


func test_steps_hold_on_wait_then_run_on() -> void:
	ContentMode.set_mode("gritty", false)
	var r := _runner(_scenario([
		{"do": "wait", "s": 2.0},
		{"do": "set_style", "style": "clean"},
		{"do": "wait", "s": 1.0},
	]))
	r._process(1.0)
	assert_str(ContentMode.current).is_equal("gritty")
	r._process(1.5)
	assert_str(ContentMode.current).is_equal("clean")
	assert_bool(r.playing).is_true()
	r._process(1.0)
	assert_bool(r.playing).is_false()  # every step done: the scene is over


func test_until_waits_for_the_event_or_times_out() -> void:
	var r := _runner(_scenario([{"do": "until", "event": "busted", "timeout_s": 10.0}, {"do": "set_style", "style": "dystopia"}]))
	ContentMode.set_mode("gritty", false)
	r._process(1.0)
	assert_str(ContentMode.current).is_equal("gritty")
	r._events["busted"] = true
	r._process(0.1)
	assert_str(ContentMode.current).is_equal("dystopia")
	assert_str(r.lines[r.lines.size() - 2]).contains("busted happened")
	var late := _runner(_scenario([{"do": "until", "event": "busted", "timeout_s": 3.0}]))
	late._process(2.0)
	assert_bool(late.playing).is_true()
	late._process(1.5)
	assert_bool(late.playing).is_false()
	assert_str(late.lines[late.lines.size() - 1]).contains("busted timed out")


func test_the_render_stops_at_its_length() -> void:
	var r := _runner(_scenario([{"do": "wait", "s": 100.0}], [], {"length_s": 5.0}))
	r._process(4.0)
	assert_bool(r.playing).is_true()
	r._process(1.5)
	assert_bool(r.playing).is_false()


func test_a_flown_path_passes_through_its_points_at_an_even_speed() -> void:
	var r := _runner(_scenario([]))
	var plan := r._fly_plan({"points": [[0, 100, 0], [0, 100, -100], [100, 100, -200]], "speed_mps": 20.0})
	var samples: PackedVector3Array = plan["samples"]
	var along: PackedFloat32Array = plan["along"]
	assert_vector(samples[0]).is_equal(Vector3(0, 100, 0))
	assert_vector(samples[samples.size() - 1]).is_equal(Vector3(100, 100, -200))
	var total := along[along.size() - 1]
	assert_float(total).is_between(240.0, 260.0)
	var a := ScenarioRunner.path_at(samples, along, 50.0)
	var b := ScenarioRunner.path_at(samples, along, 60.0)
	assert_float(a.distance_to(b)).is_equal_approx(10.0, 0.3)


func test_an_orbit_circles_the_actor_and_looks_at_it() -> void:
	var actor: Node3D = auto_free(Node3D.new())
	add_child(actor)
	actor.global_position = Vector3(10, 0, 10)
	var resolve := func(a: String) -> Node3D: return actor if a == "player1" else null
	var key := {"t": 0, "orbit": "player1", "radius": 5, "height": 2, "start_deg": 0, "deg_per_s": 90}
	var at0: Dictionary = CameraTrack.sample([key], 0.0, resolve)
	assert_vector(at0["pos"]).is_equal_approx(Vector3(10, 2, 15), Vector3.ONE * 0.01)
	assert_vector(at0["look"]).is_equal_approx(Vector3(10, 1, 10), Vector3.ONE * 0.01)
	var at1: Dictionary = CameraTrack.sample([key], 1.0, resolve)  # a quarter turn on
	assert_vector(at1["pos"]).is_equal_approx(Vector3(15, 2, 10), Vector3.ONE * 0.01)
	assert_array(Array(Scenario.from_dict({"schema_version": 1, "id": "o", "length_s": 1, "steps": [], "camera": [key]}).errors())).is_empty()


func test_the_other_player_is_a_stand_in_dressed_as_their_part() -> void:
	var p2 := {"body": 1, "hair_colour": 2}
	var s := _scenario([], [], {"plays_as": "player2"})
	var r := _runner(s)
	var local: Node3D = auto_free(Node3D.new())
	r.world.add_child(local)
	r.world.set("_player", local)
	r.cast = {"player1": CharacterProfile.normalise({"body": 0}), "player2": CharacterProfile.normalise(p2)}
	assert_object(r.resolve("player2")).is_same(local)
	var stand_in := r.resolve("player1")
	assert_object(stand_in).is_instanceof(RemotePlayer)
	assert_object(r.resolve("player1")).is_same(stand_in)  # built once


func test_the_stand_in_runs_to_its_goal_then_the_route_is_done() -> void:
	var r := _runner(_scenario([
		{"do": "place", "actor": "player2", "at": [0, 0, 0]},
		{"do": "run_to", "actor": "player2", "to": [0, 0, -9.6], "wait": true},
		{"do": "set_style", "style": "dystopia"},
	]))
	ContentMode.set_mode("clean", false)
	for i in range(60):  # one second
		r._physics_process(1.0 / 60.0)
	assert_float(r._partner_at.z).is_equal_approx(-6.0, 0.05)
	assert_float(r._partner_yaw).is_equal_approx(0.0, 0.01)  # facing -z, where it runs
	for i in range(70):
		r._physics_process(1.0 / 60.0)
	r._process(0.0)
	assert_vector(r._partner_at).is_equal_approx(Vector3(0, 0, -9.6), Vector3.ONE * 0.01)
	assert_str(ContentMode.current).is_equal("dystopia")  # the wait ended with the run


func test_the_local_player_runs_by_the_scripted_stick_then_gets_it_back() -> void:
	var r := _runner(_scenario([{"do": "run_to", "actor": "player1", "points": [[0, 0, -10], [10, 0, -10]]}]))
	var p: StickPlayer = auto_free(StickPlayer.new())
	r.world.add_child(p)
	r.world.set("_player", p)
	r._do({"do": "run_to", "actor": "player1", "points": [[0, 0, -10], [10, 0, -10]]})
	r._physics_process(0.016)
	assert_vector(p.scripted_wish).is_equal_approx(Vector3(0, 0, -1), Vector3.ONE * 0.001)
	assert_bool(p.scripted_run).is_true()
	p.global_position = Vector3(0, 0, -9.5)  # first goal reached: on to the next
	r._physics_process(0.016)
	assert_vector(p.scripted_wish).is_equal_approx(Vector3(1, 0, 0), Vector3.ONE * 0.06)
	p.global_position = Vector3(9.5, 0, -10)
	r._physics_process(0.016)
	assert_vector(p.scripted_wish).is_equal(Vector3.INF)  # done: the stick is theirs again
	assert_bool(r._routes.is_empty()).is_true()


func test_turn_faces_a_player_toward_a_point_without_moving_them() -> void:
	var r := _runner(_scenario([{"do": "place", "actor": "player2", "at": [2, 0, 3]}]))
	var p: StickPlayer = auto_free(StickPlayer.new())
	r.world.add_child(p)
	r.world.set("_player", p)
	p.global_position = Vector3(1, 0, 1)
	r._do({"do": "turn", "actor": "player1", "face": [6, 1]})  # due +x of the player
	assert_vector(p.global_position).is_equal(Vector3(1, 0, 1))
	assert_float(p.global_rotation.y).is_equal_approx(-PI / 2, 0.001)
	r._do({"do": "turn", "actor": "player2", "face": [2, -5]})  # due -z of the stand-in
	assert_vector(r._partner_at).is_equal_approx(Vector3(2, 0, 3), Vector3.ONE * 0.01)
	assert_float(r._partner_yaw).is_equal_approx(0.0, 0.001)


func test_a_bust_stops_the_scripted_run() -> void:
	var r := _runner(_scenario([]))
	var p: StickPlayer = auto_free(StickPlayer.new())
	r.world.add_child(p)
	r.world.set("_player", p)
	r._do({"do": "run_to", "actor": "player1", "to": [0, 0, -50]})
	r._physics_process(0.016)
	r._on_busted()
	assert_vector(p.scripted_wish).is_equal(Vector3.INF)
	assert_bool(r._routes.is_empty()).is_true()
	assert_bool(r._events.get("busted", false)).is_true()


func test_camera_hold_keeps_the_camera_still() -> void:
	var r := _runner(_scenario([{"do": "wait", "s": 30}], [{"t": 0, "pos": [0, 5, 0], "look": [0, 0, -10]}, {"t": 10, "pos": [100, 5, 0], "look": [100, 0, -10]}]))
	r.prepare()
	r.start()
	r._process(2.0)
	var x := r.camera().global_position.x
	assert_float(x).is_greater(0.0)  # the track moves it until the hold
	r._do({"do": "camera_hold"})
	r._process(3.0)
	assert_float(r.camera().global_position.x).is_equal(x)


func test_a_lane_offset_moves_a_route_to_the_right_of_travel() -> void:
	var pts := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, -10), Vector3(0, 0, -20)])
	var lane := ScenarioRunner.lane_offset(pts, 2.0)  # heading -z: right is +x
	for p in lane:
		assert_float(p.x).is_equal_approx(2.0, 0.001)
	assert_array(Array(ScenarioRunner.lane_offset(pts, 0.0))).is_equal(Array(pts))


func test_a_render_hides_the_hud_and_leaves_the_mouse_free() -> void:
	var r := _runner(_scenario([]))
	r.prepare()
	assert_bool(r.world.get("hud_hidden")).is_true()
	assert_bool(r.world.get("mouse_free")).is_true()


func test_camera_hold_frames_the_target_once_it_exists_then_holds() -> void:
	var r := _runner(_scenario([{"do": "wait", "s": 30}], [{"t": 0, "pos": [0, 5, 10], "look": [0, 0, 0]}, {"t": 10, "pos": [0, 5, 10], "look": [0, 0, 0]}]))
	r.prepare()
	r.start()
	r._process(0.1)
	r._do({"do": "camera_hold", "frame": "player2", "distance_m": 3.0, "height_m": 1.5})
	r._partner_body("player2").global_position = Vector3(0, 0, 0)
	r._process(0.1)
	assert_vector(r.camera().global_position).is_equal_approx(Vector3(0, 1.5, 3), Vector3.ONE * 0.01)
	r._partner.global_position = Vector3(50, 0, 0)  # framed once: it does not follow
	r._process(0.1)
	assert_vector(r.camera().global_position).is_equal_approx(Vector3(0, 1.5, 3), Vector3.ONE * 0.01)


func test_a_stuck_scripted_run_sidesteps_then_carries_on() -> void:
	var r := _runner(_scenario([{"do": "wait", "s": 30}]))
	var p: StickPlayer = auto_free(StickPlayer.new())
	r.world.add_child(p)
	r.world.set("_player", p)
	r._do({"do": "run_to", "actor": "player1", "to": [0, 0, -20]})
	for i in range(45):  # 0.75 s without moving: stuck
		r._physics_process(1.0 / 60.0)
	assert_float(absf(p.scripted_wish.x)).is_greater(0.8)  # sideways
	for i in range(40):
		p.global_position.x += 0.1  # it moves again
		r._physics_process(1.0 / 60.0)
	assert_vector(p.scripted_wish).is_equal_approx(Vector3(0, 0, -1), Vector3(0.3, 0.01, 0.1))  # on toward the goal


class OfficerPolice extends Node:
	signal busted
	var placed: Array = []

	func place_officer(at: Vector3) -> Node3D:
		placed.append(at)
		return null


func test_place_officer_puts_an_officer_where_it_says() -> void:
	var s := _scenario([{"do": "place_officer", "at": [3, 0, 4]}, {"do": "wait", "s": 1.0}])
	assert_array(Array(s.errors())).is_empty()
	var w: FakeWorld = auto_free(FakeWorld.new())
	add_child(w)
	var police: OfficerPolice = auto_free(OfficerPolice.new())
	w._police = police
	var r: ScenarioRunner = auto_free(ScenarioRunner.new())
	r.setup(w, s)
	w.add_child(r)
	r.start()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_int(police.placed.size()).is_equal(1)
	assert_float(Vector2(police.placed[0].x, police.placed[0].z).distance_to(Vector2(3, 4))).is_less(0.01)
	assert_array(Array(_scenario([{"do": "place_officer"}]).errors())).is_not_empty()  # needs at


class RollingDriver extends Node3D:
	var driving := true
	var slow := false
	var door_used := false

	func is_driving() -> bool:
		return driving

	func try_exit_vehicle(through_door: bool = false) -> bool:
		if not slow:
			return false  # the game refuses while the car rolls
		driving = false
		door_used = through_door
		return true


func test_exit_vehicle_waits_for_the_car_to_slow_then_gets_out_through_the_door() -> void:
	var s := _scenario([{"do": "exit_vehicle", "door": true}, {"do": "still", "name": "out"}])
	assert_array(Array(s.errors())).is_empty()
	var p: RollingDriver = auto_free(RollingDriver.new())
	var r := _runner(s, p)
	r._process(0.1)
	r._process(0.1)
	assert_bool(p.driving).is_true()  # still rolling: held, the next step waits
	assert_int(r._step).is_equal(1)
	assert_float(r._exit_until).is_greater(0.0)
	p.slow = true
	r._process(0.1)
	assert_bool(p.driving).is_false()
	assert_bool(p.door_used).is_true()
	assert_int(r._step).is_greater(1)  # and on to the next step


func test_exit_vehicle_gives_up_on_a_car_that_never_slows() -> void:
	var p: RollingDriver = auto_free(RollingDriver.new())
	var r := _runner(_scenario([{"do": "exit_vehicle"}, {"do": "wait", "s": 30.0}]), p)
	for i in range(int(ScenarioRunner.EXIT_WAIT_S / 0.5) + 3):
		r._process(0.5)
	assert_int(r._step).is_equal(2)  # moved on without them



class CoastingCar extends Node3D:
	var kph := 20.0
	var override_throttle := -1.0
	var override_brake := -1.0
	var override_hold := false

	func speed_kph() -> float:
		return absf(kph)

	func forward_speed() -> float:
		return kph / 3.6  # negative: rolling backward


func test_a_stopped_drive_keeps_the_car_braked_and_then_held() -> void:
	# The car's overrides last one physics frame, so a single handbrake let it coast 15 m.
	var s := _scenario([{"do": "drive_route", "points": [[0, 0]], "speed_kph": 20}, {"do": "wait", "s": 10.0}])
	var r := _runner(s)
	var car: CoastingCar = auto_free(CoastingCar.new())
	r.world._car = car
	r.add_child(car)
	r._physics_process(1.0 / 60.0)  # at the last point: the route ends
	for i in range(3):
		car.override_brake = -1.0
		r._physics_process(1.0 / 60.0)
		assert_float(car.override_brake).is_equal(1.0)  # braking every frame while it rolls
	car.kph = 0.0
	car.override_hold = false
	r._physics_process(1.0 / 60.0)
	assert_bool(car.override_hold).is_true()  # then held


## Review on #397: points have two or three numbers; person actions take a player; a route
## always moves its own vehicle; an empty foot route is refused.
func test_errors_catch_bad_points_actors_and_empty_routes() -> void:
	var s := _scenario([
		{"do": "place", "actor": "player2", "at": [42]},
		{"do": "walk_to", "actor": "car", "to": [10, 20]},
		{"do": "fly_route", "actor": "car", "points": [[0, 0, 0], [1, 0, 1]]},
		{"do": "run_to", "actor": "player2", "points": []},
		{"do": "run_to", "actor": "player1", "points": [[0, 0], [1, 2, 3, 4]]},
	])
	var e := " | ".join(s.errors())
	for bit in ["at must be [x, z] or [x, y, z]", "walk_to moves a person", "fly_route moves the helicopter", "run_to points is empty", "points must each be"]:
		assert_str(e).contains(bit)
	assert_array(_scenario([{"do": "drive_route", "points": [[0, 0], [5, 5]]}, {"do": "fly_route", "actor": "helicopter", "points": [[0, 0], [5, 5]]}]).errors()).is_empty()


## Review on #397: a local scripted run keeps the scenario's own speed.
func test_a_local_run_keeps_its_speed() -> void:
	var r := _runner(_scenario([]))
	var p: StickPlayer = auto_free(StickPlayer.new())
	r.world.add_child(p)
	r.world.set("_player", p)
	r._do({"do": "run_to", "actor": "player1", "speed_mps": 1.0, "to": [0, 0, -10]})
	r._physics_process(0.016)
	assert_float(p.scripted_speed_mps).is_equal(1.0)


## Review on #397: a car rolling backward at a route's end is held, not braked (brake on a
## car that is still or reversing is the reverse control).
func test_a_car_rolling_backward_is_held_not_braked() -> void:
	var s := _scenario([{"do": "drive_route", "points": [[0, 0]], "speed_kph": 20}, {"do": "wait", "s": 10.0}])
	var r := _runner(s)
	var car: CoastingCar = auto_free(CoastingCar.new())
	r.world._car = car
	r.add_child(car)
	car.kph = -2.0
	r._physics_process(1.0 / 60.0)
	car.override_brake = -1.0
	car.override_hold = false
	r._physics_process(1.0 / 60.0)
	assert_float(car.override_brake).is_equal(-1.0)
	assert_bool(car.override_hold).is_true()


## Review on #397: the run does not finish while a still is waiting for its frame.
func test_finished_waits_for_a_still_in_flight() -> void:
	var r := _runner(_scenario([{"do": "wait", "s": 0.1}], [], {"length_s": 0.05}))
	r.stills_dir = ProjectSettings.globalize_path("user://test_stills_%d" % Time.get_ticks_usec())
	var done := [false]
	r.finished.connect(func() -> void: done[0] = true)
	r._save_still("x")
	r.t = 1.0
	r.set_process(true)
	r._process(0.016)
	assert_bool(done[0]).is_false()
	RenderingServer.frame_post_draw.emit()  # headless runs draw no frames: the draw, by hand
	await get_tree().process_frame
	assert_bool(done[0]).is_true()
