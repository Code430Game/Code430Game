extends GdUnitTestSuite
## Exercise the proving-ground doors through the testbed and the player's interact action.

const TESTBED := preload("res://scenes/play_testbed.tscn")
const PACK_ID := "code430.proving-ground"
const POSITION_TOLERANCE := Vector3.ONE * 0.05

var _bed: Node3D
var _player: Player
var _loader: InteriorLoader
var _door: InteriorDoors.Door
var _prompt: Label
var _fade: ColorRect
var _previous_map: String


func before_test() -> void:
	_previous_map = PackLoader.active_map


func after_test() -> void:
	Input.action_release("interact")
	Input.action_release("move_forward")
	if is_instance_valid(_bed):
		var streamer: ChunkStreamer = _bed.get("_streamer")
		streamer.process_mode = Node.PROCESS_MODE_DISABLED
		streamer.flush()
		var radio: Radio = _bed.get("_radio")
		while radio.rendering():
			await get_tree().process_frame
		_bed.queue_free()
		await get_tree().process_frame
	PackLoader.set_active_map(_previous_map)


func test_street_prompt_round_trip_and_second_press_during_fade(timeout := 15000) -> void:
	await _start("--spawn-at-door")
	await _assert_map_hud(true)
	assert_vector(_player.global_position).is_equal_approx(_door.standing_point, POSITION_TOLERANCE)
	assert_str(_prompt.text).is_equal("Y  enter")
	_bed.set("_keyboard", true)
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_equal("E  enter")
	await _press_interact()
	assert_bool(_player.input_locked).is_true()
	assert_bool(_fade.visible).is_true()
	assert_bool(_loader.is_inside()).is_false()
	var at: Vector3 = _player.global_position
	Input.action_press("move_forward")
	await _physics_frames(2)
	Input.action_release("move_forward")
	assert_vector(_player.global_position).is_equal(at)
	if not _loader.is_inside():
		await _loader.entered
	assert_float(_fade.modulate.a).is_equal(1.0)
	assert_bool(_player.input_locked).is_true()
	# A fresh press at the exit would leave if the fade-in did not hold input.
	await _press_interact()
	await _finish_fade()
	assert_bool(_loader.is_inside()).is_true()
	await _assert_map_hud(false)
	assert_str(_prompt.text).is_equal("E  leave")
	await _press_interact()
	await _finish_fade()
	assert_bool(_loader.is_inside()).is_false()
	await _assert_map_hud(true)
	assert_bool(_fade.visible).is_false()
	assert_vector(_player.global_position).is_equal_approx(_door.standing_point, POSITION_TOLERANCE)
	assert_str(_prompt.text).is_equal("E  enter")
	var entered_rows: Array[Dictionary] = []
	for line: String in PlayLog.report_tail().split("\n", false):
		var row: Dictionary = JSON.parse_string(line)
		if row["kind"] == "interior_entered":
			entered_rows.append(row["fields"])
	assert_array(entered_rows).contains_exactly([{"kit": "back_room"}])


func test_vehicle_wins_at_the_door_and_driving_cannot_enter(timeout := 15000) -> void:
	await _start("--spawn-at-door")
	var car: VehicleBody3D = _bed.get("_car")
	car.freeze = true
	car.global_transform = Transform3D(Basis.IDENTITY, _door.standing_point + _door.outward)
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_equal("Y  get in")
	await _press_interact()
	for k in range(120):  # getting in through the door takes about a second
		if _player.vehicle == car:
			break
		await get_tree().physics_frame
	assert_object(_player.vehicle).is_same(car)
	assert_bool(_loader.is_inside()).is_false()
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_empty()
	await _press_interact()
	assert_bool(_player.input_locked).is_false()
	assert_bool(_loader.is_inside()).is_false()


