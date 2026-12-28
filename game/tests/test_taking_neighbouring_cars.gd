extends GdUnitTestSuite
# ci: fast clock
## #424: taking parked cars one after another in neighbouring stalls (a play log took stalls
## #10, #9 and #11 of one lot within 30 s). Each new car must sit on the ground, nothing may be
## thrown, and no parked car may still be drawn where a drivable one stands.


func _lot() -> ParkingLotBuilder.Lot:
	var d := {"id": "w1.0", "kind": "surface", "stall_dir": [1, 0], "ground_y": 0.0, "aisles": [], "entrances": [], "osm_id": 1,
		"rings": [[[0, 0], [120, 0], [120, 20], [0, 20]]]}
	return ParkingLotBuilder.lot_from_dict(d, null)


func _floor() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	cs.position.y = -0.5
	floor.add_child(cs)
	add_child(floor)


func _settle(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame


func test_taking_three_neighbours_in_a_row_leaves_three_cars_on_the_ground() -> void:
	_floor()
	var lot := _lot()
	var p: ParkedCars = auto_free(ParkedCars.new())
	p.hour = 12.0
	add_child(p)
	p.setup([lot])
	p.occupancy_override = 1.0
	p.fill()
	# Three neighbouring stalls in one row, the middle one first (like #10, #9, #11).
	var row: Array[ParkedCars.Parked] = []
	for c in p.cars:
		if c.stall.index in [lot.stalls[4].index, lot.stalls[5].index, lot.stalls[6].index]:
			row.append(c)
	assert_int(row.size()).is_equal(3)
	var mid := lot.stalls[5].centre
	p.anchors = PackedVector3Array([Vector3(mid.x, 0, mid.y)])
	var taken: Array[VehicleBody3D] = []
	var stalls: Array[Vector3] = []
	var fastest := 0.0  # the fastest anything moved: nothing here is driven, so nothing should
	for c in [row[1], row[0], row[2]]:
		await _settle(2)
		p._update_bodies()
		assert_object(c.body).override_failure_message("stall %d has no body to take" % c.stall.index).is_not_null()
		var car := p.take(c.body)
		auto_free(car)
		taken.append(car)
		stalls.append(c.transform().origin)
		for f in range(30):  # half a second: the player gets in, the next car is a step away
			await get_tree().physics_frame
			p._update_bodies()
			for k in taken:
				fastest = maxf(fastest, k.linear_velocity.length())
			for q in p.cars:
				if q.body != null and not q.body.freeze:  # a frozen body's velocity is made up from its last move
					fastest = maxf(fastest, q.body.linear_velocity.length())
	await _settle(60)
	assert_float(fastest).override_failure_message("something was thrown at %.1f m/s" % fastest).is_less(3.0)
	for i in range(taken.size()):
		var car := taken[i]
		var where := car.global_position
		var drift := Vector2(where.x - stalls[i].x, where.z - stalls[i].z).length()
		assert_float(drift).override_failure_message("a taken car ended %.2f m from its stall" % drift).is_less(0.5)
		assert_float(where.y).override_failure_message("a taken car rests %.2f m up (on top of another?)" % where.y).is_less(1.0)
		assert_float(car.linear_velocity.length()).override_failure_message("a taken car is moving at %.1f m/s" % car.linear_velocity.length()).is_less(0.5)
		for c in p.visible_cars():
			var t := c.transform()
			if c.body != null:
				t = c.body.global_transform
			var gap := Vector2(t.origin.x - where.x, t.origin.z - where.z).length()
			assert_float(gap).override_failure_message("a parked car (stall %d) is drawn %.2f m from a taken one" % [c.stall.index, gap]).is_greater(1.5)


func test_a_body_woken_the_step_it_is_placed_starts_at_rest() -> void:
	_floor()
	var lot := _lot()
	var p: ParkedCars = auto_free(ParkedCars.new())
	p.hour = 12.0
	add_child(p)
	p.setup([lot])
	p.occupancy_override = 1.0
	p.fill()
	var s := lot.stalls[5].centre
	p.anchors = PackedVector3Array([Vector3(s.x, 0, s.y)])
	await _settle(1)
	p._update_bodies()  # bodies come up from the pool at -1000 m
	var woken: Array[TrafficCar] = []
	for c in p.cars:
		if c.body != null:
			c.body.wake()  # the same step: a player's car right beside it
			woken.append(c.body)
	assert_int(woken.size()).is_greater(0)
	await _settle(2)
	for b in woken:
		assert_float(b.linear_velocity.length()).override_failure_message("a woken body moves at %.0f m/s" % b.linear_velocity.length()).is_less(1.0)


func test_the_nearer_car_is_entered_not_the_one_just_left() -> void:
	var player: Node3D = auto_free(preload("res://actors/player/player.tscn").instantiate())
	add_child(player)
	player.global_position = Vector3.ZERO
	var left: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())  # the car just got out of
	add_child(left)
	left.global_position = Vector3(-2.0, 0.0, 0.0)
	var parked: Node3D = auto_free(Node3D.new())  # a parked car's body one step away, the other side
	add_child(parked)
	parked.global_position = Vector3(1.2, 0.0, 0.0)
	assert_object(player.car_to_enter(left, parked)).is_same(parked)
	parked.global_position = Vector3(3.0, 0.0, 0.0)  # now the car just left is nearer
	assert_object(player.car_to_enter(left, parked)).is_same(left)
	assert_object(player.car_to_enter(left, null)).is_same(left)
	assert_object(player.car_to_enter(null, parked)).is_same(parked)
	assert_object(player.car_to_enter(null, null)).is_null()


func test_a_replacement_is_never_placed_below_the_stall_floor() -> void:
	var lot := _lot()
	var c := ParkedCars.Parked.new()
	c.lot = lot
	c.stall = lot.stalls[0]
	var floor_y := c.ground_y()
	c.moved = Transform3D(Basis(), Vector3(c.stall.centre.x + 3.0, floor_y - 0.1, c.stall.centre.y))  # knocked aside, at rest on its box
	c.moved_set = true
	assert_float(c.take_pose().origin.y).is_equal_approx(floor_y, 0.001)  # not the saved, sunk pose
	assert_float(c.take_pose().origin.x).is_equal_approx(c.stall.centre.x + 3.0, 0.001)  # where it was pushed to
	c.moved.origin.y = floor_y + 0.6  # resting on something higher (a kerb, another car's wreck)
	assert_float(c.take_pose().origin.y).is_equal_approx(floor_y + 0.6, 0.001)
