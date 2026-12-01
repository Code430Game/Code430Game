extends GdUnitTestSuite
## Flood the floor at 0.5 m resolution with every stall occupied, as in the reach probe.
## Stamp the obstacles into the grid first so large garages can run in the regular suite.

const PACKS := [
	"code430.ottawa-centretown", "code430.ottawa-glebe", "code430.ottawa-hintonburg",
]
const STEP := 0.5
const HALF_CAR := 1.2
const FOOT_SEARCH_M := 6.0
const RAMP_HEIGHT_CLEAR_M := 2.5
const NEIGHBOURS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
# Les Suites has a pinch in its outline between the ramp pocket and the main floor.
const G83_MAIN_FLOOR := Vector2(515.58, -679.89)


class FloorGrid:
	var origin: Vector2
	var size: Vector2i
	var free := PackedByteArray()

	func _init(outline: PackedVector2Array) -> void:
		var bounds := _bounds(outline)
		origin = bounds.position
		size = Vector2i((bounds.size / STEP).ceil()) + Vector2i.ONE
		free.resize(size.x * size.y)
		for y in range(size.y):
			for x in range(size.x):
				if Geometry2D.is_point_in_polygon(origin + Vector2(x, y) * STEP, outline):
					free[y * size.x + x] = 1
		for i in range(outline.size()):
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			var area := _cells_in(Rect2(a, Vector2.ZERO).expand(b).grow(HALF_CAR))
			for y in range(area.position.y, area.end.y):
				for x in range(area.position.x, area.end.x):
					var p := origin + Vector2(x, y) * STEP
					if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < HALF_CAR:
						free[y * size.x + x] = 0

	## Block the cells where the car would touch an occupied stall.
	func block_stall(stall: ParkingLotBuilder.Stall) -> void:
		var side := Vector2(-stall.facing.y, stall.facing.x)
		var half := Vector2(stall.width, stall.depth) * 0.5
		var area := _cells_in(_bounds(ParkingLotBuilder.stall_corners(stall)).grow(HALF_CAR))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var delta := origin + Vector2(x, y) * STEP - stall.centre
				var local := Vector2(delta.dot(side), delta.dot(stall.facing)).abs()
				if (local - half).max(Vector2.ZERO).length_squared() < HALF_CAR * HALF_CAR:
					free[y * size.x + x] = 0

	## Block the car's clearance around a square column.
	func block_column(p: Vector2) -> void:
		var half := Vector2.ONE * (GarageBuilder.COLUMN_HALF_M + HALF_CAR)
		var area := _cells_in(Rect2(p - half, half * 2.0))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var delta := (origin + Vector2(x, y) * STEP - p).abs()
				if delta.x < half.x and delta.y < half.y:
					free[y * size.x + x] = 0

	## Find the free cell nearest the ramp foot.
	func entry(foot: Vector3) -> int:
		var p := Vector2(foot.x, foot.z)
		var reach := Vector2.ONE * FOOT_SEARCH_M
		var area := _cells_in(Rect2(p - reach, reach * 2.0))
		var best := -1
		var best_d := FOOT_SEARCH_M * FOOT_SEARCH_M
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var d := p.distance_squared_to(origin + Vector2(x, y) * STEP)
				if free[y * size.x + x] != 0 and d < best_d:
					best = y * size.x + x
					best_d = d
		return best

	## Visit the free cells connected to the ramp feet.
	func flood(pending: Array[int]) -> PackedByteArray:
		var seen := PackedByteArray()
		seen.resize(free.size())
		while not pending.is_empty():
			var index: int = pending.pop_back()
			if index < 0 or seen[index] != 0:
				continue
			seen[index] = 1
			@warning_ignore("integer_division")
			var cell := Vector2i(index % size.x, index / size.x)
			for d: Vector2i in NEIGHBOURS:
				var i := _index(cell + d)
				if i >= 0 and free[i] != 0 and seen[i] == 0:
					pending.append(i)
		return seen

	## The test point sits in the aisle in front of the stall.
	func approach(stall: ParkingLotBuilder.Stall) -> int:
		var p := stall.centre - stall.facing * (stall.depth * 0.5 + HALF_CAR + STEP)
		return at(p)

	## Get the grid cell nearest a floor point.
	func at(p: Vector2) -> int:
		return _index(Vector2i(((p - origin) / STEP).round()))

	func _cells_in(bounds: Rect2) -> Rect2i:
		var lo := Vector2i(((bounds.position - origin) / STEP).floor())
		var hi := Vector2i(((bounds.end - origin) / STEP).ceil()) + Vector2i.ONE
		return Rect2i(lo, hi - lo).intersection(Rect2i(Vector2i.ZERO, size))

	func _index(cell: Vector2i) -> int:
		if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
			return -1
		return cell.y * size.x + cell.x

	static func _bounds(poly: PackedVector2Array) -> Rect2:
		var bounds := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			bounds = bounds.expand(p)
		return bounds


