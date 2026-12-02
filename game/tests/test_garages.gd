extends GdUnitTestSuite
## add-underground-parking 2.x: ramps from the street with no terrain wall, a door at the foot
## of private ones, a level with stalls and parked cars under public ones.

const PACK_ID := "code430.ottawa-centretown"
const GEORGE_ST_ENTRANCE := 6685882022
const SEDAN_EXCEPTIONS := {
	9993534731: {"inbound": "sedan hits wall", "outbound": "no sedan turn", "reason": "Les Suites ramp pocket pinches before the main floor."},
	14141384001: {"inbound": "", "outbound": "step ", "reason": "Portage II north driveway drops 0.42 m at the upper seam."},
}

var _pack: MapPack
var _world: Node3D
var _streamer: ChunkStreamer


func before() -> void:
	_pack = MapPack.new()
	assert_bool(_pack.load(PackLocator.find_pack(PACK_ID))).is_true()
	_world = Node3D.new()
	add_child(_world)
	_streamer = ChunkStreamer.new()
	_streamer.set_process(false)
	add_child(_streamer)
	_streamer.setup(_pack, _world)
	_streamer.build_now(Vector3(141.0, 68.0, -404.0), 300.0)  # the NAC


func after() -> void:
	_streamer.free()
	_world.free()


func _garage(name: String) -> GarageBuilder.Garage:
	for g in _pack.garages:
		if g.name == name:
			return g
	return null


func _down(p: Vector3, from_above: float = 2.0) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, from_above, 0), p - Vector3(0, 6.0, 0))
	var hit := _world.get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else NAN


func test_every_entrance_has_a_ramp_and_public_garages_have_stalls() -> void:
	var open := 0
	for g in _pack.garages:
		assert_int(g.ramps.size()).is_greater(0)
		if g.tier == "door":
			assert_object(g.lot).is_null()
		else:
			open += 1
			assert_object(g.lot).override_failure_message("%s has no lot" % g.id).is_not_null()
	assert_int(open).is_greater(10)
	var nac := _garage("NAC underground parking")
	assert_object(nac).is_not_null()
	assert_int(nac.lot.stalls.size()).is_greater(100)
	assert_object(_garage("Victoria Memorial Museum Building")).is_not_null()


func test_driving_down_the_nac_ramp_meets_no_wall_or_step() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var nac := _garage("NAC underground parking")
	var r: GarageBuilder.Ramp = nac.ramps[0]
	var prev := NAN
	for k in range(1, 20):
		var t := k / 20.0
		var p := r.start.lerp(r.end, t)
		var y := _down(p, 1.5)  # from just above the ramp: terrain over it would be hit first
		assert_float(y).override_failure_message("ramp at %.2f: hit %.2f, ramp %.2f" % [t, y, p.y]).is_equal_approx(p.y, 0.15)
		if not is_nan(prev):
			assert_float(absf(y - prev)).is_less(0.6)  # no step
		prev = y
	var on_floor := _down(Vector3(nac.lot.stalls[0].centre.x, nac.floor_y, nac.lot.stalls[0].centre.y), 1.5)
	assert_float(on_floor).is_equal_approx(nac.floor_y, 0.1)


func test_parked_cars_fill_garage_stalls_at_floor_height() -> void:
	var parked: ParkedCars = auto_free(ParkedCars.new())
	add_child(parked)
	parked.occupancy_override = 1.0
	parked.setup(_pack.parking_lots)
	var nac := _garage("NAC underground parking")
	var in_garage := 0
	for c in parked.cars:
		if c.lot == nac.lot:
			in_garage += 1
			assert_float(c.transform().origin.y).is_equal_approx(nac.floor_y, 0.1)
	assert_int(in_garage).is_equal(nac.lot.stalls.size())


func test_no_surface_stall_sits_on_a_ramp() -> void:
	for lot in _pack.parking_lots:
		if lot.kind == "underground":
			continue
		for s in lot.stalls:
			for g in _pack.garages:
				assert_bool(GarageBuilder._near_ramp(g, s.centre, GarageBuilder.RAMP_WIDTH_M * 0.5)).override_failure_message(
					"stall %s#%d on %s's ramp" % [lot.id, s.index, g.id]).is_false()


