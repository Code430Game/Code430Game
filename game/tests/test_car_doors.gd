extends GdUnitTestSuite
## add-car-doors-and-pull-outs 1.1: front doors cut out of every drivable body. The hinge is at
## the cabin start, behind the front arch; the door's pieces lie inside its box; no outward face
## is left in the opening; the split stays within the triangle budget; the bus has no doors.

const IDS := ["sedan", "taxi", "police", "hatchback", "coupe", "suv", "pickup", "van", "ambulance", "box_truck"]
const EPS := 0.002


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
						assert_float(p.z).override_failure_message("%s %s door past its box (z %.3f)" % [id, which, p.z]).is_between(float(box["z0"]) - EPS, CarDoors.rear_z(box, p.y) + EPS)
						assert_float(p.y).is_between(float(box["y0"]) - EPS, float(box["y1"]) + EPS)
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


## A liner face: dark, and on the dark surface (the colours come back from the mesh slightly
## rounded, so compare loosely).
func _is_liner(tri: Array) -> bool:
	var c: Color = tri[0]["c"]
	return absf(c.r - CarDoors.LINER_COLOR.r) < 0.02 and absf(c.g - CarDoors.LINER_COLOR.g) < 0.02 and absf(c.b - CarDoors.LINER_COLOR.b) < 0.02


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
