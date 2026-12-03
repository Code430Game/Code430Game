extends GdUnitTestSuite
## add-underground-parking 2.x: ramps from the street with no terrain wall, a door at the foot
## of private ones, a level with stalls and parked cars under public ones.

const PACK_ID := "code430.ottawa-centretown"
const GEORGE_ST_ENTRANCE := 6685882022
const PORTAGE_NORTH_ENTRANCE := 14141384001
const NAC_DRIVEWAY := "w745799077.0"
const NAC_ENTRANCE := 6980334527

var _pack: MapPack
var _world: Node3D
var _streamer: ChunkStreamer


func before() -> void:
	_pack = SharedPacks.get_pack(PACK_ID)
	assert_object(_pack).is_not_null()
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


## Check the full stall rectangle against every exposed Centretown ramp and mouth.
func test_no_surface_stall_overlaps_a_ramp_or_mouth() -> void:
	var strips: Array[PackedVector2Array] = []
	var bounds: Array[Rect2] = []
	for g in _pack.garages:
		for r in g.ramps:
			if not r.buried:
				var strip := _mouth_strip(r, GarageBuilder.MOUTH_APPROACH_M)
				strips.append(strip)
				bounds.append(GarageBuilder._bounds(strip))
	assert_int(strips.size()).is_greater(40)
	for lot in _pack.parking_lots:
		if lot.kind == "underground":
			continue
		for s in lot.stalls:
			var corners := ParkingLotBuilder.stall_corners(s)
			var stall_bounds := GarageBuilder._bounds(corners)
			for i in range(strips.size()):
				if bounds[i].intersects(stall_bounds):
					assert_bool(Geometry2D.intersect_polygons(corners, strips[i]).is_empty()).override_failure_message(
						"stall %s#%d overlaps ramp %s" % [lot.id, s.index, strips[i]]).is_true()


## Check the reported bush, neighbouring canopy and every exposed Centretown entrance.
func test_centretown_entrances_clear_vegetation_and_its_canopies() -> void:
	var raw := VegetationBuilder.load_by_chunk(_pack.pack_dir, RoadGeometry.CHUNK_SIZE_M)
	var report_chunk := RoadGeometry.chunk_of(Vector3(142.14, 0.0, -233.07))
	var report_plants := {"trees": 6473453085, "bushes": 32326734124318}
	for kind: String in report_plants:
		var seed: int = report_plants[kind]
		var is_reported := func(row: Array) -> bool: return int(row[6]) == seed
		assert_bool((raw[report_chunk][kind] as Array).any(is_reported)).is_true()
		assert_bool((_pack.vegetation_chunks[report_chunk][kind] as Array).any(is_reported)).is_false()
	for g in _pack.garages:
		for r in g.ramps:
			if r.buried:
				continue
			var mouth := _mouth_strip(r, GarageBuilder.MOUTH_APPROACH_M)
			var ramp := _mouth_strip(r, 0.0)
			var apron := 0.0
			for entry: Dictionary in _pack._garage_aprons.get(RoadGeometry.chunk_of(r.start), []):
				if entry["ramp"] == r:
					apron = float(entry["flat"]) + float(entry["blend"])
			var bounds := GarageBuilder._bounds(mouth).grow(apron)
			for coord: Vector2i in _pack.vegetation_chunks:
				var chunk_size := RoadGeometry.CHUNK_SIZE_M
				var chunk_rect := Rect2(Vector2(coord) * chunk_size, Vector2.ONE * chunk_size)
				# Check the ramp's chunks and their neighbours for overhanging canopies.
				if not bounds.intersects(chunk_rect.grow(chunk_size)):
					continue
				for kind: String in ["trees", "bushes"]:
					for row: Array in _pack.vegetation_chunks[coord][kind]:
						var p := Vector2(float(row[0]), float(row[2]))
						var radius := VegetationBuilder.placement_radius(row)
						if not bounds.grow(radius).has_point(p):
							continue
						assert_float(_distance_to_polygon(p, mouth)).override_failure_message(
							"%s plant %s overlaps the mouth at %s" % [g.id, row[6], p]).is_greater(radius)
						if apron > 0.0:
							assert_float(_distance_to_polygon(p, ramp)).override_failure_message(
								"%s plant %s overlaps the apron at %s" % [g.id, row[6], p]).is_greater(radius + apron)


