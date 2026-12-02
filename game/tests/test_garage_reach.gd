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
# Probe the main floor beyond the former pinch at Les Suites.
const LES_SUITES_ENTRANCE := 9993534731
const LES_SUITES_MAIN_FLOOR := Vector2(515.58, -679.89)
const LES_SUITES_COURTYARD := Vector2(498.02, -672.51)


class FloorGrid:
	var origin: Vector2
	var size: Vector2i
	var free := PackedByteArray()
	## Cells close enough to a floor edge or wall that a link from them can pass nearer than
	## the car's clearance at its midpoint (HALF_CAR + STEP / 2): links from these are checked.
	var near := PackedByteArray()
	var _floor: PackedVector2Array
	var _walls: Array[PackedVector2Array]

	func _init(outline: PackedVector2Array, walls: Array[PackedVector2Array] = []) -> void:
		_floor = outline
		_walls = walls
		var bounds := _bounds(outline)
		origin = bounds.position
		size = Vector2i((bounds.size / STEP).ceil()) + Vector2i.ONE
		free.resize(size.x * size.y)
		near.resize(size.x * size.y)
		for y in range(size.y):
			for x in range(size.x):
				if Geometry2D.is_point_in_polygon(origin + Vector2(x, y) * STEP, outline):
					free[y * size.x + x] = 1
		for i in range(outline.size()):
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			_block_edge(a, b)
		# Retaining walls are narrower than the car's clearance from their edges.
		for wall in walls:
			for i in range(wall.size()):
				_block_edge(wall[i], wall[(i + 1) % wall.size()])

	func _block_edge(a: Vector2, b: Vector2) -> void:
		var reach := HALF_CAR + STEP * 0.5
		var area := _cells_in(Rect2(a, Vector2.ZERO).expand(b).grow(reach))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var p := origin + Vector2(x, y) * STEP
				var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
				if d < HALF_CAR:
					free[y * size.x + x] = 0
				elif d < reach:
					near[y * size.x + x] = 1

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

	## Find the nearest free cell a car can reach from the ramp foot.
	func entry(foot: Vector3) -> int:
		var p := Vector2(foot.x, foot.z)
		if not Geometry2D.is_point_in_polygon(p, _floor):
			return -1
		var reach := Vector2.ONE * FOOT_SEARCH_M
		var area := _cells_in(Rect2(p - reach, reach * 2.0))
		var best := -1
		var best_d := FOOT_SEARCH_M * FOOT_SEARCH_M
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var q := origin + Vector2(x, y) * STEP
				var d := p.distance_squared_to(q)
				if free[y * size.x + x] != 0 and d < best_d and _entry_path_clear(p, q):
					best = y * size.x + x
					best_d = d
		return best

	func _entry_path_clear(p: Vector2, q: Vector2) -> bool:
		if not GarageBuilder._clear_segment_of_edges(p, q, _floor, HALF_CAR):
			return false
		for wall in _walls:
			if Geometry2D.is_point_in_polygon(p, wall) or not GarageBuilder._clear_segment_of_edges(p, q, wall, HALF_CAR):
				return false
		return true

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
				if i < 0 or free[i] == 0 or seen[i] != 0:
					continue
				# Both ends can clear an edge or wall while the link between them doesn't
				# (a gap between two wall tips): check the segment like the ramp-foot seeding.
				if (near[index] != 0 or near[i] != 0) and not _entry_path_clear(origin + Vector2(cell) * STEP, origin + Vector2(cell + d) * STEP):
					continue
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
				_check_garage(g, garages, id)
				count += 1
		assert_int(count).override_failure_message("%s has no garage floors" % id).is_greater(0)


## A ramp entering the short side continues along the rectangle.
func test_ramp_on_short_side_reaches_every_stall() -> void:
	var g := _garage("short side", Rect2(0, 0, 78, 42), Vector3(-15, 14, 15), Vector3(4, 10, 15))
	var garages: Array[GarageBuilder.Garage] = [g]
	GarageBuilder.layout_garages(garages)
	assert_that(g.lot.stall_dir).is_equal(Vector2.RIGHT)
	assert_int(g.lot.stalls.size()).is_equal(96)
	_check_garage(g, garages, "rectangle")


