extends GdUnitTestSuite
## A vehicle that falls out of the world goes back on the road facing along it, the way it was
## going, at rest, with the ground there built; the ground guard skips bodies high in the air.

const BED := preload("res://scenes/play_testbed.gd")
const PACK_ID := "code430.ottawa-centretown"


func _hit(a: Vector3, b: Vector3) -> Dictionary:
	var e := RoadGraph.RoadEdge.new()
	e.polyline = PackedVector3Array([a, b])
	return {"edge": e, "segment": 0, "point": (a + b) * 0.5}


func _forward(yaw: float) -> Vector3:
	return -Basis(Vector3.UP, yaw).z


func test_a_fallen_car_faces_along_an_angled_road_the_way_it_was_heading() -> void:
	var east := Basis(Vector3.UP, -PI / 2.0)  # facing +x
	var road := Vector3(1.0, 0.0, 1.0).normalized()  # 45 degrees off the car's heading
	var f := _forward(BED.fallen_car_yaw(_hit(Vector3.ZERO, road * 50.0), east))
	assert_float(f.dot(road)).is_greater(0.999)
	# The road drawn the other way: the car still goes the way it was heading.
	f = _forward(BED.fallen_car_yaw(_hit(road * 50.0, Vector3.ZERO), east))
	assert_float(f.dot(road)).is_greater(0.999)


func test_a_fallen_car_with_no_road_keeps_its_heading() -> void:
	var b := Basis(Vector3.UP, 1.0)
	assert_float(BED.fallen_car_yaw({}, b)).is_equal_approx(1.0, 0.0001)


func _setup() -> Array:
	var pack := SharedPacks.get_pack(PACK_ID)
	var world: Node3D = auto_free(Node3D.new())
	add_child(world)
	var streamer: ChunkStreamer = auto_free(ChunkStreamer.new())
	streamer.set_process(false)
	add_child(streamer)
	streamer.setup(pack, world)
	return [pack, world, streamer]


func test_a_fallen_car_goes_back_on_the_road_at_rest_on_built_ground() -> void:
	var s := _setup()
	var pack: MapPack = s[0]
	var streamer: ChunkStreamer = s[2]
	var road := pack.spawn_transform().origin
	var hit := pack.graph.nearest_edge(road, 120.0)
	var car: RigidBody3D = auto_free(RigidBody3D.new())
	(s[1] as Node3D).add_child(car)
	car.global_position = road + Vector3(0.0, -60.0, 0.0)
	car.linear_velocity = Vector3(20.0, -30.0, 0.0)
	car.angular_velocity = Vector3(1.0, 2.0, 3.0)
	BED.put_back_fallen_vehicle(car, hit["point"], hit, streamer)
	assert_float(car.global_position.distance_to((hit["point"] as Vector3) + Vector3.UP * 0.5)).is_less(0.01)
	assert_vector(car.linear_velocity).is_equal(Vector3.ZERO)
	assert_vector(car.angular_velocity).is_equal(Vector3.ZERO)
	var c := RoadGeometry.chunk_of(hit["point"])
	assert_int(streamer.tier_of(c)).is_equal(MapPack.Tier.NEAR)
	var node: Node3D = (s[1] as Node3D).get_node("chunk_%d_%d" % [c.x, c.y])
	assert_int(node.get_node("collision").get_child_count()).is_greater(0)
	streamer.flush()


func test_a_fallen_helicopter_is_put_down_at_rest_facing_the_road() -> void:
	var s := _setup()
	var pack: MapPack = s[0]
	var road := pack.spawn_transform().origin
	var hit := pack.graph.nearest_edge(road, 120.0)
	var heli: FlyableHelicopter = auto_free(FlyableHelicopter.new())
	(s[1] as Node3D).add_child(heli)
	heli.global_transform = Transform3D(Basis(Vector3.UP, 2.5), road + Vector3(0.0, -60.0, 0.0))
	heli.heading = 2.5  # in play the body's facing follows its heading
	heli._velocity = Vector3(10.0, -20.0, 0.0)
	heli._yaw_rate = 1.0
	BED.put_back_fallen_vehicle(heli, hit["point"], hit, s[2])
	var want := BED.fallen_car_yaw(hit, Basis(Vector3.UP, 2.5))
	assert_float(heli.heading).is_equal_approx(want, 0.001)
	assert_vector(heli._velocity).is_equal(Vector3.ZERO)
	assert_float(heli._yaw_rate).is_equal(0.0)
	(s[2] as ChunkStreamer).flush()


func test_the_ground_guard_skips_bodies_high_over_the_terrain() -> void:
	var pack := SharedPacks.get_pack(PACK_ID)
	var p := pack.spawn_transform().origin
	var ground := pack.ground_height(p.x, p.z)
	var low := Vector3(p.x, ground + 1.0, p.z)
	var high := Vector3(p.x + 5.0, ground + BED.GROUND_GUARD_MAX_ALTITUDE_M + 10.0, p.z)
	var got := BED.ground_guard_bodies(PackedVector3Array([low, high]), pack)
	assert_array(Array(got)).contains_exactly([low])
