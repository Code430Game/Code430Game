extends GdUnitTestSuite
# ci: fast clock
## The player's car from the catalogue: it stands on its wheels, carries the entry's mass and
## handling, and taking a traffic car keeps that car's class and colour.


func _floor(size: Vector3 = Vector3(200, 1, 200)) -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position.y = -0.5
	floor.add_child(cs)
	add_child(floor)


func _car(id: String, at: Vector3 = Vector3(0, 0.4, 0)) -> VehicleBody3D:
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", id)
	add_child(car)
	car.global_position = at
	return car


func test_every_class_stands_on_its_wheels_with_its_handling() -> void:
	_floor()
	var cars := {}
	var x := -40.0
	for id: String in ["sedan", "hatchback", "coupe", "suv", "pickup", "van", "box_truck", "taxi", "bus"]:
		cars[id] = _car(id, Vector3(x, 0.4, 0))
		x += 10.0
	for i in range(150):
		await get_tree().physics_frame
	for id: String in cars:
		var car: VehicleBody3D = cars[id]
		var e: Dictionary = VehicleCatalogue.entry(id)
		assert_float(car.global_position.y).override_failure_message("%s origin at %.2f m" % [id, car.global_position.y]).is_between(-0.12, 0.08)
		assert_float(car.global_basis.y.y).override_failure_message("%s not upright" % id).is_greater(0.99)
		assert_float(car.mass).is_equal(float(e["mass_kg"]))
		assert_float(float(car.get("top_speed_kph"))).is_equal(float(e["top_speed_kph"]))
		var touching := 0
		for w in car.get_children():
			if w is VehicleWheel3D and (w as VehicleWheel3D).is_in_contact():
				touching += 1
		assert_int(touching).override_failure_message("%s has %d wheels down" % [id, touching]).is_equal(4)
		assert_float(float(car.get("length_m"))).is_equal(float(e["dims"]["length_m"]))


func _traffic() -> TrafficManager:
	var nodes := [
		{"id": "a", "position": [0.0, 0.0, 0.0], "ground_y": 0, "junction_type": "junction"},
		{"id": "b", "position": [300.0, 0.0, 0.0], "ground_y": 0, "junction_type": "junction"},
	]
	var edges := [{"id": "w1.0", "from": "a", "to": "b", "polyline": [[0.0, 0.0, 0.0], [300.0, 0.0, 0.0]], "class": "secondary",
		"lanes_forward": 1, "lanes_backward": 0, "oneway": true, "speed_kph": 50, "width_m": 7.0, "layer": 0, "bridge": false,
		"tunnel": false, "name": "t", "osm_way_id": 1, "defaulted_fields": [], "access": null, "length_m": 300.0, "bus": "", "bus_lane": -1}]
	var graph := RoadGraph.from_dict({"meta": {}, "nodes": nodes, "edges": edges, "pedestrian_ways": [], "bus_stops": []})
	var m: TrafficManager = auto_free(TrafficManager.new())
	add_child(m)
	m.setup(LaneGraph.build(graph, JunctionBuilder.build_all(graph)))
	m.enabled = false
	return m


func _agent(m: TrafficManager, id: String, d: float, color: Color) -> TrafficAgent:
	var a := TrafficAgent.new()
	a.vehicle_id = id
	a.kind = TrafficManager.Kind.BUS if id == "bus" else TrafficManager.Kind.CAR
	a.color = color
	a.path_id = 0
	a.distance = d
	a.transform = Transform3D(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP), Vector3(d, 0, 0))
	a.anchor_dist = 0.0
	m.agents.append(a)
	return a


func test_taking_a_traffic_van_or_bus_keeps_its_class_and_colour() -> void:
	_floor()
	var m := _traffic()
	m.anchors = PackedVector3Array([Vector3(20, 0, 0)])
	var van := _agent(m, "van", 20.0, Color(0.15, 0.3, 0.6))
	var bus := _agent(m, "bus", 60.0, Color(0.82, 0.12, 0.12))
	m._assign_bodies()
	var taken := m.take_car(van.body)
	auto_free(taken)
	assert_str(str(taken.get("vehicle_id"))).is_equal("van")
	assert_object(taken.get("body_color")).is_equal(Color(0.15, 0.3, 0.6))
	assert_float(taken.mass).is_equal(float(VehicleCatalogue.entry("van")["mass_kg"]))
	var taken_bus := m.take_car(bus.body)
	auto_free(taken_bus)
	assert_str(str(taken_bus.get("vehicle_id"))).is_equal("bus")  # a stolen bus stays a bus


