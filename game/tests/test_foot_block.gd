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


func test_a_short_step_at_an_angle_keeps_the_body_clear_of_the_wall() -> void:
	var w := _world()
	_box(w, Vector3(2, 2, 0), Vector3(0.4, 4, 10))  # face at x = 1.8
	await get_tree().physics_frame
	var at := Vector3(1.8 - R, 0, 0)
	var step := FootBlock.clip(_space(w), at, Vector3(0.04, 0, 0.04), R)
	assert_float(at.x + step.x).override_failure_message("the body's edge went into the wall").is_less_equal(1.8 - R + 0.001)
	assert_float(step.z).is_greater(0.03)


## A building's collision is a two-sided mesh: its walls block a walker coming from outside.
func test_a_two_sided_building_blocks_a_walker_from_outside() -> void:
	var w := _world()
	var faces := PackedVector3Array()
	var c := [Vector3(-2, 0, -2), Vector3(2, 0, -2), Vector3(2, 0, 2), Vector3(-2, 0, 2)]
	for k in range(4):
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 4]
		var up := Vector3.UP * 4.0
		# Wound so the front faces outward, as the building meshes are.
		faces.append_array([a, a + up, b, b, a + up, b + up])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	w.add_child(body)
	await get_tree().physics_frame
	var outside := FootBlock.clip(_space(w), Vector3(3, 0, 0), Vector3(-0.5, 0, 0), R)
	assert_float(3.0 + outside.x).override_failure_message("walked into the building").is_greater_equal(2.0 + R - 0.001)
