extends GdUnitTestSuite
## add-car-doors-and-pull-outs 2.1: getting in and out, pulling out and being pulled out, as poses
## built in code and played by CarMove: their timing, their door events, the cancel point, the
## body ending where it should, and a seated driver's head under every car's roof.

const IDS := ["sedan", "taxi", "police", "hatchback", "coupe", "suv", "pickup", "van", "ambulance", "box_truck"]


func _rig(height: float = 1.0) -> CharacterRig:
	var rig: CharacterRig = auto_free(CharacterRig.new())
	rig.profile = {"height": height}
	add_child(rig)
	return rig


func _hips(rig: CharacterRig) -> float:
	return rig.skeleton.get_bone_rest(CharacterMesh.bone_index("hips")).origin.y


func _parts(id: String) -> Dictionary:
	var e := VehicleCatalogue.entry(id)
	return CarDoors.split(e, VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false), "moves:%s" % id)


func test_each_move_takes_its_time() -> void:
	assert_float(CarMoves.duration(CarMoves.GET_IN)).is_equal_approx(1.0, 0.001)
	assert_float(CarMoves.duration(CarMoves.GET_OUT)).is_equal_approx(0.9, 0.001)
	assert_float(CarMoves.duration(CarMoves.PULL_OUT)).is_equal_approx(1.5, 0.001)
	assert_float(CarMoves.duration(CarMoves.PULLED_OUT)).is_equal_approx(1.5, 0.001)


func test_getting_in_opens_the_door_then_shuts_it_and_ends_in_the_seat() -> void:
	var parts := _parts("sedan")
	var car: Node3D = auto_free(Node3D.new())
	add_child(car)
	car.global_position = Vector3(5, 0, 2)
	var body: Node3D = auto_free(Node3D.new())
	add_child(body)
	var rig := _rig()
	var move := CarMove.new(CarMoves.GET_IN, body, rig, car, parts["left_box"], parts["driver_seat"], _hips(rig))
	var events: Array = []
	move.event.connect(func(n: String) -> void: events.append([n, move.t]))
	assert_vector(car.to_local(body.global_position)).is_equal_approx(CarMoves.places(parts["left_box"], parts["driver_seat"], _hips(rig))["outside"]["at"], Vector3.ONE * 0.01)
	while move.step(1.0 / 60.0):
		pass
	assert_int(events.size()).is_equal(2)
	assert_str(str(events[0][0])).is_equal("open_door")
	assert_float(float(events[0][1])).is_between(0.19, 0.22)
	assert_str(str(events[1][0])).is_equal("close_door")
	var seat: Vector3 = parts["driver_seat"]
	var at := car.to_local(body.global_position)
	assert_vector(at).is_equal_approx(Vector3(seat.x, seat.y - _hips(rig), seat.z), Vector3.ONE * 0.01)
	assert_float(rig.override_weight).is_equal(1.0)  # seated


func test_a_pull_out_can_be_called_off_only_before_the_grab() -> void:
	var parts := _parts("sedan")
	var rig := _rig()
	var early := CarMove.new(CarMoves.PULL_OUT, null, rig, null, parts["left_box"], parts["driver_seat"], _hips(rig))
	early.step(0.5)
	assert_bool(early.cancel()).is_true()
	assert_bool(early.step(0.1)).is_false()
	var late := CarMove.new(CarMoves.PULL_OUT, null, rig, null, parts["left_box"], parts["driver_seat"], _hips(rig))
	late.step(0.8)
	assert_bool(late.cancel()).is_false()
	assert_bool(late.step(0.1)).is_true()


func test_a_seated_driver_fits_under_every_roof() -> void:
	for id: String in IDS:
		var parts := _parts(id)
		var cabin: AABB = parts["cabin"]
		var seat: Vector3 = parts["driver_seat"]
		var rig := _rig(CharacterProfile.HEIGHT_MAX)  # the tallest driver
		rig.bone_override = CarMoves.seated()
		rig.override_weight = 1.0
		rig.repose()
		# The top of the head: the model's own height above the head's pivot (standing), carried
		# on the head's pivot as it sits.
		var head_i := CharacterMesh.bone_index("head")
		var rest_head := rig.skeleton.get_bone_global_rest(head_i).origin.y
		var above := rig.mesh_instance.get_aabb().end.y - rest_head
		var head := rig.skeleton.get_bone_global_pose(head_i).origin
		var head_top := seat.y - _hips(rig) + head.y + above
		assert_float(head_top).override_failure_message("%s: a seated head reaches %.2f, the roof is at %.2f" % [id, head_top, cabin.end.y]).is_less(cabin.end.y)
		assert_float(seat.y).override_failure_message("%s: the hips sit below the cabin floor" % id).is_greater(cabin.position.y)