func test_host_release_hands_over_the_vehicle_buses_included() -> void:
	var m := _traffic()
	_agent(m, "bus", 40.0, Color(0.82, 0.12, 0.12))
	var got := m.release_near(Vector3(40, 0, 0))
	assert_str(str(got.get("vehicle", ""))).is_equal("bus")
	assert_int(m.agents.size()).is_equal(0)


func test_remote_replica_builds_the_vehicle_it_is_told() -> void:
	var r: RemotePlayer = auto_free(RemotePlayer.new())
	add_child(r)
	r.setup(2, Color.WHITE)
	assert_str(r.vehicle_id()).is_equal(VehicleCatalogue.default_player)
	r.set_vehicle("box_truck", Color(0.9, 0.9, 0.9))
	assert_str(r.vehicle_id()).is_equal("box_truck")
	var shape := (r._car_shape.shape as BoxShape3D)
	assert_float(shape.size.z).is_equal_approx(float(VehicleCatalogue.entry("box_truck")["dims"]["length_m"]), 0.01)


## Seconds from rest to 60 km/h at full throttle, then metres from 60 km/h to a stop braking,
## for each car, all driven at once on parallel lines (one after another took three times as
## long). Each car runs the same steps as alone: settle 1 s, full throttle to 60 km/h, brake.
func _accel_and_brake(ids: Array[String], at: Array[Vector3]) -> Array[Vector2]:
	var cars: Array[VehicleBody3D] = []
	for i in range(ids.size()):
		var car := _car(ids[i], at[i])
		car.global_transform = Transform3D(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP), at[i])
		cars.append(car)
	for i in range(60):
		await get_tree().physics_frame  # settle on the wheels
	var times: Array[float] = []
	var starts: Array[Vector3] = []
	var braking: Array[int] = []  # frames braked; -1 while still accelerating
	var done: Array[bool] = []
	var ends: Array[Vector3] = []  # where each car stopped: later frames would let it roll on
	for car in cars:
		times.append(0.0)
		starts.append(Vector3.ZERO)
		braking.append(-1)
		done.append(false)
		ends.append(Vector3.ZERO)
	while done.has(false):
		for i in range(cars.size()):
			var car := cars[i]
			if done[i]:
				continue
			if braking[i] < 0:
				if float(car.call("forward_speed")) * 3.6 < 60.0 and times[i] < 30.0:
					car.set("override_throttle", 1.0)
					continue
				starts[i] = car.global_position
				braking[i] = 0
			if float(car.call("forward_speed")) > 0.3 and braking[i] < 60 * 30:
				car.set("override_throttle", 0.0)
				car.set("override_brake", 1.0)
			else:
				done[i] = true
				ends[i] = car.global_position
		await get_tree().physics_frame
		for i in range(cars.size()):
			if done[i]:
				continue
			if braking[i] < 0:
				times[i] += 1.0 / 60.0
			else:
				braking[i] += 1
	var out: Array[Vector2] = []
	for i in range(cars.size()):
		out.append(Vector2(times[i], ends[i].distance_to(starts[i])))
	return out


func test_hatchback_suv_and_box_truck_handle_differently() -> void:
	_floor()
	var ids: Array[String] = ["hatchback", "suv", "box_truck"]
	var at: Array[Vector3] = [Vector3(-80, 0.1, -60), Vector3(-80, 0.1, 0), Vector3(-80, 0.1, 60)]
	var r := await _accel_and_brake(ids, at)
	var hatch := r[0]
	var suv := r[1]
	var truck := r[2]
	print("handling: 0-60 km/h s, 60-0 m: hatchback %.1f s %.1f m, suv %.1f s %.1f m, box truck %.1f s %.1f m" % [hatch.x, hatch.y, suv.x, suv.y, truck.x, truck.y])
	assert_float(truck.x).is_greater(hatch.x * 1.3)  # the truck is slow off the line
	assert_float(truck.y).is_greater(hatch.y)  # and takes longer to stop
	assert_float(suv.x).is_not_equal(hatch.x)