static func _mouth_strip(r: GarageBuilder.Ramp, approach: float) -> PackedVector2Array:
	return TerrainBuilder.strip_rect({
		"a": Vector2(r.start.x, r.start.z) - r.dir * approach,
		"b": Vector2(r.end.x, r.end.z), "half": GarageBuilder.COPING_HALF_M,
	})


static func _distance_to_polygon(p: Vector2, polygon: PackedVector2Array) -> float:
	if Geometry2D.is_point_in_polygon(p, polygon):
		return 0.0
	var distance := INF
	for i in range(polygon.size()):
		var closest := Geometry2D.get_closest_point_to_segment(p, polygon[i], polygon[(i + 1) % polygon.size()])
		distance = minf(distance, p.distance_to(closest))
	return distance


## #216 was a service lane ending at the portal, with no surface stall there.
func test_nac_service_driveway_is_reserved_for_garage_access() -> void:
	var nac := _garage("NAC underground parking")
	var graph := _pack.graph
	var ramp: GarageBuilder.Ramp
	for r in nac.ramps:
		if r.osm_id == NAC_ENTRANCE:
			ramp = r
	assert_object(ramp).is_not_null()
	assert_bool(ramp.buried).is_false()
	var mouth := _mouth_strip(ramp, GarageBuilder.MOUTH_APPROACH_M)
	var mouth_bounds := GarageBuilder._bounds(mouth)
	for lot in ParkingLotBuilder.load_lots(_pack.pack_dir, graph):  # the folder the shared pack came from
		if not lot.bounds.intersects(mouth_bounds):
			continue
		for s in lot.stalls:
			assert_bool(Geometry2D.intersect_polygons(ParkingLotBuilder.stall_corners(s), mouth).is_empty()).is_true()
	var access := GarageBuilder.access_edges(_pack.garages, graph)
	assert_bool(access.has(NAC_DRIVEWAY)).is_true()
	assert_bool(access.has("w275492678.0") and access.has("w275492679.0")).is_true()
	assert_bool(access.has("w466337763.0")).is_true()  # a residential stub before an underground parking lane
	var lanes := LaneGraph.build(graph, _pack.junctions, access)
	var driveway_count := 0
	var connectors := 0
	for path in lanes.paths:
		if path.edge_id == NAC_DRIVEWAY:
			driveway_count += 1
			assert_bool(path.parking_only).is_true()
		elif path.is_connector and path.next.size() == 1 and lanes.paths[path.next[0]].edge_id == NAC_DRIVEWAY:
			connectors += 1
			assert_bool(path.parking_only).is_true()
	assert_int(driveway_count).is_equal(1)
	assert_int(connectors).is_greater(0)


## A ramp can cross a lot even when both endpoints and the stall centre miss the overlap.
func test_corner_overlap_removes_only_the_conflicting_stall() -> void:
	var ramp := GarageBuilder.Ramp.new()
	ramp.start = Vector3(0, 10, 0)
	ramp.end = Vector3(60, 6, 0)
	ramp.dir = Vector2.RIGHT
	var garage := GarageBuilder.Garage.new()
	garage.ramps = [ramp]
	var lot := ParkingLotBuilder.Lot.new()
	lot.bounds = Rect2(25, 5, 10, 10)
	for z: float in [8.0, 12.0]:
		var s := ParkingLotBuilder.Stall.new()
		s.centre = Vector2(30, z)
		s.facing = Vector2.DOWN
		s.width = 2.6
		s.depth = 5.3
		s.index = lot.stalls.size()
		lot.stalls.append(s)
	GarageBuilder.clear_ramps([lot], GarageBuilder.entrance_areas_by_chunk([garage], {}))
	assert_int(lot.stalls.size()).is_equal(1)
	assert_int(lot.stalls[0].index).is_equal(1)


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


class DriveResult:
	var issue: String
	var progress := -INF
	var axle: Vector2
	var heading: Vector2

	func _init(message: String = "") -> void:
		issue = message


