extends GdUnitTestSuite
## add-car-doors-and-pull-outs 1.1: front doors cut out of every drivable body. The hinge is at
## the cabin start, behind the front arch; the door's pieces lie inside its box; no outward face
## is left in the opening; the split stays within the triangle budget; the bus has no doors.

const IDS := ["sedan", "taxi", "police", "hatchback", "coupe", "suv", "pickup", "van", "ambulance", "box_truck"]
const EPS := 0.002
const OVERLAP := 0.02  # the shut door's overlap past its cut


func _entry(id: String) -> Dictionary:
	return VehicleCatalogue.entry(id)


func _split(id: String) -> Dictionary:
	var e := _entry(id)
	var mesh := VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false)
	return CarDoors.split(e, mesh, "test:%s" % id)


func test_every_drivable_body_has_doors_and_the_bus_none() -> void:
	for id: String in IDS:
		assert_bool(CarDoors.has_doors(_entry(id))).override_failure_message("%s has no door_length_m" % id).is_true()
	var bus := _entry("bus")
	assert_bool(CarDoors.has_doors(bus)).is_false()
	assert_bool(CarDoors.split(bus, VehicleMesh.build(bus, VehicleMesh.Lod.LOD0, false), "test:bus").is_empty()).is_true()


func test_the_hinge_sits_at_the_cabin_start_behind_the_front_arch() -> void:
	for id: String in IDS:
		var e := _entry(id)
		var d: Dictionary = e["dims"]
		var box: Dictionary = _split(id)["left_box"]
		var z0 := -float(d["length_m"]) * 0.5 + float(d["cabin_start_m"])
		assert_float(float(box["z0"])).is_equal_approx(z0, 0.001)
		var arch_rear := -float(d["length_m"]) * 0.5 + float(d["front_overhang_m"]) + float(d["wheel_radius_m"])
		assert_float(float(box["z0"])).override_failure_message("%s: hinge in front of the arch" % id).is_greater(arch_rear - 0.05)
		assert_float(float(box["x_out"])).is_less(0.0)  # the driver's door is on -X
		assert_float(float(box["y1"])).override_failure_message("%s: door top under its sill" % id).is_greater(float(box["y0"]) + 0.5)


func test_each_door_lies_inside_its_box_and_has_a_skin() -> void:
	for id: String in IDS:
		var parts := _split(id)
		for which: String in ["left", "right"]:
			var box: Dictionary = parts[which + "_box"]
			var door: ArrayMesh = parts[which]
			var hinge: Vector3 = box["hinge"]
			var skin := 0
			for s in range(door.get_surface_count()):
				for tri: Array in CarDoors._triangles(door, s):
					for v: Dictionary in tri:
						var p: Vector3 = (v["p"] as Vector3) + hinge
						if p == hinge:
							continue  # an empty surface's placeholder
						# A shut door overlaps its seam by about a centimetre (CarDoors.DOOR_GROW).
						assert_float(p.z).override_failure_message("%s %s door past its box (z %.3f)" % [id, which, p.z]).is_between(float(box["z0"]) - OVERLAP, CarDoors.rear_z(box, p.y) + OVERLAP)
						assert_float(p.y).is_between(float(box["y0"]) - OVERLAP, float(box["y1"]) + OVERLAP)
					skin += 1
			assert_int(skin).override_failure_message("%s %s door is empty" % [id, which]).is_greater(8)


func test_no_outward_side_face_is_left_in_the_opening() -> void:
	for id: String in IDS:
		var parts := _split(id)
		var body: ArrayMesh = parts["body"]
		for which: String in ["left", "right"]:
			var box: Dictionary = parts[which + "_box"]
			var side := float(box["side"])
			for s in range(body.get_surface_count()):
				for tri: Array in CarDoors._triangles(body, s):
					if not CarDoors._faces_out(tri, side):
						continue
					var c := ((tri[0]["p"] as Vector3) + (tri[1]["p"] as Vector3) + (tri[2]["p"] as Vector3)) / 3.0
					var in_box := c.z > float(box["z0"]) + EPS and c.z < CarDoors.rear_z(box, c.y) - EPS and c.y > float(box["y0"]) + EPS and c.y < float(box["y1"]) - EPS
					var in_band := side * c.x > side * float(box["x_in"]) + EPS
					var liner := _is_liner(tri)
					assert_bool(in_box and in_band and not liner).override_failure_message("%s: a body face left in the %s opening at %s" % [id, which, c]).is_false()