func test_netted_and_second_peer_block_the_door(timeout := 15000) -> void:
	await _start("--spawn-at-door")
	assert_bool(_player.apply_police_net(2.0, 0.1, 0.1)).is_true()
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).starts_with("NETTED")
	await _press_interact()
	assert_bool(_player.input_locked).is_false()
	assert_bool(_loader.is_inside()).is_false()
	_player.clear_police_net()
	var remote: Node = auto_free(Node.new())
	var peer_id: int = Players.LOCAL_PEER_ID + 1
	Players.register(peer_id, remote)
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_empty()
	await _press_interact()
	assert_bool(_player.input_locked).is_false()
	assert_bool(_loader.is_inside()).is_false()
	Players.unregister(peer_id)
	var previous_peers: Dictionary = Session.peers
	Session.peers = {Players.LOCAL_PEER_ID: {}, peer_id: {}}
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_empty()
	await _press_interact()
	assert_bool(_player.input_locked).is_false()
	assert_bool(_loader.is_inside()).is_false()
	Session.peers = previous_peers


func test_start_inside_flag_places_player_at_the_exit(timeout := 15000) -> void:
	await _start("--interior=back_room")
	await _assert_map_hud(false)
	assert_object(_loader.current_door()).is_same(_door)
	var room: BackRoom = _loader.get_node("BackRoom")
	assert_vector(_player.global_position).is_equal_approx(room.to_global(room.spawn_point), POSITION_TOLERANCE)
	assert_str(_prompt.text).is_equal("Y  leave")
	_player.global_position = room.to_global(Vector3.ZERO)
	_bed.call("_update_action_prompt")
	assert_str(_prompt.text).is_empty()
	_bed.call("_step_foot_reset", true, Controls.hold_s())
	assert_bool(_loader.is_inside()).is_false()
	await _assert_map_hud(true)


func test_peer_join_forces_leave_and_restores_map_hud(timeout := 15000) -> void:
	await _start("--interior=back_room")
	assert_bool(_loader.is_inside()).is_true()
	await _assert_map_hud(false)
	var peer_id := Players.LOCAL_PEER_ID + 1
	var previous_peers: Dictionary = Session.peers
	Session.peers = {Players.LOCAL_PEER_ID: {}, peer_id: {}}
	Session.peer_joined.emit(peer_id, {})
	Session.peers = previous_peers
	assert_bool(_loader.is_inside()).is_false()
	assert_vector(_player.global_position).is_equal_approx(_door.standing_point, POSITION_TOLERANCE)
	await _assert_map_hud(true)


func _assert_map_hud(shown: bool) -> void:
	# The HUD updates in _process. Physics ticks can run together before that update.
	await get_tree().process_frame
	await get_tree().process_frame
	var minimap: Minimap = _bed.get("_minimap")
	var readout: Label = _bed.get("_hud")
	var weather: Control = _bed.get_node("HUD/WeatherStrip")
	assert_bool(minimap.visible).is_equal(shown)
	assert_bool("\nx " in readout.text).is_equal(shown)
	assert_int(readout.get_line_count()).is_equal(2 if shown else 1)
	assert_bool(weather.visible).is_true()


func _start(flag: String) -> void:
	_bed = TESTBED.instantiate()
	_bed.call("_parse_args", PackedStringArray(["--pack=" + PACK_ID, "--traffic=0",
		"--peds=0", "--parking-occupancy=0", flag]))
	add_child(_bed)
	await _bed.map_ready
	_player = _bed.get("_player")
	_loader = _bed.get("_interior_loader")
	var doors: InteriorDoors = _bed.get("_interior_doors")
	_door = doors.doors[0]
	_prompt = _bed.get("_prompt")
	_fade = _bed.get("_interior_fade")
	await _physics_frames(2)
	_bed.call("_update_action_prompt")


func _press_interact() -> void:
	Input.action_press("interact")
	await _physics_frames(2)
	Input.action_release("interact")


func _physics_frames(count: int) -> void:
	for frame in range(count):
		await get_tree().physics_frame


func _finish_fade() -> void:
	while _player.input_locked:
		await get_tree().process_frame
	_bed.call("_update_action_prompt")