# A rear-axle path models low-speed steering. The whole pitched sedan box is checked
# against streamed collision, including its front overhang as it swings through a turn.
class RampDrive:
	const MAX_STEP_M := 0.3
	const SAMPLE_M := 0.2
	const STREET_LEAD_M := 3.0
	const LEVEL_RUNOUT_STEP_M := 1.0
	const LEVEL_RUNOUT_STEPS := 10
	const TURN_STARTS_M := [0.0, -1.0, 1.0, -2.0, 2.0]
	const LANES_M := [0.0, -0.6, 0.6, -1.2, 1.2, -1.8, 1.8]
	const TURN_RADII_SCALE := [1.0, 1.25, 1.5]
	const FIRST_LANDING_TURN_RAD: Array[float] = [0.0]
	const EXTRA_LANDING_TURN_RAD: Array[float] = [0.0, PI / 6.0, PI / 3.0, PI / 2.0]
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
	var garage: GarageBuilder.Garage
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

	## Find clear landing poses in the given direction, or return the furthest failure.
	func drive(g: GarageBuilder.Garage, r: GarageBuilder.Ramp, outbound: bool, all_landings: bool = false) -> Array[DriveResult]:
		ramp = r
		garage = g
		mouth = Vector2(r.start.x, r.start.z)
		exiting = outbound
		var nose_offset := front + wheelbase
		var rear_overhang := length - nose_offset
		var street_lead := STREET_LEAD_M + (rear_overhang if exiting else nose_offset)
		var landing_depth := nose_offset + SAMPLE_M if exiting else wheelbase
		var best := DriveResult.new()
		var landings: Array[DriveResult] = []
		for across: float in LANES_M:
			var side := r.dir.orthogonal() * across
			var start := mouth + side - r.dir * street_lead
			var foot := Vector2(r.end.x, r.end.z) + side
			var path := PackedVector2Array()
			var failure := _line(path, start, foot - r.dir * 2.0, r.dir)
			if failure != null:
				best = _furthest(best, failure, (failure.axle - foot).dot(r.dir))
				continue
			for lead: float in TURN_STARTS_M:
				var at := foot + r.dir * lead
				var landing := path.duplicate()
				failure = _line(landing, foot - r.dir * 2.0, at, r.dir)
				if failure != null:
					best = _furthest(best, failure, (failure.axle - foot).dot(r.dir))
					continue
				var straight := landing.duplicate()
				if r.osm_id != GEORGE_ST_ENTRANCE and _runout(straight, at, r.dir, landing_depth - lead):
					var result := _landing_result(straight)
					if not all_landings:
						return [result]
					_add_landing(landings, result)
				var angle_offsets := EXTRA_LANDING_TURN_RAD if all_landings else FIRST_LANDING_TURN_RAD
				for extra_angle: float in angle_offsets:
					for scale: float in TURN_RADII_SCALE:
						for side_sign: float in [-1.0, 1.0]:
							var turned := _turn(landing, at, r.dir, radius * scale, side_sign, extra_angle)
							if not turned.is_empty():
								var result := _landing_result(turned)
								if not all_landings:
									return [result]
								_add_landing(landings, result)
				failure = DriveResult.new("no sedan turn onto the floor from %s at radius >= %.2f m" % [r.end, radius])
				best = _furthest(best, failure, INF)
		return [best] if landings.is_empty() else landings

	func _add_landing(landings: Array[DriveResult], pose: DriveResult) -> void:
		if not pose.issue.is_empty():
			return
		for existing in landings:
			if existing.axle.is_equal_approx(pose.axle) and existing.heading.is_equal_approx(pose.heading):
				return
		landings.append(pose)

	func _furthest(best: DriveResult, failure: DriveResult, progress: float) -> DriveResult:
		failure.progress = progress
		return failure if progress > best.progress else best

	# Store the inbound tangent with each rear-axle point. Outbound candidates face the
	# other way and are validated from the level to the street once a route is found.
	func _line(path: PackedVector2Array, a: Vector2, b: Vector2, dir: Vector2, on_level: bool = false) -> DriveResult:
		var steps := maxi(1, ceili(a.distance_to(b) / SAMPLE_M))
		for i in range(steps + 1):
			var p := a.lerp(b, float(i) / steps)
			if on_level and not _on_level(p, dir):
				return _failure("sedan leaves the level at %s" % p, p)
			var failure := _sample(path, p, dir)
			if failure != null:
				return failure
		return null

	func _turn(path: PackedVector2Array, start: Vector2, heading: Vector2, turn_radius: float, side: float, extra_angle: float) -> PackedVector2Array:
		var arc := path.duplicate()
		var center := start - heading.orthogonal() * (turn_radius * side)
		var steps := ceili(PI * turn_radius / SAMPLE_M)
		for i in range(1, steps + 1):
			var angle := side * PI * i / steps
			var dir := heading.rotated(angle)
			var p := center + (start - center).rotated(angle)
			if _sample(arc, p, dir) != null:
				break
			var minimum_angle := GEORGE_ST_TURN_RAD if ramp.osm_id == GEORGE_ST_ENTRANCE else PI / 6.0
			if absf(angle) < minimum_angle + extra_angle or _on_ramp(p - dir * (length - wheelbase - front)):
				continue
			var runout := arc.duplicate()
			var runout_m := GEORGE_ST_RUNOUT_M if ramp.osm_id == GEORGE_ST_ENTRANCE else wheelbase
			if _runout(runout, p, dir, runout_m):
				return runout
		return PackedVector2Array()

	func _runout(path: PackedVector2Array, start: Vector2, dir: Vector2, distance: float) -> bool:
		var end := start + dir * distance
		var heading := -dir if exiting else dir
		return _on_level(end, heading) and _line(path, start, end, dir) == null

	func _on_level(axle: Vector2, heading: Vector2) -> bool:
		var side := heading.orthogonal() * (width * 0.5)
		var tail := axle - heading * (length - wheelbase - front)
		var nose := axle + heading * (wheelbase + front)
		for p: Vector2 in [tail - side, tail + side, nose - side, nose + side]:
			if _on_ramp(p) or not garage.contains_floor(p):
				return false
		return true

	## Join two level poses with straight segments and minimum-radius or wider arcs.
	func connects(arrival: DriveResult, departure: DriveResult, with_runout: bool = true) -> bool:
		exiting = false  # The connector samples actual headings, including while reversing.
		for pose: DriveResult in [arrival, departure]:
			if not _on_level(pose.axle, pose.heading) or _sample(PackedVector2Array(), pose.axle, pose.heading) != null:
				return false
		if _join(arrival, departure):
			return true
		if not with_runout:
			return false
		# A landing pose can be too close to the ramp for a turn. Check straight
		# extensions on both sides so the car can use more of the level.
		var arrivals := _level_runouts(arrival, 1.0)
		var departures := _level_runouts(departure, -1.0)
		for i in range(arrivals.size()):
			for j in range(departures.size()):
				if i + j > 0 and _join(arrivals[i], departures[j]):
					return true
		return false

	func _level_runouts(pose: DriveResult, direction: float) -> Array[DriveResult]:
		var options: Array[DriveResult] = [pose]
		var path := PackedVector2Array([pose.axle, pose.heading])
		for i in range(LEVEL_RUNOUT_STEPS):
			var from := options[-1].axle
			var to := from + pose.heading * (direction * LEVEL_RUNOUT_STEP_M)
			if _line(path, from, to, pose.heading, true) != null:
				break
			var landing := DriveResult.new()
			landing.axle = to
			landing.heading = pose.heading
			options.append(landing)
		return options

	func _join(arrival: DriveResult, departure: DriveResult) -> bool:
		for scale: float in TURN_RADII_SCALE:
			var turn_radius := radius * scale
			for side: float in [-1.0, 1.0]:
				if _three_arcs(arrival, departure, turn_radius, side):
					return true
				for end_side: float in [-1.0, 1.0]:
					if _arcs_and_line(arrival, departure, turn_radius, side, end_side):
						return true
		return false

	# Externally tangent circles give exact joins. Taking the short arc at each
	# join can change the direction of travel while keeping the car's heading.
	func _three_arcs(a: DriveResult, b: DriveResult, r: float, side: float) -> bool:
		var first := _circle(a, r, side)
		var last := _circle(b, r, side)
		var span := last - first
		var half := span.length() * 0.5
		if half > 2.0 * r or is_zero_approx(half):
			return false
		var offset := span.normalized().orthogonal() * sqrt(4.0 * r * r - half * half)
		for middle: Vector2 in [first + span * 0.5 + offset, first + span * 0.5 - offset]:
			var join_in := (middle - first).normalized().orthogonal() * -side
			var join_out := (middle - last).normalized().orthogonal() * -side
			var path := PackedVector2Array([a.axle, a.heading])
			if (_level_arc(path, first, a.heading, join_in, r, side)
				and _level_arc(path, middle, join_in, join_out, r, -side)
				and _level_arc(path, last, join_out, b.heading, r, side)):
				return true
		return false

	func _arcs_and_line(a: DriveResult, b: DriveResult, r: float, side: float, end_side: float) -> bool:
		var first := _circle(a, r, side)
		var last := _circle(b, r, end_side)
		var span := last - first
		var offset := (side - end_side) * r
		if span.length() < absf(offset):
			return false
		if span.is_zero_approx():
			var path := PackedVector2Array([a.axle, a.heading])
			return _level_arc(path, first, a.heading, b.heading, r, side)
		for along: float in [-1.0, 1.0]:
			var heading := (span.normalized() * along).rotated(asin(offset / span.length()) * along)
			var start := first + heading.orthogonal() * (r * side)
			var end := last + heading.orthogonal() * (r * end_side)
			var path := PackedVector2Array([a.axle, a.heading])
			if (_level_arc(path, first, a.heading, heading, r, side)
				and _line(path, start, end, heading, true) == null
				and _level_arc(path, last, heading, b.heading, r, end_side)):
				return true
		return false

	func _circle(pose: DriveResult, turn_radius: float, side: float) -> Vector2:
		return pose.axle - pose.heading.orthogonal() * (turn_radius * side)

	func _level_arc(path: PackedVector2Array, center: Vector2, from: Vector2, to: Vector2, r: float, side: float) -> bool:
		var angle := from.angle_to(to)
		var steps := maxi(1, ceili(absf(angle) * r / SAMPLE_M))
		for i in range(1, steps + 1):
			var dir := from.rotated(angle * float(i) / steps)
			var axle := center + dir.orthogonal() * (r * side)
			if not _on_level(axle, dir) or _sample(path, axle, dir) != null:
				return false
		return true

	func _sample(path: PackedVector2Array, p: Vector2, dir: Vector2) -> DriveResult:
		var heading := -dir if exiting else dir
		var heights := _wheel_heights(p, heading)
		if not heights.is_finite():
			return _failure("missing road or floor, or step over %.2f m at %s" % [MAX_STEP_M, p], p)
		if not path.is_empty():
			var last := _wheel_heights(path[-2], -path[-1] if exiting else path[-1])
			var delta := (heights - last).abs()
			var step := maxf(maxf(delta.x, delta.y), maxf(delta.z, delta.w))
			if step > MAX_STEP_M:
				return _failure("step %.3f m at %s (wheels %s to %s)" % [step, p, last, heights], p)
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
			return _failure("sedan hits %s at %s (contact %s)" % [obstacle, center, hit["point"]], p)
		path.append(p)
		path.append(dir)
		return null

	func _failure(issue: String, axle: Vector2) -> DriveResult:
		var result := DriveResult.new(issue)
		result.axle = axle
		return result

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

	func _landing_result(poses: PackedVector2Array) -> DriveResult:
		var result := DriveResult.new()
		result.axle = poses[-2]
		result.heading = -poses[-1] if exiting else poses[-1]
		if exiting:
			var outbound := PackedVector2Array()
			for i in range(poses.size() - 2, -1, -2):
				var failure := _sample(outbound, poses[i], poses[i + 1])
				if failure != null:
					return failure
		return result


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
			var inbound := driver.drive(g, r, false)[0]
			var outbound := driver.drive(g, r, true)[0]
			if not inbound.issue.is_empty() or not outbound.issue.is_empty():
				failures.append("%s n%d inbound [%s] outbound [%s]" % [g.id, r.osm_id, inbound.issue, outbound.issue])
			elif not driver.connects(inbound, outbound) and not _connect_alternative_landings(driver, g, r):
				failures.append("%s n%d no sedan manoeuvre on the level from %s to %s" % [g.id, r.osm_id, inbound.axle, outbound.axle])
			else:
				clear += 1
	print("GARAGE SEDAN %d of %d ramps clear in both directions" % [clear, count])
	for issue in failures:
		print("GARAGE SEDAN ", issue)
	assert_bool(checked_report).override_failure_message("George Street ramp missing from Centretown").is_true()
	assert_int(failures.size()).override_failure_message("\n".join(failures)).is_equal(0)


