extends GdUnitTestSuite
## A car that falls out of the world goes back on the road facing along it, the way it was going.

const BED := preload("res://scenes/play_testbed.gd")


func _hit(a: Vector3, b: Vector3) -> Dictionary:
	var e := RoadGraph.RoadEdge.new()
	e.polyline = PackedVector3Array([a, b])
	return {"edge": e, "segment": 0, "point": (a + b) * 0.5}


func _forward(yaw: float) -> Vector3:
	return -Basis(Vector3.UP, yaw).z


func test_a_fallen_car_faces_along_the_road_the_way_it_was_heading() -> void:
	var east := Basis(Vector3.UP, -PI / 2.0)  # facing +x
	var f := _forward(BED.fallen_car_yaw(_hit(Vector3(50, 0, 0), Vector3(-50, 0, 5)), east))
	assert_float(f.x).is_greater(0.99)  # the road was drawn westward; the car keeps going east
	f = _forward(BED.fallen_car_yaw(_hit(Vector3(0, 0, 0), Vector3(0, 0, -50)), Basis.IDENTITY))
	assert_float(f.z).is_less(-0.99)


func test_a_fallen_car_with_no_road_keeps_its_heading() -> void:
	var b := Basis(Vector3.UP, 1.0)
	assert_float(BED.fallen_car_yaw({}, b)).is_equal_approx(1.0, 0.0001)