## Holds `kph` then turns at full lock for 3 s on flat ground, every car at once on its own
## patch of floor. Returns each car's least upright moment (1 = flat, below 0.5 = on its side
## or worse). Each car runs the same steps as alone: settle 1 s, throttle to `kph`, then 3 s of
## full lock at 0.6 throttle.
func _hard_turn(ids: Array[String], at: Array[Vector3], kph: float) -> Array[float]:
	var cars: Array[VehicleBody3D] = []
	for i in range(ids.size()):
		var car := _car(ids[i], at[i])
		car.global_transform = Transform3D(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP), at[i])
		cars.append(car)
	for i in range(60):
		await get_tree().physics_frame
	var worst: Array[float] = []
	var guard: Array[int] = []
	var turned: Array[int] = []  # frames at full lock; -1 while getting up to speed
	for car in cars:
		worst.append(1.0)
		guard.append(0)
		turned.append(-1)
	while turned.any(func(n: int) -> bool: return n < 180):
		for i in range(cars.size()):
			var car := cars[i]
			if turned[i] < 0 and (float(car.call("forward_speed")) * 3.6 >= kph or guard[i] >= 60 * 20):
				turned[i] = 0
			if turned[i] < 0:
				car.set("override_throttle", 1.0)
			elif turned[i] < 180:
				car.set("override_throttle", 0.6)
				car.set("override_steer", 1.0)
		await get_tree().physics_frame
		for i in range(cars.size()):
			if turned[i] < 0:
				guard[i] += 1
			elif turned[i] < 180:
				worst[i] = minf(worst[i], cars[i].global_basis.y.y)
				turned[i] += 1
	return worst


func test_cars_take_a_full_lock_turn_at_60_without_rolling() -> void:
	_floor(Vector3(200, 1, 500))  # 90 m between cars, so no two turning circles meet
	var ids: Array[String] = ["hatchback", "sedan", "suv", "van", "box_truck"]
	var at: Array[Vector3] = []
	for i in range(ids.size()):
		at.append(Vector3(-60, 0.1, -180.0 + 90.0 * i))
	var worst := await _hard_turn(ids, at, 60.0)
	var report := ""
	var worst_all := 1.0
	for i in range(ids.size()):
		report += " %s %.2f" % [ids[i], worst[i]]
		worst_all = minf(worst_all, worst[i])
	print("hard turn, least upright:" + report)
	assert_float(worst_all).override_failure_message("rolled:" + report).is_greater(0.8)


## The human, 2026-12-10: the player's wheels were light grey (the dark body material takes its
## colour from vertex colours, which a CylinderMesh has none of); traffic's are black.
func test_the_players_wheels_are_black_tyres() -> void:
	var car := _car("sedan")
	for name: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var mesh := (car.get_node(name).get_child(0) as MeshInstance3D).mesh as CylinderMesh
		var mat := mesh.material as StandardMaterial3D
		assert_bool(mat.vertex_color_use_as_albedo).is_false()
		assert_float(mat.albedo_color.v).override_failure_message("%s tyre is not dark" % name).is_less(0.2)


## add-car-doors-and-pull-outs 2.2: the player gets in and out through the door. In: the door opens,
## the body steps in and sits, the door shuts, then they are driving. Out: released at once, the
## move plays from the seat to beside the door, and the door shuts behind them.
func test_the_player_gets_in_and_out_through_the_door() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor.add_child(shape)
	add_child(floor)
	floor.position = Vector3(0, -0.5, 0)
	var car := _car("sedan", Vector3(0, 0.5, 0))
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(-2.0, 0.05, 0.0)
	for k in range(20):
		await get_tree().physics_frame
	var door: CarDoor = car.call("door", -1.0)
	assert_bool(player.begin_enter(car)).is_true()
	assert_bool(player.in_car_move()).is_true()
	assert_bool(player.is_driving()).is_false()
	var opened := false
	for k in range(90):
		await get_tree().physics_frame
		opened = opened or door.is_open()
		if player.is_driving():
			break
	assert_bool(opened).override_failure_message("the door never opened").is_true()
	assert_bool(player.is_driving()).override_failure_message("still not driving after the move").is_true()
	for k in range(30):
		await get_tree().physics_frame
	assert_bool(door.is_open()).override_failure_message("the door stayed open").is_false()
	# Out through the door.
	assert_bool(player.try_exit_vehicle(true)).is_true()
	assert_bool(player.is_driving()).is_false()
	assert_bool(player.in_car_move()).is_true()
	var opened_out := false
	for k in range(90):
		await get_tree().physics_frame
		opened_out = opened_out or door.is_open()
		if not player.in_car_move():
			break
	assert_bool(opened_out).override_failure_message("the door stayed shut on the way out").is_true()
	assert_bool(player.in_car_move()).is_false()
	var expected := car.global_position - car.global_basis.x * player.config.exit_side_offset_m
	assert_float(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(expected.x, expected.z))).is_less(0.3)
	for k in range(30):
		await get_tree().physics_frame
	assert_bool(door.is_open()).is_false()