## Each Ottawa garage floor has accessible parking and stays clear of every ramp.
func test_ottawa_garages_reach_their_stalls() -> void:
	for id: String in PACKS:
		var garages := GarageBuilder.load_garages(PackLocator.find_pack(id), null)
		var count := 0
		for g in garages:
			if g.tier == "garage" and g.outer.size() >= 3:
				_check_garage(g, garages, id, 0.90)
				count += 1
		assert_int(count).override_failure_message("%s has no garage floors" % id).is_greater(0)


## A ramp entering the short side continues along the rectangle.
func test_ramp_on_short_side_reaches_every_stall() -> void:
	var g := _garage("short side", Rect2(0, 0, 78, 42), Vector3(-15, 14, 15), Vector3(4, 10, 15))
	var garages: Array[GarageBuilder.Garage] = [g]
	GarageBuilder.layout_garages(garages)
	assert_that(g.lot.stall_dir).is_equal(Vector2.RIGHT)
	_check_garage(g, garages, "rectangle", 1.0)


## A ramp entering the long side turns the aisle grid with it.
func test_ramp_on_long_side_reaches_every_stall() -> void:
	var g := _garage("long side", Rect2(0, 0, 78, 42), Vector3(37, 14, -15), Vector3(37, 10, 4))
	var garages: Array[GarageBuilder.Garage] = [g]
	GarageBuilder.layout_garages(garages)
	assert_that(g.lot.stall_dir).is_equal(Vector2.DOWN)
	_check_garage(g, garages, "rectangle", 1.0)


## Adding the neighbour must clear stalls from both its ramp and its landing.
func test_crossing_ramp_and_landing_remove_stalls_on_the_other_floor() -> void:
	var g := _garage("crossed floor", Rect2(0, 0, 78, 42), Vector3(-15, 14, 15), Vector3(4, 10, 15))
	var other := _garage("crossing ramp", Rect2(46, 19, 30, 50), Vector3(54, 14, -15), Vector3(54, 10, 23))
	var ramp := other.ramps[0]
	GarageBuilder.layout_garages([g])
	var ramp_hits := 0
	var landing_hits := 0
	for stall in g.lot.stalls:
		var corners := ParkingLotBuilder.stall_corners(stall)
		ramp_hits += int(_overlaps_ramp(corners, g.floor_y, ramp))
		landing_hits += int(_overlaps_landing(corners, g.floor_y, ramp))
	assert_int(ramp_hits).is_greater(0)
	assert_int(landing_hits).is_greater(0)
	var both: Array[GarageBuilder.Garage] = [g, other]
	GarageBuilder.layout_garages(both)
	_check_garage(g, both, "overlap", 1.0)
	_check_garage(other, both, "overlap", 1.0)
	var stalls := g.lot.stalls.duplicate()
	GarageBuilder.layout_garages(both)
	assert_int(g.lot.stalls.size()).is_equal(stalls.size())
	for i in range(stalls.size()):
		assert_int(g.lot.stalls[i].index).is_equal(i)
		assert_that(g.lot.stalls[i].centre).is_equal(stalls[i].centre)


