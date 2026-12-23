extends GdUnitTestSuite
## Physics interpolation (fix/startup-freezes): cars, the helicopter, the player and pedestrians
## are drawn smoothly between physics steps, and the chase camera follows that smoothed pose.
## Without it, frames that held two physics steps or none made everything "run, catch, run" at
## any frame rate. Only the moving bodies opt in: props placed by script flashed when the whole
## world was interpolated.


func test_physics_interpolation_is_on_in_the_project() -> void:
	assert_bool(bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))).is_true()


func test_the_moving_bodies_opt_in_under_a_world_that_does_not() -> void:
	var world := Node3D.new()
	world.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(world)
	for path in ["res://actors/vehicles/placeholder_car.tscn", "res://world/pedestrians/pedestrian_body.tscn"]:
		var body: Node = (load(path) as PackedScene).instantiate()
		world.add_child(body)
		assert_bool(body.is_physics_interpolated()).override_failure_message(path + " isn't interpolated").is_true()
	var prop := Node3D.new()
	world.add_child(prop)
	assert_bool(prop.is_physics_interpolated()).override_failure_message("a placed prop is interpolated").is_false()
	world.queue_free()


func test_the_chase_camera_is_not_interpolated_itself() -> void:
	var cam := ChaseCamera.new()
	add_child(cam)
	assert_int(cam.physics_interpolation_mode).is_equal(Node.PHYSICS_INTERPOLATION_MODE_OFF)
	cam.queue_free()