## Issue #324: getting out of a car parked across a slope left the player (and so the camera)
## tilted. The door move's first frame was applied before the move knew to turn the mesh, so it
## turned the player itself to the car's tilted basis, and nothing levelled it again.
func test_getting_in_and_out_on_a_slope_leaves_the_player_upright() -> void:
	_floor(Vector3(60, 1, 60))
	var car := _car("sedan", Vector3(0, 0.6, 0))
	car.freeze = true  # held at a lean, as parked across a steep camber
	car.global_basis = Basis(Vector3.FORWARD, deg_to_rad(10.0))
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(-2.0, 0.05, 0.0)
	for k in range(20):
		await get_tree().physics_frame
	assert_bool(player.begin_enter(car)).is_true()
	assert_float(player.global_basis.y.angle_to(Vector3.UP)).override_failure_message("tilted as the move starts").is_less(0.01)
	for k in range(120):
		await get_tree().physics_frame
		if player.is_driving():
			break
	assert_bool(player.is_driving()).is_true()
	assert_bool(player.try_exit_vehicle(true)).is_true()
	for k in range(120):
		await get_tree().physics_frame
		if not player.in_car_move():
			break
	assert_bool(player.in_car_move()).is_false()
	var tilt := player.global_basis.y.angle_to(Vector3.UP)
	assert_float(tilt).override_failure_message("out of the car, the player is tilted %.1f degrees" % rad_to_deg(tilt)).is_less(0.01)


## Rammed onto its passenger side, then out (Deck, 2026-12-11: "my car went sideways (on its
## passenger door), and I got out sideways ... and fell through the world"). The car's left then
## points straight up, which put the exit under the car; now the player climbs out on the roof's
## side, without the door move, upright and on the ground.
func test_getting_out_of_a_car_on_its_side_lands_beside_it() -> void:
	_floor(Vector3(60, 1, 60))
	var car := _car("sedan", Vector3(0, 0.95, 0))
	car.freeze = true
	car.global_basis = Basis(Vector3.BACK, -PI * 0.5)  # its right side (the passenger's) down
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(-4.0, 0.05, 0.0)
	for k in range(10):
		await get_tree().physics_frame
	player.enter_vehicle(car)
	assert_bool(player.is_driving()).is_true()
	assert_bool(player.try_exit_vehicle(true)).is_true()
	assert_bool(player.in_car_move()).override_failure_message("no door move out of a car on its side").is_false()
	var out := Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(car.global_position.x, car.global_position.z))
	assert_float(out).override_failure_message("out only %.2f m from the car's middle" % out).is_greater(1.4)
	assert_float(player.global_position.x).override_failure_message("out on the roof's side (+X)").is_greater(1.0)
	for k in range(40):
		await get_tree().physics_frame
	assert_float(player.global_position.y).override_failure_message("fell to %.2f m" % player.global_position.y).is_greater(-0.3)
	assert_float(player.global_basis.y.angle_to(Vector3.UP)).is_less(0.01)


func test_the_exit_side_is_level_and_falls_back_to_the_roof() -> void:
	assert_vector(Player.exit_direction(Basis())).is_equal_approx(Vector3.LEFT, Vector3.ONE * 0.001)
	var leaning := Basis(Vector3.FORWARD, deg_to_rad(20.0))
	assert_float(Player.exit_direction(leaning).y).is_equal(0.0)
	assert_vector(Player.exit_direction(Basis(Vector3.BACK, -PI * 0.5))).is_equal_approx(Vector3.RIGHT, Vector3.ONE * 0.001)
	assert_bool(Player.upright_for_door(Basis())).is_true()
	assert_bool(Player.upright_for_door(Basis(Vector3.BACK, -PI * 0.5))).is_false()


## Whatever tilted the player, any respawn or exit (they all reset the facing) stands them upright
## and keeps their heading.
func test_a_respawn_stands_a_tilted_player_upright() -> void:
	_floor(Vector3(20, 1, 20))
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_basis = Basis(Vector3.UP, 0.7) * Basis(Vector3.FORWARD, deg_to_rad(80.0))
	var heading := player.global_rotation.y
	player.reset_facing()
	assert_float(player.global_basis.y.angle_to(Vector3.UP)).is_less(0.001)
	assert_float(player.global_rotation.y).is_equal_approx(heading, 0.001)