func _connect_alternative_landings(driver: RampDrive, g: GarageBuilder.Garage, r: GarageBuilder.Ramp) -> bool:
	var arrivals := driver.drive(g, r, false, true)
	var departures := driver.drive(g, r, true, true)
	# Try direct turns between more landing poses before extending each pair.
	for with_runout: bool in [false, true]:
		for arrival in arrivals:
			for departure in departures:
				if driver.connects(arrival, departure, with_runout):
					return true
	return false


## A sedan can still enter and exit the Glebe stadium garage (#204).
func test_glebe_stadium_sedan_can_drive_the_ramp() -> void:
	var pack := SharedPacks.get_pack("code430.ottawa-glebe")
	assert_object(pack).is_not_null()
	for g in pack.garages:
		for r in g.ramps:
			if r.osm_id != 6428409594:
				continue
			var world: Node3D = auto_free(Node3D.new())
			add_child(world)
			var streamer := ChunkStreamer.new()
			streamer.set_process(false)
			world.add_child(streamer)
			streamer.setup(pack, world)
			streamer.build_now(r.start, RoadGeometry.CHUNK_SIZE_M)
			await get_tree().physics_frame
			await get_tree().physics_frame
			var driver := RampDrive.new(world.get_world_3d().direct_space_state, VehicleCatalogue.entry("sedan"))
			assert_str(driver.drive(g, r, false)[0].issue).is_empty()
			assert_str(driver.drive(g, r, true)[0].issue).is_empty()
			return
	assert_bool(false).override_failure_message("Glebe stadium ramp missing from the pinned pack").is_true()


