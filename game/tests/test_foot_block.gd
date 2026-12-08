extends GdUnitTestSuite
## fix-foot-through-walls: a scripted walker's step stops short of a wall, slides along it
## when it meets it at an angle, and is never stopped by the ground, a kerb or a ramp.

const R := 0.32


func _box(holder: Node3D, at: Vector3, size: Vector3, basis := Basis.IDENTITY) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	holder.add_child(body)
	body.global_transform = Transform3D(basis, at)
	return body


func _world() -> Node3D:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	_box(holder, Vector3(0, -0.5, 0), Vector3(100, 1, 100))  # the ground
	return holder


func _space(holder: Node3D) -> PhysicsDirectSpaceState3D:
	return holder.get_world_3d().direct_space_state


func test_a_step_into_a_wall_stops_a_body_width_short() -> void:
	var w := _world()
	_box(w, Vector3(2, 2, 0), Vector3(0.4, 4, 10))  # face at x = 1.8
	await get_tree().physics_frame
	var step := FootBlock.clip(_space(w), Vector3(1.0, 0, 0), Vector3(1.0, 0, 0), R)
	assert_float(1.0 + step.x).is_equal_approx(1.8 - R, 0.01)
	assert_float(FootBlock.clip(_space(w), Vector3(1.8 - R, 0, 0), Vector3(0.1, 0, 0), R).length()).is_less(0.001)


func test_a_step_at_an_angle_slides_along_the_wall() -> void:
	var w := _world()
	_box(w, Vector3(2, 2, 0), Vector3(0.4, 4, 10))
	await get_tree().physics_frame
	var at := Vector3(1.8 - R, 0, 0)  # touching
	var step := FootBlock.clip(_space(w), at, Vector3(0.3, 0, 0.3), R)
	assert_float(step.x).is_less_equal(0.001)
	assert_float(step.z).is_equal_approx(0.3, 0.01)


func test_ground_kerbs_and_ramps_never_block() -> void:
	var w := _world()
	_box(w, Vector3(2, 0.075, 0), Vector3(1, 0.15, 4))  # a kerb
	_box(w, Vector3(0, 0, 4), Vector3(4, 0.2, 6), Basis(Vector3.RIGHT, deg_to_rad(-15)))  # a ramp rising ahead
	await get_tree().physics_frame
	assert_vector(FootBlock.clip(_space(w), Vector3(1, 0, 0), Vector3(1, 0, 0), R)).is_equal_approx(Vector3(1, 0, 0), Vector3.ONE * 0.001)
	assert_vector(FootBlock.clip(_space(w), Vector3(0, 0, 1), Vector3(0, 0, 1), R)).is_equal_approx(Vector3(0, 0, 1), Vector3.ONE * 0.001)


func test_a_walker_stuck_inside_a_block_may_walk_out() -> void:
	var w := _world()
	_box(w, Vector3(0, 1.5, 0), Vector3(3, 3, 3))
	await get_tree().physics_frame
	assert_float(FootBlock.clip(_space(w), Vector3.ZERO, Vector3(0.1, 0, 0), R).x).is_equal_approx(0.1, 0.001)