func _check_garage(g: GarageBuilder.Garage, garages: Array[GarageBuilder.Garage], source: String, minimum: float) -> void:
	var feet := PackedStringArray()
	for r in g.ramps:
		feet.append("x %.2f, y %.2f, z %.2f" % [r.end.x, r.end.y, r.end.z])
	var label := "%s %s, ramp feet %s" % [source, g.id, " / ".join(feet)]
	assert_object(g.lot).override_failure_message("%s, reachable 0 of 0, has no lot" % label).is_not_null()
	if g.lot == null:
		return
	var grid := FloorGrid.new(g.outer)
	for stall in g.lot.stalls:
		grid.block_stall(stall)
	for p in g.columns:
		grid.block_column(p)
	var starts: Array[int] = []
	for r in g.ramps:
		starts.append(grid.entry(r.end))
	var seen := grid.flood(starts.duplicate())
	var reached := 0
	for stall in g.lot.stalls:
		var index := grid.approach(stall)
		if index >= 0 and seen[index] != 0:
			reached += 1
	var total := g.lot.stalls.size()
	var message := "%s, reachable %d of %d" % [label, reached, total]
	if source == "code430.ottawa-centretown" and g.id == "g83":
		var bare := FloorGrid.new(g.outer)
		var main_floor := bare.at(G83_MAIN_FLOOR)
		var bare_seen := bare.flood([bare.entry(g.ramps[0].end)])
		assert_bool(main_floor >= 0 and bare.free[main_floor] != 0 and bare_seen[main_floor] == 0).override_failure_message(
			"%s, the mapped pinch no longer separates the ramp from the main floor" % message).is_true()
		assert_int(reached).override_failure_message(message).is_equal(total)
	else:
		assert_int(total).override_failure_message(message).is_greater(0)
		assert_int(reached).override_failure_message(message).is_greater_equal(ceili(total * minimum))
	if not starts.is_empty():
		var from_first := grid.flood([starts[0]])
		for start in starts:
			assert_bool(start >= 0 and from_first[start] != 0).override_failure_message("%s, a ramp cannot join the main aisle" % message).is_true()
	for stall in g.lot.stalls:
		var corners := ParkingLotBuilder.stall_corners(stall)
		for other in garages:
			for r in other.ramps:
				if _overlaps_ramp(corners, g.floor_y, r) or _overlaps_landing(corners, g.floor_y, r):
					assert_bool(false).override_failure_message("%s, stall %d overlaps a ramp or landing of %s" % [message, stall.index, other.id]).is_true()


static func _garage(id: String, bounds: Rect2, start: Vector3, end: Vector3) -> GarageBuilder.Garage:
	var g := GarageBuilder.Garage.new()
	g.id = id
	g.tier = "garage"
	g.floor_y = end.y
	g.ceiling_y = end.y + 3.0
	g.outer = PackedVector2Array([bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	g.lot = ParkingLotBuilder.Lot.new()
	g.lot.bounds = bounds
	var r := GarageBuilder.Ramp.new()
	r.start = start
	r.end = end
	r.dir = Vector2(end.x - start.x, end.z - start.z).normalized()
	g.ramps.append(r)
	return g


static func _overlaps_ramp(stall: PackedVector2Array, y: float, r: GarageBuilder.Ramp) -> bool:
	var a := Vector2(r.start.x, r.start.z)
	var b := Vector2(r.end.x, r.end.z)
	var ab := b - a
	if ab.is_zero_approx():
		return false
	for overlap in _overlap_strip(stall, a, b, r.dir):
		var low := INF
		var high := -INF
		for p: Vector2 in overlap:
			var t := (p - a).dot(ab) / ab.length_squared()
			var ramp_y := lerpf(r.start.y, r.end.y, t)
			low = minf(low, ramp_y)
			high = maxf(high, ramp_y)
		if low <= y + RAMP_HEIGHT_CLEAR_M and high >= y - RAMP_HEIGHT_CLEAR_M:
			return true
	return false


static func _overlaps_landing(stall: PackedVector2Array, y: float, r: GarageBuilder.Ramp) -> bool:
	if absf(r.end.y - y) > RAMP_HEIGHT_CLEAR_M:
		return false
	var foot := Vector2(r.end.x, r.end.z)
	return not _overlap_strip(stall, foot, foot + r.dir * GarageBuilder.LANDING_M, r.dir).is_empty()


static func _overlap_strip(stall: PackedVector2Array, a: Vector2, b: Vector2, dir: Vector2) -> Array[PackedVector2Array]:
	var side := Vector2(-dir.y, dir.x) * (GarageBuilder.RAMP_WIDTH_M * 0.5 + GarageBuilder.WALL_M)
	var strip := PackedVector2Array([a - side, b - side, b + side, a + side])
	if not FloorGrid._bounds(stall).intersects(FloorGrid._bounds(strip)):
		return []
	return Geometry2D.intersect_polygons(stall, strip)