## Follow both outbound wheel lines over the Portage II junction, driveway and ramp seams.
func test_portage_north_driveway_seam() -> void:
	var ramp: GarageBuilder.Ramp
	var portage := _garage("Portage II Garage Maisonneuve")
	for r in portage.ramps:
		if r.osm_id == PORTAGE_NORTH_ENTRANCE:
			ramp = r
	assert_object(ramp).is_not_null()
	_streamer.build_now(ramp.start, RoadGeometry.CHUNK_SIZE_M)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var driver := RampDrive.new(_world.get_world_3d().direct_space_state, VehicleCatalogue.entry("sedan"))
	driver.ramp = ramp
	driver.mouth = Vector2(ramp.start.x, ramp.start.z)
	var largest_step := 0.0
	for across: float in [1.2 - driver.track * 0.5, 1.2 + driver.track * 0.5]:
		var line := driver.mouth + ramp.dir.orthogonal() * across
		var previous := driver._surface(line + ramp.dir * 0.6)
		assert_bool(is_finite(previous)).is_true()
		for i in range(1, 10):
			var at := line + ramp.dir * (0.6 - i * RampDrive.SAMPLE_M)
			var next := driver._surface(at)
			assert_bool(is_finite(next)).override_failure_message("missing driveway surface at %s" % at).is_true()
			largest_step = maxf(largest_step, absf(next - previous))
			previous = next
	print("GARAGE SEAM Portage II north maximum wheel step %.3f m" % largest_step)
	assert_float(largest_step).is_less(RampDrive.MAX_STEP_M)


