extends GdUnitTestSuite
## The testbed on the proving ground (add-proving-ground): `--pack` starts the player on the
## pack's own start line, and the lap readout appears on the loop, starts at the line and
## hides off the loop.

const TESTBED := preload("res://scenes/play_testbed.tscn")
const CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")

var _bed: Node


func before() -> void:
	_bed = TESTBED.instantiate()
	_bed.set("_pack_id", "code430.proving-ground")
	_bed.set("_start_in_car", true)
	_bed.set("_mute", true)
	_bed.set("_traffic_cap", 0)
	_bed.set("_peds_cap", 0)
	add_child(_bed)
	var until := Time.get_ticks_msec() + 180000  # the map loads on a thread under the loading screen
	while not _bed.get("map_loaded") and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	for i in range(600):
		await get_tree().process_frame
		var player: Variant = _bed.get("_player")
		if player != null and player.is_driving():
			break
	var started: Variant = _bed.get("_player")
	assert_bool(started != null and started.is_driving()).override_failure_message("the testbed never put the player in the car (600 frames)").is_true()


func after_test() -> void:
	var streamer: Node = _bed.get("_streamer") if _bed != null else null
	if streamer != null and streamer.has_method("flush"):
		for i in range(600):
			if not streamer.call("is_busy"):
				break
			await get_tree().process_frame
		streamer.flush()


func after() -> void:
	get_tree().paused = false
	if _bed == null:
		return
	var streamer: Node = _bed.get("_streamer")
	if streamer != null:
		streamer.process_mode = Node.PROCESS_MODE_DISABLED
		var pending: Dictionary = streamer.get("_pending")
		for i in range(1200):
			if pending.is_empty() or _all_done(pending):
				break
			await get_tree().process_frame
	var radio: Radio = _bed.get("_radio")
	for i in range(1200):
		if radio == null or not radio.rendering():
			break
		await get_tree().process_frame
	_bed.queue_free()
	for i in range(60):
		await get_tree().process_frame


func _all_done(pending: Dictionary) -> bool:
	for coord in pending:
		if not WorkerThreadPool.is_task_completed(pending[coord]["task"]):
			return false
	return true


func _car() -> VehicleBody3D:
	return _bed.get("_car")


func _lap_label() -> Label:
	return _bed.get("_lap_label")


## Moves the car to (x, z) at road height and lets a frame pass.
func _place(x: float, z: float) -> void:
	var car := _car()
	car.linear_velocity = Vector3.ZERO
	car.global_position = Vector3(x, car.global_position.y, z)
	await get_tree().process_frame
	await get_tree().process_frame


func test_pack_flag_starts_on_the_proving_ground_start_line() -> void:
	var pack: MapPack = _bed.get("_pack")
	assert_str(str(pack.manifest.get("id", ""))).is_equal("code430.proving-ground")
	var car := _car()
	assert_float(car.global_position.x).is_equal_approx(-1.75, 2.0)
	assert_float(car.global_position.z).is_equal_approx(-340.0, 2.0)


func test_lap_readout_shows_on_the_loop_starts_at_the_line_and_hides_off_it() -> void:
	var label := _lap_label()
	assert_object(label).is_not_null()
	await _place(-1.75, -320.0)
	assert_bool(label.visible).is_true()
	assert_str(label.text).starts_with("LAP  --:--.-")
	# Across the start line at z = -180, heading south, in small steps like a car would.
	for z in range(-200, -150, 5):
		await _place(-6.0, float(z))
	assert_str(label.text).starts_with("LAP  0:0")
	# Into the main city grid, off every loop road: the readout hides and the lap resets.
	await _place(-320.0, -270.0)
	assert_bool(label.visible).is_false()
	var timer: LapTimer = _bed.get("_lap")
	assert_float(timer.current_s).is_equal(-1.0)


func test_arrest_respawns_the_driver_of_a_moving_car_on_foot() -> void:
	var player: Player = _bed.get("_player")
	var car := _car()
	player.enter_vehicle(car)
	car.linear_velocity = Vector3.FORWARD * (player.config.exit_max_speed_mps + 1.0)
	assert_bool(player.try_exit_vehicle()).is_false()

	await _assert_vehicle_recovery(player, car, "busted", "police")


func test_death_respawns_an_airborne_pilot_on_foot() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	var heli := FlyableHelicopter.new()
	_bed.add_child(heli)
	heli.place_at(Transform3D(Basis(), player.global_position + Vector3.UP * 30.0))
	heli.freeze = false
	heli.engine = 1.0
	player.enter_vehicle(heli)
	for i in range(5):
		await get_tree().physics_frame
	assert_bool(heli.can_exit()).is_false()

	await _assert_vehicle_recovery(player, heli, "wasted", "hospital")