func _wall(x: float) -> void:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 4.0, 12.0)
	cs.shape = box
	wall.add_child(cs)
	add_child(wall)
	wall.global_position = Vector3(x, 2.0, 0.0)


## #360: parked hard against a building on the driver's side, the player got out through its
## wall (the spot beside the door was inside the building). Now they get out the other side,
## through the passenger's door with the same move (the Deck, 2026-12-28: no move that way).
func test_a_wall_on_the_drivers_side_sends_the_player_out_the_other_side() -> void:
	_floor(Vector3(60, 1, 60))
	_wall(-1.3)
	var car := _car("sedan", Vector3(0, 0.6, 0))
	car.freeze = true
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(4.0, 0.05, 0.0)
	for k in range(10):
		await get_tree().physics_frame
	player.enter_vehicle(car)
	var spot := player.exit_spot(car)
	assert_bool(spot.is_empty()).is_false()
	assert_bool(spot["driver_side"]).is_false()
	assert_bool(player.try_exit_vehicle(true)).is_true()
	assert_bool(player.in_car_move()).override_failure_message("no move out the passenger side").is_true()
	var passenger: CarDoor = car.call("door", 1.0)
	var driver: CarDoor = car.call("door", -1.0)
	var opened := false
	for k in range(120):
		await get_tree().physics_frame
		opened = opened or passenger.is_open()
		assert_bool(driver.is_open()).override_failure_message("the driver's door opened into the wall").is_false()
		if not player.in_car_move():
			break
	assert_bool(opened).override_failure_message("the passenger's door never opened").is_true()
	assert_bool(player.in_car_move()).is_false()
	assert_float(player.global_position.x).override_failure_message("out at x %.2f, beyond the wall at -1.3" % player.global_position.x).is_greater(1.0)


## Walled in on both sides (or a wall too close to stand by): the player stays in the car.
func test_walls_on_both_sides_keep_the_player_in_the_car() -> void:
	_floor(Vector3(60, 1, 60))
	_wall(-1.3)
	_wall(1.3)
	var car := _car("sedan", Vector3(0, 0.6, 0))
	car.freeze = true
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(0.0, 0.05, 6.0)
	for k in range(10):
		await get_tree().physics_frame
	player.enter_vehicle(car)
	assert_bool(player.exit_spot(car).is_empty()).is_true()
	assert_bool(player.try_exit_vehicle(true)).is_false()
	assert_bool(player.is_driving()).is_true()


## Taking a traffic car goes in through the driver's door, like a parked car (the Deck,
## 2026-12-28: taken cars were entered at once, with no move).
func test_taking_a_traffic_car_plays_the_door_move() -> void:
	_floor()
	var m := _traffic()
	m.anchors = PackedVector3Array([Vector3(20, 0, 0)])
	var a := _agent(m, "sedan", 20.0, Color(0.2, 0.4, 0.7))
	m._assign_bodies()
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(20.0, 0.05, -2.5)
	for k in range(5):
		await get_tree().physics_frame
	var bed: Node3D = auto_free(preload("res://scenes/play_testbed.gd").new())
	bed.set("_traffic", m)
	bed.set("_player", player)
	bed.call("_on_take_vehicle_requested", a.body)
	assert_bool(player.in_car_move()).override_failure_message("a taken traffic car is entered without the door move").is_true()
	for k in range(120):
		if player.is_driving():
			break
		await get_tree().physics_frame
	assert_bool(player.is_driving()).is_true()
	if player.vehicle != null:
		auto_free(player.vehicle)


## CodeRabbit on #474: a respawn (an arrest) during the move in must not let the move carry
## the player back into the car. Aborting leaves them on foot where they were put, solid.
func test_an_aborted_move_leaves_the_player_on_foot_where_placed() -> void:
	_floor(Vector3(60, 1, 60))
	var car := _car("sedan", Vector3(0, 0.5, 0))
	var player: Player = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3(-2.0, 0.05, 0.0)
	for k in range(20):
		await get_tree().physics_frame
	assert_bool(player.begin_enter(car)).is_true()
	for k in range(10):
		await get_tree().physics_frame
	player.abort_car_move()
	player.global_position = Vector3(20.0, 0.05, 20.0)
	for k in range(90):
		await get_tree().physics_frame
	assert_bool(player.in_car_move()).is_false()
	assert_bool(player.is_driving()).override_failure_message("the move carried the player back into the car").is_false()
	assert_float(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(20, 20))).is_less(1.0)
	var door: CarDoor = car.call("door", -1.0)
	assert_bool(door.is_open()).override_failure_message("the door was left open").is_false()