## Issue #60: parked cars and a column stood where the ramp meets the floor.
func test_the_floor_past_each_ramp_is_clear_of_stalls_and_columns() -> void:
	for g in _pack.garages:
		if g.tier != "garage":
			continue
		for r in g.ramps:
			var foot := Vector2(r.end.x, r.end.z)
			var on := (foot - Vector2(r.start.x, r.start.z)).normalized()
			for k in range(1, 9):  # the first 8 m off the ramp
				var p := foot + on * float(k)
				for s in g.lot.stalls:
					var corners := ParkingLotBuilder.stall_corners(s)
					assert_bool(Geometry2D.is_point_in_polygon(p, corners)).override_failure_message("%s: stall %d on the landing at %s" % [g.id, s.index, p]).is_false()
				for c in g.columns:
					assert_float(c.distance_to(p)).override_failure_message("%s: column on the landing at %s" % [g.id, p]).is_greater(GarageBuilder.RAMP_WIDTH_M * 0.5)


# A rear-axle path models low-speed steering. The whole pitched sedan box is checked
# against streamed collision, including its front overhang as it swings through a turn.
class RampDrive:
	const MAX_STEP_M := 0.3
	const SAMPLE_M := 0.2
	const STREET_LEAD_M := 3.0
	const TURN_STARTS_M := [0.0, -1.0, 1.0, -2.0, 2.0]
	const LANES_M := [0.0, -0.6, 0.6, -1.2, 1.2, -1.8, 1.8]
	const TURN_RADII_SCALE := [1.0, 1.25, 1.5]
	const ROAD_LAYER := 1
	const SEAM_M := 0.015
	const GEORGE_ST_TURN_RAD := deg_to_rad(150.0)
	const GEORGE_ST_RUNOUT_M := 18.0  # continue past the turnaround into the existing level

	var space: PhysicsDirectSpaceState3D
	var query := PhysicsShapeQueryParameters3D.new()
	var length: float
	var width: float
	var height: float
	var wheelbase: float
	var track: float
	var front: float
	var clearance: float
	var radius: float
	var ramp: GarageBuilder.Ramp
	var floor: PackedVector2Array
	var mouth: Vector2
	var exiting: bool

	func _init(world_space: PhysicsDirectSpaceState3D, sedan: Dictionary) -> void:
		space = world_space
		var dims: Dictionary = sedan["dims"]
		length = float(dims["length_m"])
		width = float(dims["width_m"])
		height = float(dims["height_m"])
		wheelbase = float(dims["wheelbase_m"])
		track = float(dims["track_m"])
		front = float(dims["front_overhang_m"])
		# The live hull bevels both bumpers. Its bumper clearance keeps the test box
		# clear of normal crests, with the four wheel traces enforcing the step limit.
		clearance = VehicleDamage.tun("small_bump_m") + 0.05
		radius = wheelbase / tan(float(sedan["steer_max_rad"]))
		var box := BoxShape3D.new()
		box.size = Vector3(width, height - clearance, length)
		query.shape = box
		query.collision_mask = ROAD_LAYER

	## Find a car-clear route in the given direction with a straight or constant-radius landing.
	func drive(g: GarageBuilder.Garage, r: GarageBuilder.Ramp, outbound: bool) -> String:
		ramp = r
		floor = g.outer
		mouth = Vector2(r.start.x, r.start.z)
		exiting = outbound
		var nose_offset := front + wheelbase
		var rear_overhang := length - nose_offset
		var street_lead := STREET_LEAD_M + (rear_overhang if exiting else nose_offset)
		var landing_depth := nose_offset + SAMPLE_M if exiting else wheelbase
		var best := ""
		var progress := -INF
		for across: float in LANES_M:
			var side := r.dir.orthogonal() * across
			var start := mouth + side - r.dir * street_lead
			var foot := Vector2(r.end.x, r.end.z) + side
			var path := PackedVector2Array()
			var failure := _line(path, start, foot - r.dir * 2.0, r.dir)
			if not failure.is_empty():
				var distance := float(path.size()) * SAMPLE_M - start.distance_to(foot)
				if distance > progress:
					progress = distance
					best = failure
				continue
			for lead: float in TURN_STARTS_M:
				var at := foot + r.dir * lead
				var landing := path.duplicate()
				failure = _line(landing, foot - r.dir * 2.0, at, r.dir)
				if not failure.is_empty():
					best = failure
					continue
				var straight := landing.duplicate()
				if r.osm_id != GEORGE_ST_ENTRANCE and _runout(straight, at, r.dir, landing_depth - lead):
					return _exit(straight)
				for scale: float in TURN_RADII_SCALE:
					for side_sign: float in [-1.0, 1.0]:
						var turned := _turn(landing, at, r.dir, radius * scale, side_sign)
						if not turned.is_empty():
							return _exit(turned)
				best = "no sedan turn onto the floor from %s at radius >= %.2f m" % [r.end, radius]
				progress = INF
		return best

	# Store the inbound tangent with each rear-axle point. Outbound candidates face the
	# other way and are validated from the level to the street once a route is found.
	func _line(path: PackedVector2Array, a: Vector2, b: Vector2, dir: Vector2) -> String:
		var steps := maxi(1, ceili(a.distance_to(b) / SAMPLE_M))
		for i in range(steps + 1):
			var p := a.lerp(b, float(i) / steps)
			var failure := _sample(path, p, dir)
			if not failure.is_empty():
				return failure
		return ""

	func _turn(path: PackedVector2Array, start: Vector2, heading: Vector2, turn_radius: float, side: float) -> PackedVector2Array:
		var arc := path.duplicate()
		var center := start - heading.orthogonal() * (turn_radius * side)
		var steps := ceili(PI * turn_radius / SAMPLE_M)
		for i in range(1, steps + 1):
			var angle := side * PI * i / steps
			var dir := heading.rotated(angle)
			var p := center + (start - center).rotated(angle)
			if not _sample(arc, p, dir).is_empty():
				break
			var minimum_angle := GEORGE_ST_TURN_RAD if ramp.osm_id == GEORGE_ST_ENTRANCE else PI / 6.0
			if absf(angle) < minimum_angle or _on_ramp(p - dir * (length - wheelbase - front)):
				continue
			var runout := arc.duplicate()
			var runout_m := GEORGE_ST_RUNOUT_M if ramp.osm_id == GEORGE_ST_ENTRANCE else wheelbase
			if _runout(runout, p, dir, runout_m):
				return runout
		return PackedVector2Array()

	func _runout(path: PackedVector2Array, start: Vector2, dir: Vector2, distance: float) -> bool:
		var end := start + dir * distance
		var heading := -dir if exiting else dir
		var side := heading.orthogonal() * (width * 0.5)
		var tail := end - heading * (length - wheelbase - front)
		var nose := end + heading * (wheelbase + front)
		for p: Vector2 in [tail - side, tail + side, nose - side, nose + side]:
			if _on_ramp(p) or not Geometry2D.is_point_in_polygon(p, floor):
				return false
		return _line(path, start, end, dir).is_empty()

	func _sample(path: PackedVector2Array, p: Vector2, dir: Vector2) -> String:
		var heading := -dir if exiting else dir
		var heights := _wheel_heights(p, heading)
		if not heights.is_finite():
			return "missing road or floor, or step over %.2f m at %s" % [MAX_STEP_M, p]
		if not path.is_empty():
			var last := _wheel_heights(path[-2], -path[-1] if exiting else path[-1])
			var delta := (heights - last).abs()
			var step := maxf(maxf(delta.x, delta.y), maxf(delta.z, delta.w))
			if step > MAX_STEP_M:
				return "step %.3f m at %s (wheels %s to %s)" % [step, p, last, heights]
		var rear := (heights.x + heights.y) * 0.5
		var nose := (heights.z + heights.w) * 0.5
		var forward := Vector3(heading.x, (nose - rear) / wheelbase, heading.y).normalized()
		var right := Vector3(-heading.y, 0.0, heading.x)
		var up := right.cross(forward)
		var axle := Vector3(p.x, rear, p.y)
		var center := axle + forward * (wheelbase + front - length * 0.5)
		query.transform = Transform3D(Basis(right, up, -forward), center + up * ((height + clearance) * 0.5))
		var hit := space.get_rest_info(query)
		if not hit.is_empty():
			var normal: Vector3 = hit["normal"]
			var obstacle := "wall"
			if absf(normal.y) > 0.5:
				obstacle = "ceiling or raised surface"
			return "sedan hits %s at %s (contact %s)" % [obstacle, center, hit["point"]]
		path.append(p)
		path.append(dir)
		return ""

	func _wheel_heights(p: Vector2, dir: Vector2) -> Vector4:
		var side := dir.orthogonal() * (track * 0.5)
		var nose := p + dir * wheelbase
		return Vector4(_surface(p - side), _surface(p + side), _surface(nose - side), _surface(nose + side))

	func _on_ramp(p: Vector2) -> bool:
		var delta := p - mouth
		var distance := delta.dot(ramp.dir)
		return distance >= 0.0 and distance < ramp.length() and absf(delta.cross(ramp.dir)) < GarageBuilder.RAMP_WIDTH_M * 0.5

	func _surface(p: Vector2) -> float:
		var distance := (p - mouth).dot(ramp.dir)
		var expected := ramp.end.y
		var tolerance := MAX_STEP_M
		if distance < 0.0:
			expected = ramp.start.y
			tolerance = 1.25
		elif _on_ramp(p):
			expected = lerpf(ramp.start.y, ramp.end.y, distance / ramp.length())
		for offset: Vector2 in [Vector2.ZERO, ramp.dir * SEAM_M]:
			var origin := Vector3(p.x + offset.x, expected, p.y + offset.y)
			var ray := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * tolerance, origin - Vector3.UP * tolerance, ROAD_LAYER)
			var hit := space.intersect_ray(ray)
			if not hit.is_empty():
				return (hit["position"] as Vector3).y
		return INF

	func _exit(poses: PackedVector2Array) -> String:
		if ramp.osm_id == GEORGE_ST_ENTRANCE:
			var action := "outbound" if exiting else "inbound"
			print("GARAGE SEDAN n%d %s turn %.1f° at %s" % [ramp.osm_id, action, rad_to_deg(absf(ramp.dir.angle_to(poses[-1]))), poses[-2]])
		if not exiting:
			return ""
		var outbound := PackedVector2Array()
		for i in range(poses.size() - 2, -1, -2):
			var failure := _sample(outbound, poses[i], poses[i + 1])
			if not failure.is_empty():
				return "outbound " + failure
		return ""


