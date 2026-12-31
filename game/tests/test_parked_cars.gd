extends GdUnitTestSuite
## Parked cars: deterministic fill, occupancy by lot type and hour, per-chunk caps, taking a
## car empties its stall, bodies frozen until a vehicle comes close.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const TESTBED_SCRIPT := preload("res://scenes/play_testbed.gd")


func _lot(id: String, origin: Vector2, extra: Dictionary = {}) -> ParkingLotBuilder.Lot:
	var o := origin
	var d := {"id": id, "kind": "surface", "stall_dir": [1, 0], "ground_y": 0.0, "aisles": [], "entrances": [], "osm_id": 1,
		"rings": [[[o.x, o.y], [o.x + 120, o.y], [o.x + 120, o.y + 20], [o.x, o.y + 20]]]}
	d.merge(extra, true)
	return ParkingLotBuilder.lot_from_dict(d, null)


func _parked(lots: Array, hour: float = 12.0) -> ParkedCars:
	var p: ParkedCars = auto_free(ParkedCars.new())
	p.hour = hour
	add_child(p)
	p.setup(lots)
	return p


func _floor() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	cs.position.y = -0.5
	floor.add_child(cs)
	add_child(floor)


func test_the_same_hour_fills_the_same_stalls_with_the_same_cars() -> void:
	var lots := [_lot("w1.0", Vector2(0, 0)), _lot("w2.0", Vector2(0, 40))]
	var a := _parked(lots)
	var b := _parked(lots)
	assert_int(a.cars.size()).is_greater(0)
	assert_int(a.cars.size()).is_equal(b.cars.size())
	for i in range(a.cars.size()):
		assert_str(a.cars[i].key).is_equal(b.cars[i].key)
		assert_str(a.cars[i].vehicle_id).is_equal(b.cars[i].vehicle_id)
		assert_object(a.cars[i].color).is_equal(b.cars[i].color)
	for c in a.cars:
		assert_bool(c.vehicle_id in ["bus", "box_truck"]).is_false()


func test_parked_headlights_never_glow_at_night() -> void:
	var p := _parked([_lot("w1.0", Vector2(0, 0))], 23.0)
	VehicleMesh.light_material().emission_energy_multiplier = 2.0  # what DayNight does after dusk
	assert_bool(p._meshes.is_empty()).is_false()
	for key: String in p._meshes:
		var mesh: Mesh = (p._meshes[key] as MultiMeshInstance3D).multimesh.mesh
		var lamp := mesh.surface_get_material(2) as StandardMaterial3D
		assert_object(lamp).is_not_same(VehicleMesh.light_material())
		assert_bool(lamp.emission_enabled).is_false()
	VehicleMesh.light_material().emission_energy_multiplier = 0.0


func _share(p: ParkedCars, lot: ParkingLotBuilder.Lot) -> float:
	var n := 0
	for c in p.cars:
		if c.lot == lot:
			n += 1
	return float(n) / lot.stalls.size()


func test_downtown_lots_fill_by_day_and_residential_ones_by_night() -> void:
	var paid := _lot("w1.0", Vector2(0, 0), {"fee": "yes"})
	var home := _lot("w2.0", Vector2(0, 40))
	var noon := _parked([paid, home], 12.0)
	var night := _parked([paid, home], 23.0)
	assert_float(_share(noon, paid)).is_greater(_share(noon, home))
	assert_float(_share(night, home)).is_greater(_share(night, paid))
	assert_float(_share(noon, paid)).is_greater(_share(night, paid))


func test_the_cap_keeps_the_nearest_cars_in_a_chunk() -> void:
	var lot := _lot("w1.0", Vector2(0, 0))
	var p := _parked([lot], 12.0)
	p.occupancy_override = 1.0
	p.fill()
	p.per_chunk_cap = 5
	p.anchors = PackedVector3Array([Vector3(0, 0, 0)])
	var shown := p.visible_cars()
	assert_int(shown.size()).is_equal(5)
	for c in shown:
		assert_float(c.stall.centre.x).is_less(40.0)  # the west end, nearest the player