func test_the_split_stays_within_budget() -> void:
	for id: String in IDS:
		var e := _entry(id)
		var whole := CarDoors.triangle_count(VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false))
		var parts := _split(id)
		var after := CarDoors.triangle_count(parts["body"]) + CarDoors.triangle_count(parts["left"]) + CarDoors.triangle_count(parts["right"])
		# The cut adds pieces along its edges; the cards double the doors' skin; plus two liners.
		assert_int(after).override_failure_message("%s: %d -> %d triangles" % [id, whole, after]).is_less_equal(int(whole * 1.6) + 40)


func test_the_parametric_body_splits_too() -> void:
	var e := _entry("sedan")
	var far := VehicleMesh.build(e, VehicleMesh.Lod.LOD1, false)
	var parts := CarDoors.split(e, far, "test:sedan:lod1")
	assert_int(CarDoors.triangle_count(parts["left"])).is_greater(2)
	assert_int(parts["body"].get_surface_count()).is_equal(4)
	assert_int(parts["left"].get_surface_count()).is_equal(4)


## A face of the cabin behind the openings (its walls, seats, dashboard), not the car's skin (the
## colours come back from the mesh slightly rounded, so compare loosely).
func _is_liner(tri: Array) -> bool:
	var c: Color = tri[0]["c"]
	for want: Color in [CarDoors.CABIN_COLOR, CarDoors.CABIN_TRIM_COLOR]:
		if absf(c.r - want.r) < 0.02 and absf(c.g - want.g) < 0.02 and absf(c.b - want.b) < 0.02:
			return true
	return false



## The human, on the first screenshots: the door "could curl towards the back at the top". Its rear
## edge is straight up to the belt line, then leans back along the window frame to the top.
func test_the_rear_edge_leans_back_above_the_belt() -> void:
	for id: String in IDS:
		var parts := _split(id)
		var box: Dictionary = parts["left_box"]
		if float(box["z_top"]) - float(box["z1"]) < 0.03:
			continue  # an upright window or pillar (the box truck, the police car): a straight edge
		var hinge: Vector3 = box["hinge"]
		var low := -INF
		var high := -INF
		var belt := float(box["belt"])
		for s in range(parts["left"].get_surface_count()):
			for tri: Array in CarDoors._triangles(parts["left"], s):
				for v: Dictionary in tri:
					var p: Vector3 = (v["p"] as Vector3) + hinge
					if p.y < belt - 0.05:
						low = maxf(low, p.z)
					elif p.y > float(box["y1"]) - 0.25:
						high = maxf(high, p.z)
		assert_float(high).override_failure_message("%s: the top of the door doesn't lean back (top %.3f, below the belt %.3f)" % [id, high, low]).is_greater(low + 0.02)


## The human, on the van's lean: the door clipped a piece of the cab's rear pillar. On a van or
## truck the door stops short of the box's front wall, leaving a pillar, lean and all.
func test_a_cab_keeps_its_rear_pillar() -> void:
	for id: String in ["van", "ambulance", "box_truck", "pickup"]:
		var e := _entry(id)
		var mesh := VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false)
		var parts := _split(id)
		var box: Dictionary = parts["left_box"]
		var wall := CarDoors._cab_wall(mesh, float(box["z0"]), float(box["y1"]) - CarDoors.TOP_ABOVE_GLASS_M, float(e["dims"]["width_m"]) * 0.5)
		if wall == INF:
			continue  # no wall closes this cab at window height (the pickup's cab has its own back)
		assert_float(maxf(float(box["z1"]), float(box["z_top"]))).override_failure_message("%s: the door reaches the box (wall at %.2f)" % [id, wall]).is_less_equal(wall - CarDoors.PILLAR_M + 0.001)