func _assert_vehicle_recovery(player: Player, vehicle: VehicleBody3D, how: String, kind: String) -> void:
	var pack: MapPack = _bed.get("_pack")
	var place := Services.nearest(pack.services, kind, player.global_position)
	assert_object(place).is_not_null()
	var arrival := Services.arrival(place, pack.graph)
	_bed.call("_caught", how)

	assert_bool(player.is_driving()).is_false()
	assert_int(vehicle.get("driver_peer_id")).is_equal(0)
	assert_bool((player.get_node("Mesh") as Node3D).visible).is_true()
	assert_bool((player.get_node("Shape") as CollisionShape3D).disabled).is_false()
	assert_bool(player.camera().current).is_true()
	for i in range(3):
		await get_tree().physics_frame
	assert_vector(player.global_position).is_equal_approx(arrival + Vector3.UP, Vector3(0.1, 0.3, 0.1))


## Sends the player through the map's Go to path with a street at the requested heading.
func _go_to_heading(heading_deg: float) -> void:
	var pack: MapPack = _bed.get("_pack")
	var start: Vector3 = pack.spawn_transform().origin
	var toward: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(heading_deg))
	var street: RoadGraph.RoadNode = RoadGraph.RoadNode.new()
	street.id = "facing-test-street"
	street.position = start + toward * 4.0
	var place: Services.Place = Services.Place.new()
	place.at = start - toward * 4.0
	place.road_node = street.id
	pack.graph.nodes[street.id] = street
	_bed.call("_go_to_place", place)
	pack.graph.nodes.erase(street.id)


## Turns the rig and the camera orbit away from each other (and from the body), so a reset
## that doesn't happen shows up before any walking can turn the rig back (CodeRabbit on #207).
func _scramble(player: Player) -> void:
	(player.get_node("Mesh") as Node3D).rotation.y += 2.0
	player.set("_yaw", wrapf(float(player.get("_yaw")) - 1.3, -PI, PI))
	player.call("_apply_camera_angles")


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()


## Straight after a reset, before any movement: the rig faces where the camera looks, and
## (when given) the expected street or car direction.
func _assert_reset(player: Player, expected: Vector3 = Vector3.ZERO) -> void:
	var rig_forward := _flat(-player.rig().global_basis.z)
	var camera_forward := _flat(-(player.get_node("CameraPivot") as Node3D).global_basis.z)
	assert_float(rad_to_deg(rig_forward.angle_to(camera_forward))).override_failure_message(
		"rig and camera disagree right after the reset").is_less(5.0)
	if expected != Vector3.ZERO:
		assert_float(rad_to_deg(rig_forward.angle_to(_flat(expected)))).override_failure_message(
			"the rig doesn't face the expected direction right after the reset").is_less(10.0)


## Walks long enough for the turn to settle, then compares the rig's front with its travel.
func _assert_forward_walk(player: Player) -> void:
	var start: Vector3 = player.global_position
	Input.action_press("move_forward")
	for frame in range(36):
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var travel: Vector3 = player.global_position - start
	travel.y = 0.0
	assert_float(travel.length()).is_greater(0.5)
	var facing: Vector3 = -player.rig().global_basis.z
	var error_deg: float = rad_to_deg(facing.angle_to(travel))
	assert_float(error_deg).is_less(30.0)


func test_walking_faces_travel_after_map_go_to() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	_scramble(player)
	_go_to_heading(231.0)
	_assert_reset(player, Vector3.FORWARD.rotated(Vector3.UP, -deg_to_rad(231.0)))
	await _assert_forward_walk(player)


func test_walking_faces_travel_after_direct_placement() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	_go_to_heading(231.0)
	var pack: MapPack = _bed.get("_pack")
	_scramble(player)
	_bed.call("_place_player", pack.spawn_transform().origin)
	_assert_reset(player)
	await _assert_forward_walk(player)


func test_walking_faces_travel_after_leaving_a_car() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	_go_to_heading(180.0)
	var pack: MapPack = _bed.get("_pack")
	var at: Vector3 = pack.spawn_transform().origin + Vector3.UP * 15.0
	var floor_body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(20.0, 1.0, 20.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = at - Vector3.UP * 0.5
	add_child(floor_body)
	var car: VehicleBody3D = auto_free(CAR_SCENE.instantiate())
	car.freeze = true
	car.position = at + Vector3.UP * 0.6
	add_child(car)
	for heading_deg: float in [0.0, 90.0, 231.0]:
		car.rotation.y = -deg_to_rad(heading_deg)
		player.enter_vehicle(car)
		await get_tree().physics_frame
		await get_tree().physics_frame
		_scramble(player)
		assert_bool(player.try_exit_vehicle()).is_true()
		_assert_reset(player, -car.global_basis.z)
		await _assert_forward_walk(player)


func test_walking_faces_travel_after_busted_respawn() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	_go_to_heading(231.0)
	player.enter_vehicle(_car())
	_scramble(player)
	_bed.call("_caught", "busted")
	_assert_reset(player)
	await _assert_forward_walk(player)


func test_walking_faces_travel_after_wasted_respawn() -> void:
	var player: Player = _bed.get("_player")
	player.exit_vehicle()
	_go_to_heading(231.0)
	_scramble(player)
	_bed.call("_caught", "wasted")
	_assert_reset(player)
	await _assert_forward_walk(player)