func test_a_taken_car_leaves_its_stall_empty_for_the_session() -> void:
	_floor()
	var lot := _lot("w1.0", Vector2(0, 0))
	var p := _parked([lot], 12.0)
	p.occupancy_override = 1.0
	p.fill()
	p.anchors = PackedVector3Array([Vector3(lot.stalls[0].centre.x, 0, lot.stalls[0].centre.y)])
	p._update_bodies()
	var first: ParkedCars.Parked = null
	for c in p.cars:
		if c.body != null:
			first = c
			break
	assert_object(first).is_not_null()
	var key := first.key
	var car := p.take(first.body)
	auto_free(car)
	assert_str(str(car.get("radio_station"))).is_equal(Radio.pick_for_car(hash(key)))  # its owner's station, the same on every peer
	assert_str(str(car.get("vehicle_id"))).is_equal(first.vehicle_id)
	p.fill()  # a new hour block
	for c in p.cars:
		assert_str(c.key).is_not_equal(key)


func test_bodies_are_frozen_until_a_vehicle_comes_close() -> void:
	_floor()
	var lot := _lot("w1.0", Vector2(0, 0))
	var p := _parked([lot], 12.0)
	p.occupancy_override = 1.0
	p.fill()
	var s := lot.stalls[0]
	p.anchors = PackedVector3Array([Vector3(s.centre.x, 0, s.centre.y)])
	await get_tree().physics_frame
	p._update_bodies()
	var with_body := 0
	var target: ParkedCars.Parked = null
	for c in p.cars:
		if c.body != null:
			with_body += 1
			assert_bool(c.body.freeze).is_true()
			if target == null:
				target = c
	assert_int(with_body).is_between(1, p.bodies_max)
	var visitor: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	add_child(visitor)
	var t := target.transform()
	visitor.global_position = t.origin + t.basis.x * 2.6  # pulled up alongside, inside the sensor
	for i in range(4):
		await get_tree().physics_frame
	p._update_bodies()
	assert_bool(target.body.freeze).is_false()  # dynamic before any contact


func test_a_patrol_car_cannot_strand_the_body_pool_after_respawn() -> void:
	_floor()
	var chase_lot := _lot("chase", Vector2.ZERO)
	var respawn_lot := _lot("respawn", Vector2(0, 80))
	chase_lot.stalls.resize(1)
	respawn_lot.stalls.resize(1)
	var preset: Dictionary = Settings.presets[Settings.current_preset_name]
	var budget: int = preset["parked_car_bodies"]
	preset["parked_car_bodies"] = 1
	var p := _parked([chase_lot, respawn_lot], 17.3)
	preset["parked_car_bodies"] = budget
	p.occupancy_override = 1.0
	p.fill()
	p.set_physics_process(false)
	var knocked := p.cars[0]
	var nearby := p.cars[1]
	var patrol: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	patrol.set("vehicle_id", "police")
	add_child(patrol)
	var start := knocked.transform()
	patrol.global_position = start.origin + start.basis.x * 2.6
	p.anchors = PackedVector3Array([patrol.global_position])
	p._update_bodies()
	for i in range(4):
		await get_tree().physics_frame
	p._update_bodies()
	var pooled := knocked.body
	assert_bool(pooled.freeze).is_false()
	pooled.global_position += start.basis.x * -0.4
	pooled.linear_velocity = start.basis.x * -1.0
	var displaced := pooled.global_transform

	## The police reset removes the patrol car and the player respawns at a new anchor.
	patrol.queue_free()
	var player: Player = auto_free(PLAYER_SCENE.instantiate())
	add_child(player)
	var stall := nearby.transform()
	player.global_position = stall.origin + stall.basis.x * 2.3
	p.anchors = PackedVector3Array([player.global_position])
	p._update_bodies()
	for i in range(4):
		await get_tree().physics_frame
	p._update_bodies()
	assert_object(knocked.body).is_null()
	assert_bool(knocked.transform().is_equal_approx(displaced)).is_true()
	assert_bool(p.visible_cars().has(nearby)).is_true()
	assert_object(nearby.body).is_same(pooled)
	if nearby.body == null:
		return
	assert_int(pooled.process_mode).is_equal(Node.PROCESS_MODE_INHERIT)
	assert_bool(pooled.global_transform.is_equal_approx(stall)).is_true()
	await get_tree().physics_frame  # a frozen body's move reaches the physics server on the next step
	var chest := Vector3.UP * 0.8
	var ray := PhysicsRayQueryParameters3D.create(player.global_position + chest, stall.origin + chest)
	ray.exclude = [player.get_rid()]
	assert_object(player.get_world_3d().direct_space_state.intersect_ray(ray).get("collider")).is_same(pooled)
	var candidate := player.nearest_traffic_car()
	assert_object(candidate).is_same(pooled)
	var bed: Node3D = auto_free(TESTBED_SCRIPT.new())
	bed.set("_parked", p)
	bed.set("_player", player)
	player.take_vehicle_requested.connect(bed._on_take_vehicle_requested)
	if candidate != null:
		player.take_vehicle_requested.emit(candidate)
	# In through the driver's door, as into any car (the Deck, 2026-12-28: taken cars skipped it).
	assert_bool(player.in_car_move()).override_failure_message("a taken car is entered without the door move").is_true()
	for k in range(120):
		if player.is_driving():
			break
		await get_tree().physics_frame
	var taken := player.vehicle
	assert_object(taken).is_not_null()
	if taken != null:
		auto_free(taken)
		assert_object(player.controlled_body()).is_same(taken)
	assert_bool(p.taken.has(nearby.key)).is_true()
	assert_bool(p.taken.has(knocked.key)).is_false()