## A car's door ends at the front edge of its pillar (the pillar stays on the body; the human: "it
## removes the pillar"), never far short of its catalogue length, and nothing on a car is taken for
## a cab wall (the first wall test shrank every car's door).
func test_a_cars_door_ends_at_its_pillar() -> void:
	for id: String in ["sedan", "taxi", "police", "hatchback", "coupe", "suv"]:
		var e := _entry(id)
		var mesh := VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false)
		var box: Dictionary = _split(id)["left_box"]
		var d: Dictionary = e["dims"]
		var z1 := -float(d["length_m"]) * 0.5 + float(d["cabin_start_m"]) + float(d["door_length_m"])
		assert_float(float(box["z1"]) - float(box["z0"])).override_failure_message("%s: door cut short" % id).is_greater(0.8)
		assert_float(float(box["z1"])).is_less_equal(z1 + 0.001)
		var half_w := float(d["width_m"]) * 0.5
		assert_float(CarDoors._cab_wall(mesh, float(box["z0"]), float(box["y1"]) - CarDoors.TOP_ABOVE_GLASS_M, half_w)).is_equal(INF)
		# The door eating the pillar would leave a pillar face starting a little inside its rear
		# edge (window trim further forward belongs to the door).
		for tri: Array in CarDoors.pillar_faces(mesh, -1.0, half_w, float(box["z0"]), z1):
			for v: Dictionary in tri:
				var p: Vector3 = v["p"]
				if p.y > float(box["y0"]) and p.y < float(box["y1"]):
					var edge := CarDoors.rear_z(box, p.y)
					var eaten := p.z < edge - 0.005 and p.z > edge - 0.15
					assert_bool(eaten).override_failure_message("%s: the pillar is inside the door at y %.2f (z %.3f, edge %.3f)" % [id, p.y, p.z, edge]).is_false()


## ---- doors on drivable cars (1.1: hinged, timed, solid while open) ----


func _drivable(id: String, at: Vector3 = Vector3(0, 0.4, 0)) -> VehicleBody3D:
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", id)
	add_child(car)
	car.global_position = at
	return car


func _floor() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor.add_child(shape)
	add_child(floor)
	floor.position = Vector3(0, -0.5, 0)


func test_a_drivable_car_has_its_two_doors_and_the_bus_none() -> void:
	var car := _drivable("sedan")
	var doors: Array = car.get("doors")
	assert_int(doors.size()).is_equal(2)
	assert_object(car.call("door", -1.0)).is_not_null()
	assert_float(((car.call("door", -1.0) as CarDoor).position).x).is_less(0.0)  # the driver's hinge on -X
	var whole := VehicleMesh.build(_entry("sedan"), VehicleMesh.Lod.LOD0, false, VehicleCatalogue.livery("sedan"))
	var shown := (car.get_node("Mesh") as MeshInstance3D).mesh
	assert_object(shown).override_failure_message("the body still has its doors").is_not_same(whole)
	var bus := _drivable("bus", Vector3(20, 0.4, 0))
	assert_int((bus.get("doors") as Array).size()).is_equal(0)


func test_a_door_swings_open_in_its_time_and_shuts_again() -> void:
	var car := _drivable("sedan")
	var d: CarDoor = car.call("door", -1.0)
	var open_s := float(CarDoor.CONFIG.data["open_s"])
	var dt := 1.0 / 60.0
	d.open()
	var frames := 0
	while d.amount < 1.0 and frames < 600:
		d.step(dt)
		frames += 1
	assert_float(frames * dt).is_between(open_s - dt, open_s + 2.0 * dt)
	assert_float(rad_to_deg(d.rotation.y)).is_equal_approx(-float(CarDoor.CONFIG.data["max_deg"]), 0.5)  # rear edge out to -X
	d.close()
	for k in range(int(open_s / dt) + 2):
		d.step(dt)
	assert_float(d.amount).is_equal(0.0)
	assert_float(d.rotation.y).is_equal_approx(0.0, 0.001)