## Drive a catalogue sedan through every Centretown entrance and back to its approach.
func test_centretown_sedan_can_drive_the_garage_ramps(timeout := 30000) -> void:
	for g in _pack.garages:
		if g.tier != "garage":
			continue  # Door-tier ramps end at a permanent door and have no level.
		for r in g.ramps:
			_streamer.build_now(r.start, RoadGeometry.CHUNK_SIZE_M)
			_streamer.build_now(r.end, RoadGeometry.CHUNK_SIZE_M)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var driver := RampDrive.new(_world.get_world_3d().direct_space_state, VehicleCatalogue.entry("sedan"))
	var failures := PackedStringArray()
	var count := 0
	var clear := 0
	var checked_report := false
	for g in _pack.garages:
		if g.tier != "garage":
			continue  # No drivable level behind the permanent door.
		for r in g.ramps:
			count += 1
			checked_report = checked_report or r.osm_id == GEORGE_ST_ENTRANCE
			var inbound := driver.drive(g, r, false)
			var outbound := driver.drive(g, r, true)
			var exception: Dictionary = SEDAN_EXCEPTIONS.get(r.osm_id, {})
			if inbound.is_empty() and outbound.is_empty():
				clear += 1
				if not exception.is_empty():
					failures.append("remove resolved sedan exception for n%d" % r.osm_id)
			elif not exception.is_empty() and _matches_issue(inbound, exception["inbound"]) and _matches_issue(outbound, exception["outbound"]):
				print("GARAGE SEDAN EXPECTED %s n%d %s" % [g.id, r.osm_id, exception["reason"]])
			else:
				failures.append("%s n%d inbound [%s] outbound [%s]" % [g.id, r.osm_id, inbound, outbound])
	print("GARAGE SEDAN %d of %d ramps clear in both directions" % [clear, count])
	for issue in failures:
		print("GARAGE SEDAN ", issue)
	assert_bool(checked_report).override_failure_message("George Street ramp missing from Centretown").is_true()
	assert_int(failures.size()).override_failure_message("\n".join(failures)).is_equal(0)


static func _matches_issue(issue: String, expected: String) -> bool:
	return issue.is_empty() if expected.is_empty() else issue.begins_with(expected)