## CodeRabbit on #205: a car pushed far from its stall keeps its body while a player is beside
## it, because body selection measures from where the car is, not from its stall.
func test_a_pushed_car_keeps_its_body_while_the_player_is_beside_it() -> void:
	_floor()
	var lot := _lot("pushed", Vector2.ZERO)
	lot.stalls.resize(1)
	var preset: Dictionary = Settings.presets[Settings.current_preset_name]
	var budget: int = preset["parked_car_bodies"]
	preset["parked_car_bodies"] = 1
	var p := _parked([lot], 12.0)
	preset["parked_car_bodies"] = budget
	p.occupancy_override = 1.0
	p.fill()
	p.set_physics_process(false)
	var car := p.cars[0]
	var stall := car.transform()
	p.anchors = PackedVector3Array([stall.origin + stall.basis.x * 2.5])
	p._update_bodies()
	var body := car.body
	assert_object(body).is_not_null()
	if body == null:
		return
	# A patrol shoves it 60 m down the lot while it's still moving (dynamic).
	body.freeze = false
	body.global_position = stall.origin + Vector3(60, 0, 0)
	await get_tree().physics_frame
	# The player arrives beside it, far outside the stall's own radius.
	p.anchors = PackedVector3Array([body.global_position + stall.basis.x * 2.5])
	p._update_bodies()
	assert_object(car.body).override_failure_message("the pushed car lost its body with the player beside it").is_same(body)
	assert_int(body.process_mode).is_equal(Node.PROCESS_MODE_INHERIT)
	assert_float(Vector2(body.global_position.x, body.global_position.z).distance_to(Vector2(stall.origin.x + 60, stall.origin.z))).is_less(1.0)
	# Once it has settled and given its body up, coming back beside it attaches one again there.
	p.anchors = PackedVector3Array([stall.origin + Vector3(0, 0, 300)])
	p._update_bodies()
	assert_object(car.body).is_null()
	for i in range(TrafficCar.REUSE_AFTER_STEPS):  # a released body rests before reuse (#445)
		await get_tree().physics_frame
	var rest := car.transform()
	p.anchors = PackedVector3Array([rest.origin + rest.basis.x * 2.5])
	p._update_bodies()
	assert_object(car.body).override_failure_message("a displaced car got no body with the player beside it").is_not_null()
	if car.body != null:
		assert_float(car.body.global_position.distance_to(rest.origin)).is_less(1.0)


func test_a_guest_take_empties_the_stall_on_every_peer() -> void:
	var lots := [_lot("w1.0", Vector2(0, 0))]
	var host := _parked(lots, 12.0)
	var guest := _parked(lots, 12.0)  # the same cars: same seed, same hour
	var key: String = host.cars[0].key
	var announced: Array[String] = []
	host.stall_taken.connect(func(k: String) -> void: announced.append(k))
	var got := host.release_key(key)
	assert_str(str(got["vehicle"])).is_not_empty()
	assert_str(str(got["station"])).is_equal(Radio.pick_for_car(hash(key)))  # rides with the grant
	assert_array(announced).contains_exactly([key])  # the host tells the others
	guest.mark_taken(key)  # what _stall_taken does on each guest
	assert_int(guest.cars.size()).is_equal(host.cars.size())
	for i in range(host.cars.size()):
		assert_str(guest.cars[i].key).is_equal(host.cars[i].key)
	assert_dict(host.release_key(key)).is_empty()  # nothing left to take there