func test_an_open_door_is_solid_and_a_shut_one_adds_nothing() -> void:
	var car := _drivable("sedan")
	car.freeze = true
	var d: CarDoor = car.call("door", -1.0)
	assert_bool(d.shape.disabled).is_true()
	d.open()
	d.amount = 1.0
	d.step(0.0)
	assert_bool(d.shape.disabled).is_false()
	await get_tree().physics_frame
	await get_tree().physics_frame
	# A ray along the car's side, outside the body, at door height: the open door is in the way.
	var space := car.get_world_3d().direct_space_state
	var hinge := car.to_global(d.position)
	var y := car.global_position.y + (float(d.box["y0"]) + float(d.box["y1"])) * 0.5
	var from := Vector3(hinge.x - 0.6, y, hinge.z + 3.0)
	var to := Vector3(hinge.x - 0.6, y, hinge.z - 3.0)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	assert_bool(not hit.is_empty() and hit["collider"] == car).override_failure_message("the open door didn't stop the ray").is_true()
	d.close()
	d.amount = 0.0
	d.step(0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	assert_bool(hit.is_empty() or hit["collider"] != car).override_failure_message("a shut door still blocks beside the car").is_true()


func test_the_doors_wear_the_cars_paint() -> void:
	var car := _drivable("sedan")
	car.call("set_body_color", Color(0.7, 0.1, 0.1))
	var body_mat := (car.get_node("Mesh") as MeshInstance3D).get_surface_override_material(0)
	for d: CarDoor in car.get("doors"):
		assert_object(d.mesh.get_surface_override_material(0)).is_same(body_mat)


func test_the_car_stays_put_while_a_door_is_open() -> void:
	_floor()
	var car := _drivable("sedan", Vector3(0, 0.5, 0))
	for k in range(30):
		await get_tree().physics_frame  # settle on the floor
	(car.call("door", -1.0) as CarDoor).open()
	for k in range(90):
		car.set("override_throttle", 1.0)  # floored
		await get_tree().physics_frame
	assert_float(car.linear_velocity.length()).override_failure_message("the car drove off with its door open").is_less(0.5)


## 1.4: a cabin behind the openings (the kit bodies are shells), with a driver's seat on the
## driver's side under the roof, inside the body, and short of a van's or truck's box.
func test_a_cabin_with_a_drivers_seat_sits_inside_the_body() -> void:
	for id: String in IDS:
		var e := _entry(id)
		var parts := _split(id)
		var cabin: AABB = parts["cabin"]
		var seat: Vector3 = parts["driver_seat"]
		var d: Dictionary = e["dims"]
		assert_float(seat.x).override_failure_message("%s: the driver's seat isn't on the driver's side" % id).is_less(0.0)
		assert_bool(cabin.grow(0.001).has_point(seat)).override_failure_message("%s: the seat is outside the cabin" % id).is_true()
		assert_float(cabin.end.y).is_less(float(d["height_m"]))
		assert_float(cabin.end.x).is_less(float(d["width_m"]) * 0.5)
		var mesh := VehicleMesh.build(e, VehicleMesh.Lod.LOD0, false)
		var box: Dictionary = parts["left_box"]
		var wall := CarDoors._cab_wall(mesh, float(box["z0"]), float(box["y1"]) - CarDoors.TOP_ABOVE_GLASS_M, float(d["width_m"]) * 0.5)
		if wall < INF:
			assert_float(cabin.end.z).override_failure_message("%s: the cabin runs into the box" % id).is_less(wall)


## Doors are cut under the loading screen, so a police car appearing mid-chase cuts nothing
## (it stalled play for 150 ms).
func test_prepared_doors_are_what_a_spawned_car_uses() -> void:
	var car_script := preload("res://actors/vehicles/placeholder_car.gd")
	assert_int(car_script.prepare_doors()).is_equal(IDS.size())
	for id: String in IDS:
		var key: String = car_script.door_key(id, VehicleCatalogue.livery(id))
		assert_bool(CarDoors._cache.has(key)).override_failure_message("%s not prepared" % id).is_true()
	var car: VehicleBody3D = auto_free(preload("res://actors/vehicles/placeholder_car.tscn").instantiate())
	car.set("vehicle_id", "police")
	add_child(car)
	var key: String = car_script.door_key("police", VehicleCatalogue.livery("police"))
	assert_object(car.get("_base_mesh")).is_same(CarDoors._cache[key]["body"])