## A ramp entering the long side turns the aisle grid with it.
func test_ramp_on_long_side_reaches_every_stall() -> void:
	var g := _garage("long side", Rect2(0, 0, 78, 42), Vector3(37, 14, -15), Vector3(37, 10, 4))
	var garages: Array[GarageBuilder.Garage] = [g]
	GarageBuilder.layout_garages(garages)
	assert_that(g.lot.stall_dir).is_equal(Vector2.DOWN)
	assert_int(g.lot.stalls.size()).is_equal(88)
	_check_garage(g, garages, "rectangle")


## A notch in the middle of the stall's rear edge removes it even with four clear corners.
func test_stall_rear_edge_must_clear_a_notch() -> void:
	var g := _garage("notch", Rect2(0, 0, 78, 42), Vector3(-15, 14, 15), Vector3(4, 10, 15))
	var centre := Vector2(30, 9.1)
	GarageBuilder.layout_garages([g])
	var target: ParkingLotBuilder.Stall
	for stall in g.lot.stalls:
		if stall.centre.is_equal_approx(centre):
			target = stall
			break
	assert_object(target).is_not_null()
	if target == null:
		return
	# The first notch crosses the rear edge. The second leaves only 0.25 m behind it.
	for depth: float in [7.2, 6.2]:
		g.outer = PackedVector2Array([
			Vector2(0, 0), Vector2(29.8, 0), Vector2(29.8, depth), Vector2(30.2, depth),
			Vector2(30.2, 0), Vector2(78, 0), Vector2(78, 42), Vector2(0, 42),
		])
		for corner in ParkingLotBuilder.stall_corners(target):
			assert_bool(GarageBuilder._inside_floor(corner, g.outer, GarageBuilder.STALL_EDGE_CLEAR_M)).is_true()
		GarageBuilder.layout_garages([g])
		for stall in g.lot.stalls:
			assert_bool(stall.centre.is_equal_approx(centre)).is_false()


## A car cannot jump from a narrow ramp pocket into a wing across the gap.
func test_ramp_foot_cannot_seed_the_other_side_of_a_gap() -> void:
	var bounds := Rect2(-1.1, -2.0, 13.1, 20.0)
	var floor := PackedVector2Array([
		Vector2(-1.1, -2), Vector2(1.1, -2), Vector2(1.1, 10), Vector2(3.55, 10),
		Vector2(3.55, -2), Vector2(12, -2), Vector2(12, 18), Vector2(-1.1, 18),
	])
	var network := GarageBuilder.AisleNetwork.new(floor, bounds, [])
	var wing := Vector2i(4, 0)
	assert_bool(network.grid.is_point_solid(wing)).is_false()
	assert_that(network.entry(Vector2.ZERO)).is_equal(network.grid.region.end)
	assert_that(network.entry(Vector2(wing) * GarageBuilder.AISLE_GRID_M)).is_equal(wing)
	var flood := FloorGrid.new(floor)
	assert_int(flood.entry(Vector3.ZERO)).is_equal(-1)
	assert_int(flood.entry(Vector3(7.8, 0, 0))).is_greater_equal(0)


## Two wall tips 2.38 m apart: the grid points either side of the gap clear the car by
## about 1.216 m, but the link between them passes 1.19 m from both tips (CodeRabbit on #198).
func test_flood_does_not_link_through_a_gap_narrower_than_the_car() -> void:
	var floor := PackedVector2Array([Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10), Vector2(-10, 10)])
	var walls: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0.2, 1.19), Vector2(0.3, 1.19), Vector2(0.3, 10), Vector2(0.2, 10)]),
		PackedVector2Array([Vector2(0.2, -10), Vector2(0.3, -10), Vector2(0.3, -1.19), Vector2(0.2, -1.19)]),
	]
	var grid := FloorGrid.new(floor, walls)
	var left := grid.at(Vector2(0, 0))
	var right := grid.at(Vector2(0.5, 0))
	assert_int(grid.free[left]).override_failure_message("the point left of the gap should clear the car").is_equal(1)
	assert_int(grid.free[right]).override_failure_message("the point right of the gap should clear the car").is_equal(1)
	var seen := grid.flood([grid.at(Vector2(-5, 0))])
	assert_int(seen[left]).is_equal(1)
	assert_int(seen[grid.at(Vector2(5, 0))]).override_failure_message("the flood passed through a gap narrower than the car").is_equal(0)