func test_the_showroom_shows_every_vehicle_once_at_every_hour() -> void:
	var showroom := _lot("w9.0", Vector2(0, 0))
	var other := _lot("w1.0", Vector2(0, 60))
	for hour in [3.0, 12.0]:
		var p: ParkedCars = auto_free(ParkedCars.new())
		p.hour = hour
		p.occupancy_override = 0.0
		p.per_chunk_cap = 0
		add_child(p)
		p.setup([showroom, other], PackedStringArray(["w9.0"]))
		var shown: Array[String] = []
		for c in p.cars:
			assert_str(c.lot.id).is_equal("w9.0")
			shown.append(c.vehicle_id)
		assert_array(shown).is_equal(Array(VehicleCatalogue.ids()))
		p.per_chunk_cap = 0
		p.anchors = PackedVector3Array([Vector3(60, 0, 10)])
		assert_int(p.visible_cars().size()).is_equal(shown.size())


func test_showroom_vehicles_do_not_overlap() -> void:
	var p: ParkedCars = auto_free(ParkedCars.new())
	add_child(p)
	p.setup([_lot("w9.0", Vector2(0, 0))], PackedStringArray(["w9.0"]))
	var outlines: Array[PackedVector2Array] = []
	for c in p.cars:
		var size: Vector2 = p._vehicle_footprints[c.vehicle_id] * 0.5
		var t := c.transform()
		var outline := PackedVector2Array()
		for corner: Vector2 in [Vector2(-size.x, -size.y), Vector2(size.x, -size.y), Vector2(size.x, size.y), Vector2(-size.x, size.y)]:
			var at := t * Vector3(corner.x, 0.0, corner.y)
			outline.append(Vector2(at.x, at.z))
		for placed in outlines:
			assert_array(Geometry2D.intersect_polygons(outline, placed)).is_empty()
		outlines.append(outline)


func test_a_taken_showroom_car_comes_back_once_the_player_is_far_away() -> void:
	var p: ParkedCars = auto_free(ParkedCars.new())
	add_child(p)
	p.setup([_lot("w9.0", Vector2(0, 0))], PackedStringArray(["w9.0"]))
	var car := p.cars[0]
	var restored: Array[String] = []
	p.stall_restored.connect(func(key: String) -> void: restored.append(key))
	p.mark_taken(car.key)
	p.anchors = PackedVector3Array([Vector3(car.home().x + 90.0, 0, car.home().y)])
	p._restore_showroom()
	assert_vector(p.position_of(car.key)).is_equal(Vector3.INF)
	p.anchors = PackedVector3Array([Vector3(car.home().x + 101.0, 0, car.home().y)])
	p._restore_showroom()
	assert_vector(p.position_of(car.key)).is_not_equal(Vector3.INF)
	assert_array(restored).is_equal([car.key])


func test_vehicles_past_the_last_showroom_stall_are_left_out() -> void:
	var small := _lot("w9.0", Vector2(0, 0))
	small.stalls = small.stalls.slice(0, 3)
	var p: ParkedCars = auto_free(ParkedCars.new())
	add_child(p)
	p.setup([small], PackedStringArray(["w9.0"]))
	assert_int(p.cars.size()).is_equal(3)
	assert_str(p.cars[2].vehicle_id).is_equal(VehicleCatalogue.ids()[2])


func _stall(at: Vector2, width: float, depth: float) -> Array:
	var s := ParkingLotBuilder.Stall.new()
	s.centre = at
	s.facing = Vector2(0, 1)
	s.width = width
	s.depth = depth
	return [null, s]


func test_a_showroom_vehicle_wider_than_a_stall_stands_across_several() -> void:
	var p: ParkedCars = auto_free(ParkedCars.new())
	var row: Array = []
	for k in 4:
		row.append(_stall(Vector2(k * 2.6, 0), 2.6, 5.5))
	assert_array(p._next_run(row, 0, Vector2(1.9, 4.6))).is_equal([0, 1])
	assert_array(p._next_run(row, 0, Vector2(3.0, 4.6))).is_equal([0, 3])
	assert_array(p._next_run(row, 0, Vector2(6.0, 4.6))).is_empty()


func test_a_short_last_stall_does_not_hide_a_deeper_one() -> void:
	var p: ParkedCars = auto_free(ParkedCars.new())
	var stalls := [_stall(Vector2.ZERO, 2.6, 4.6), _stall(Vector2(40, 0), 2.6, 5.5)]
	assert_array(p._next_run(stalls, 0, Vector2(2.0, 5.6))).is_equal([1, 2])


func test_a_showroom_lot_in_two_districts_counts_once() -> void:
	var joined := ParkingLotBuilder.join_showrooms([PackedStringArray(["a", "b"]), PackedStringArray(["b", "c"])])
	assert_array(Array(joined)).is_equal(["a", "b", "c"])
