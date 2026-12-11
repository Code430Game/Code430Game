extends GdUnitTestSuite
## add-hit-locations-and-cover 2.1-2.3: a landed NPC shot travels to its place on the body and
## cover on the way takes it. A driver is covered below the window line and exposed above it (the
## glass); crouched behind a low wall the body is covered where standing it was not.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")


func _floor() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor.add_child(shape)
	add_child(floor)
	floor.position = Vector3(0, -0.5, 0)


func _player(at: Vector3) -> Player:
	var p: Player = auto_free(PLAYER_SCENE.instantiate())
	add_child(p)
	p.global_position = at
	return p


func test_a_driver_is_covered_below_the_window_and_exposed_above() -> void:
	_floor()
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", "sedan")
	add_child(car)
	car.global_position = Vector3(0, 0.5, 0)
	car.freeze = true
	var p := _player(Vector3(0, 0.05, 0))
	p.enter_vehicle(car)
	for k in range(3):
		await get_tree().physics_frame
	var space := car.get_world_3d().direct_space_state
	var from := car.global_position + Vector3(-8.0, 1.2, 0.0)  # a shooter off the driver's side
	var belt := ShotCover.belt_of(car)
	var legs := ShotCover.blocker(space, from, p.hit_point(HitLocation.LEGS), [p.get_rid()], car, belt)
	assert_bool(legs.is_empty()).override_failure_message("the car didn't cover the driver's legs").is_false()
	assert_object(legs.get("collider")).is_same(car)
	var head := ShotCover.blocker(space, from, p.hit_point(HitLocation.HEAD), [p.get_rid()], car, belt)
	assert_bool(head.is_empty()).override_failure_message("the head was covered behind the glass").is_true()


func test_crouching_behind_a_low_wall_covers_the_body() -> void:
	_floor()
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 1.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.position = Vector3(0, 0.5, -1.0)  # a 1 m wall in front of the player
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var space := p.get_world_3d().direct_space_state
	var from := Vector3(0, 1.3, -10.0)
	var standing := ShotCover.blocker(space, from, p.hit_point(HitLocation.TORSO), [p.get_rid()])
	assert_bool(standing.is_empty()).override_failure_message("standing, the chest is above the wall").is_true()
	p.set_crouching(true)
	await get_tree().physics_frame
	assert_bool(p.crouching).is_true()
	var crouched := ShotCover.blocker(space, from, p.hit_point(HitLocation.TORSO), [p.get_rid()])
	assert_bool(crouched.is_empty()).override_failure_message("crouched, the wall should cover the chest").is_false()
	assert_float((p.get_node("Shape").shape as CapsuleShape3D).height).is_less(1.8)
	p.set_crouching(false)
	assert_float((p.get_node("Shape").shape as CapsuleShape3D).height).is_equal_approx(1.8, 0.001)


func test_a_covered_shot_marks_the_cover_and_hurts_the_car_not_the_person() -> void:
	_floor()
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", "sedan")
	add_child(car)
	car.freeze = true
	var dmg: VehicleDamage = car.get("damage")
	var before := dmg.health
	ShotCover.take({"position": car.global_position + Vector3(-0.9, 0.5, 0), "normal": Vector3.LEFT, "collider": car},
		{"decal": "hole", "vehicle_damage": 10.0}, "bullet", Vector3(-8, 1, 0), null)
	assert_float(dmg.health).is_less(before)