## Walls cross the receiving floor even where the descending ramp runs far below it.
func test_descending_ramp_walls_block_stalls_and_routes() -> void:
	var g := _garage("receiving floor", Rect2(0, 0, 78, 42), Vector3(-15, 14, 15), Vector3(4, 10, 15))
	var other := _garage("lower floor", Rect2(46, 40, 30, 50), Vector3(54, 14, -15), Vector3(54, 2, 46))
	var both: Array[GarageBuilder.Garage] = [g, other]
	var crossing := other.ramps[0]
	GarageBuilder.layout_garages([g])
	var low_hits := 0
	for stall in g.lot.stalls:
		var corners := ParkingLotBuilder.stall_corners(stall)
		if FloorGrid._bounds(corners).position.y > 20.0 and _overlaps_ramp(corners, g.floor_y, crossing):
			low_hits += 1
			assert_bool(GarageBuilder._stall_fits(g, stall, GarageBuilder._ramp_clearances(g, both))).is_false()
	assert_int(low_hits).is_greater(0)

	var walls := GarageBuilder.ramp_walls_at_floor(g, both)
	var network := GarageBuilder.AisleNetwork.new(g.outer, g.lot.bounds, walls)
	var entry := network.entry(Vector2(4, 15))
	assert_bool(network.grid.region.has_point(entry)).is_true()
	if network.grid.region.has_point(entry):
		network.open_lanes([entry])
		assert_bool(network.join(Vector2i(30, 20))).is_true()
		assert_bool(network.grid.is_point_solid(Vector2i(42, 4))).is_false()
		assert_bool(network.grid.is_point_solid(Vector2i(50, 20))).is_false()
		assert_bool(network.join(Vector2i(50, 20))).is_false()
	var grid := FloorGrid.new(g.outer, walls)
	var seen := grid.flood([grid.entry(g.ramps[0].end)])
	assert_int(grid.free[grid.at(Vector2(51, 32))]).is_equal(0)
	assert_int(grid.free[grid.at(Vector2(54, 5.5))]).is_equal(1)
	assert_int(seen[grid.at(Vector2(65, 32))]).is_equal(0)

	GarageBuilder.layout_garages(both)
	_check_garage(g, both, "descending ramp")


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
	_check_garage(g, both, "overlap")
	_check_garage(other, both, "overlap")
	var stalls := g.lot.stalls.duplicate()
	GarageBuilder.layout_garages(both)
	assert_int(g.lot.stalls.size()).is_equal(stalls.size())
	for i in range(stalls.size()):
		assert_int(g.lot.stalls[i].index).is_equal(i)
		assert_that(g.lot.stalls[i].centre).is_equal(stalls[i].centre)


func _check_garage(g: GarageBuilder.Garage, garages: Array[GarageBuilder.Garage], source: String) -> void:
	var feet := PackedStringArray()
	for r in g.ramps:
		feet.append("x %.2f, y %.2f, z %.2f" % [r.end.x, r.end.y, r.end.z])
	var label := "%s %s, ramp feet %s" % [source, g.id, " / ".join(feet)]
	assert_object(g.lot).override_failure_message("%s, reachable 0 of 0, has no lot" % label).is_not_null()
	if g.lot == null:
		return
	var walls := GarageBuilder.ramp_walls_at_floor(g, garages)
	walls.append_array(g.holes)
	var grid := FloorGrid.new(g.outer, walls)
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
	assert_int(total).override_failure_message(message).is_greater(0)
	assert_int(reached).override_failure_message(message).is_equal(total)
	if source == "code430.ottawa-centretown" and g.ramps[0].osm_id == LES_SUITES_ENTRANCE:
		var main_floor := grid.at(LES_SUITES_MAIN_FLOOR)
		assert_bool(main_floor >= 0 and seen[main_floor] != 0).override_failure_message(
			"%s, the ramp must reach the main floor with every stall occupied" % message).is_true()
		assert_bool(g.contains_floor(LES_SUITES_COURTYARD)).is_false()
		for part in g.floor_parts:
			assert_bool(Geometry2D.is_point_in_polygon(LES_SUITES_COURTYARD, part)).is_false()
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
		var wall_top := r.start.y + GarageBuilder.RAMP_WALL_TOP_M
		if low <= y + RAMP_HEIGHT_CLEAR_M and (wall_top >= y or high >= y - RAMP_HEIGHT_CLEAR_M):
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