## Two individually clear poses require a collision-free turn across the same level.
func test_sedan_level_manoeuvre_requires_connected_poses() -> void:
	var origin := Vector3(4000.0, 10.0, 4000.0)
	var center := Vector2(origin.x, origin.z)
	var half := Vector2(15.0, 10.0)
	_add_sedan_fixture_box(origin - Vector3.UP * 0.5, Vector3(half.x * 2.0, 1.0, half.y * 2.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var driver := RampDrive.new(_world.get_world_3d().direct_space_state, VehicleCatalogue.entry("sedan"))
	driver.garage = GarageBuilder.Garage.new()
	driver.garage.outer = PackedVector2Array([
		center - half, center + Vector2(half.x, -half.y),
		center + half, center + Vector2(-half.x, half.y),
	])
	driver.ramp = GarageBuilder.Ramp.new()
	driver.ramp.start = origin - Vector3.RIGHT * (half.x + 2.0)
	driver.ramp.end = origin - Vector3.RIGHT * half.x
	driver.ramp.dir = Vector2.RIGHT
	driver.mouth = Vector2(driver.ramp.start.x, driver.ramp.start.z)
	var arrival := DriveResult.new()
	arrival.axle = center - Vector2.RIGHT * 4.0
	arrival.heading = Vector2.RIGHT
	var departure := DriveResult.new()
	departure.axle = center + Vector2.RIGHT * 4.0
	departure.heading = Vector2.LEFT
	assert_bool(driver.connects(arrival, departure)).is_true()

	_add_sedan_fixture_box(origin + Vector3.UP * 1.5, Vector3(0.5, 3.0, half.y * 2.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(driver.connects(arrival, arrival)).is_true()
	assert_bool(driver.connects(departure, departure)).is_true()
	assert_bool(driver.connects(arrival, departure)).is_false()


func _add_sedan_fixture_box(at: Vector3, size: Vector3) -> void:
	var body := auto_free(StaticBody3D.new()) as StaticBody3D
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	body.position = at
	_world.add_child(body)
