class_name GarageBuilder
extends RefCounted
## Underground garages from parking.v0.json's `garages` (add-underground-parking).
##
## Every entrance gets a ramp down from the end of its driveway, cut into the terrain (holes,
## like the underpasses), with retaining walls up to the street and a coping that hides the
## cut's ragged edge. A `door` garage ends its ramp at a closed roll-up door in a concrete
## portal. A `garage` garage opens into one level under its footprint: floor, ceiling, walls
## (open where the ramps come in), columns at stall backs, light strips and stall lines; its stalls
## become a ParkingLotBuilder.Lot at floor height so ParkedCars fills them like any lot.

const RAMP_WIDTH_M := 6.0
const WALL_M := 0.3
const RAMP_WALL_TOP_M := 0.25
const COPING_M := 3.2  # coping strip past the wall top, over the terrain cut's edge
const HOLE_PAD_M := 0.8  # the cut's edge lies this far past the ramp's side: behind the wall, under the coping
const DOOR_W_M := 4.6
const DOOR_H_M := 2.6
const PORTAL_ABOVE_M := 0.9  # portal wall rises this far above the street
const CELL_M := 2.0  # ceiling cells
const COLUMN_HALF_M := 0.3
const COLUMN_STALL_STEP := 3
const LIGHT_GRID_M := 8.0
const STALL_WIDTH_M := 2.6
const STALL_DEPTH_M := 5.3
const STALL_EDGE_CLEAR_M := 0.4
const AISLE_M := 6.5
const LANDING_M := 12.0  # kept clear past a ramp's foot: room to drive off it and turn into an aisle
const MODULE_M := STALL_DEPTH_M * 2.0 + AISLE_M  # one aisle with a row of stalls each side
const AISLE_CAR_HALF_M := 1.2
const AISLE_GRID_CLEAR_M := 1.55  # leave room between the sampled route and the wall
const AISLE_GRID_ROWS := 13  # odd so every module has a cell at its aisle centre
const AISLE_GRID_M := Vector2(STALL_WIDTH_M * 0.5, MODULE_M / AISLE_GRID_ROWS)
const AISLE_ENTRY_SEARCH_M := 6.0
const AISLE_PARKING_COST := 12.0  # route along aisles before cutting across a parking row
const RAMP_STALL_CLEAR_M := 1.0  # clear the ramp wall and leave room beside it
const RAMP_DRIVING_HEIGHT_M := 2.5
const RAMP_TOP_M := 4.0  # level_at: the top of a ramp still counts as the street
const LEVEL_BELOW_CEILING_M := 0.5  # level_at: a body this far under the ceiling is on the level (the street can be 0.3 m above it)
const FLOOR_COLOR := Color(0.33, 0.33, 0.33)
const WALL_COLOR := Color(0.55, 0.55, 0.53)
const CEILING_COLOR := Color(0.42, 0.42, 0.41)
const COLUMN_COLOR := Color(0.6, 0.6, 0.58)
const DOOR_COLOR := Color(0.36, 0.38, 0.4)
const SLAT_COLOR := Color(0.3, 0.32, 0.34)
const LINE_COLOR := Color(0.85, 0.85, 0.8)
const LIGHT_COLOR := Color(1.0, 0.97, 0.88)
const SIGN_BLUE := Color(0.08, 0.3, 0.75)
const SIGN_M := 1.2  # the P sign's panel
const CLEARANCE_M := 2.3  # the clearance bar's underside above the street
const RAMP_LIGHT_FIRST_M := 3.0
const RAMP_LIGHT_STEP_M := 5.0
const RAMP_LIGHT_Y_M := 2.0  # above the ramp floor


class Ramp:
	extends RefCounted
	var start: Vector3  # at the street, the driveway's end
	var end: Vector3  # at the garage floor or the door
	var dir: Vector2


class Garage:
	extends RefCounted
	var id: String
	var tier: String  # "door" | "garage"
	var name: String
	var floor_y: float
	var ceiling_y: float
	var outer := PackedVector2Array()
	var ramps: Array[Ramp] = []
	var lot: ParkingLotBuilder.Lot  # garage tier only: the stalls, at floor height
	var columns := PackedVector2Array()  # where stall backs meet, every few stalls
	var lights := PackedVector2Array()  # over the aisles


## Floor in aisle coordinates. Search the walls and favour the open strips when joining aisles
## that the outline cuts off. Reserve a full aisle's width where the route crosses parking rows.
class AisleNetwork:
	var grid := AStarGrid2D.new()
	var lanes: Dictionary[Vector2i, bool] = {}  # cell -> joined to the main ramp
	var connectors := PackedVector2Array()
	var root: Vector2i
	var _floor: PackedVector2Array
	var _walls: Array[PackedVector2Array]

	func _init(floor: PackedVector2Array, bounds: Rect2, walls: Array[PackedVector2Array]) -> void:
		_floor = floor
		_walls = walls
		var lo := Vector2i((bounds.position / AISLE_GRID_M).ceil())
		var hi := Vector2i((bounds.end / AISLE_GRID_M).floor())
		grid.region = Rect2i(lo, (hi - lo + Vector2i.ONE).max(Vector2i.ZERO))
		grid.cell_size = AISLE_GRID_M
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
		grid.update()
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var cell := Vector2i(x, y)
				if not GarageBuilder._inside_floor(Vector2(cell) * AISLE_GRID_M, floor, AISLE_GRID_CLEAR_M):
					grid.set_point_solid(cell)
		# The cell margin protects the links too. If a wall is within 1.2 m of a
		# link, it is within 1.55 m of at least one of that link's endpoints.
		for wall in walls:
			var area := GarageBuilder._bounds(wall).grow(AISLE_GRID_CLEAR_M)
			var first := Vector2i((area.position / AISLE_GRID_M).ceil()).max(lo)
			var last := Vector2i((area.end / AISLE_GRID_M).floor()).min(hi)
			for y in range(first.y, last.y + 1):
				for x in range(first.x, last.x + 1):
					var cell := Vector2i(x, y)
					var p := Vector2(cell) * AISLE_GRID_M
					if Geometry2D.is_point_in_polygon(p, wall) or not GarageBuilder._clear_of_edges(p, wall, AISLE_GRID_CLEAR_M):
						grid.set_point_solid(cell)

	## Find the closest floor cell a car can drive to from the ramp foot.
	func entry(foot: Vector2) -> Vector2i:
		if not Geometry2D.is_point_in_polygon(foot, _floor):
			return grid.region.end
		var reach := Vector2.ONE * AISLE_ENTRY_SEARCH_M
		var lo := Vector2i(((foot - reach) / AISLE_GRID_M).floor()).max(grid.region.position)
		var hi := Vector2i(((foot + reach) / AISLE_GRID_M).ceil()).min(grid.region.end - Vector2i.ONE)
		var best := grid.region.end
		var best_d := AISLE_ENTRY_SEARCH_M * AISLE_ENTRY_SEARCH_M
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var cell := Vector2i(x, y)
				var p := Vector2(cell) * AISLE_GRID_M
				var d := foot.distance_squared_to(p)
				if d < best_d and not grid.is_point_solid(cell) and clears_walls(foot, p, AISLE_CAR_HALF_M) and GarageBuilder._clear_segment_of_edges(foot, p, _floor, AISLE_CAR_HALF_M):
					best = cell
					best_d = d
		return best

	## Check the car's swept width against the retaining walls.
	func clears_walls(a: Vector2, b: Vector2, clearance: float) -> bool:
		var bounds := Rect2(a, Vector2.ZERO).expand(b).grow(clearance)
		for wall in _walls:
			if not bounds.intersects(GarageBuilder._bounds(wall)):
				continue
			if Geometry2D.is_point_in_polygon(a, wall) or not GarageBuilder._clear_segment_of_edges(a, b, wall, clearance):
				return false
		return true

	## Open the longitudinal aisles and the perpendicular strips through the landings.
	func open_lanes(entries: Array[Vector2i]) -> void:
		root = entries[0]
		var half := AISLE_M * 0.5 - AISLE_GRID_CLEAR_M
		for y in range(grid.region.position.y, grid.region.end.y):
			var longitudinal := mini(posmod(y, AISLE_GRID_ROWS), posmod(-y, AISLE_GRID_ROWS)) * AISLE_GRID_M.y <= half
			for x in range(grid.region.position.x, grid.region.end.x):
				var cell := Vector2i(x, y)
				if grid.is_point_solid(cell):
					continue
				var cross := false
				for at in entries:
					if absi(x - at.x) * AISLE_GRID_M.x <= half:
						cross = true
						break
				if longitudinal or cross:
					lanes[cell] = false
				else:
					grid.set_point_weight_scale(cell, AISLE_PARKING_COST)
		_flood([root])
		for at in entries:
			join(at)

	## Join an aisle section to the ramp, cutting across rows only where the route needs it.
	func join(to: Vector2i) -> bool:
		if lanes.get(to, false):
			return true
		if not grid.region.has_point(to) or grid.is_point_solid(to):
			return false
		var opened: Array[Vector2i] = []
		for cell in grid.get_id_path(root, to):
			if not lanes.has(cell):
				connectors.append(Vector2(cell) * AISLE_GRID_M)
				grid.set_point_weight_scale(cell, 1.0)
			if not lanes.get(cell, false):
				lanes[cell] = false
				opened.append(cell)
		_flood(opened)
		return lanes.get(to, false)

	func _flood(pending: Array[Vector2i]) -> void:
		while not pending.is_empty():
			var cell: Vector2i = pending.pop_back()
			if lanes.get(cell, true):
				continue
			lanes[cell] = true
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if not lanes.get(cell + d, true):
					pending.append(cell + d)


## Reads garages and lays out their stalls once all the ramps are known.
static func load_garages(pack_dir: String, graph: RoadGraph, layout: bool = true) -> Array[Garage]:
	var out: Array[Garage] = []
	var path := pack_dir.path_join("parking.v0.json")
	if not FileAccess.file_exists(path):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return out
	for d: Dictionary in data.get("garages", []):
		var g := Garage.new()
		g.id = str(d["id"])
		g.tier = str(d["tier"])
		g.name = str(d["name"]) if d["name"] != null else ""
		g.floor_y = float(d["floor_y"])
		g.ceiling_y = float(d["ceiling_y"])
		var rings: Array = d["rings"]
		if not rings.is_empty():
			for p: Array in rings[0]:
				g.outer.append(Vector2(float(p[0]), float(p[1])))
		for e: Dictionary in d["entrances"]:
			var r := Ramp.new()
			var a: Array = e["ramp"][0]
			var b: Array = e["ramp"][1]
			r.start = Vector3(float(a[0]), float(a[1]), float(a[2]))
			r.end = Vector3(float(b[0]), float(b[1]), float(b[2]))
			r.dir = Vector2(float(e["dir"][0]), float(e["dir"][1])).normalized()
			g.ramps.append(r)
		if g.tier == "garage" and g.outer.size() >= 3:
			g.lot = _lot_for(g, d, graph)
		out.append(g)
	if layout:
		layout_garages(out)
	return out


static func _lot_for(g: Garage, d: Dictionary, graph: RoadGraph) -> ParkingLotBuilder.Lot:
	var ring: Array = []
	for p in g.outer:
		ring.append([p.x, p.y])
	var lot := ParkingLotBuilder.lot_from_dict({
		"id": "garage:" + g.id,
		"kind": "underground",
		"name": d["name"],
		"operator": null,
		"capacity": d["capacity"],
		"fee": d["fee"] if d["fee"] != null else "yes",  # garages read as commercial: full by day
		"access": d["access"],
		"orientation": "perpendicular",
		"stall_dir": _long_axis(g.outer),
		"ground_y": g.floor_y,
		"rings": [ring],
		"aisles": [],
		"entrances": [],
	}, graph, {})
	return lot


## Lay out the garage floors against all ramps, including those in adjoining districts.
static func layout_garages(garages: Array[Garage]) -> void:
	for g in garages:
		if g.lot != null:
			_layout(g, _ramp_clearances(g, garages), ramp_walls_at_floor(g, garages))


static func _layout(g: Garage, ramps: Array[PackedVector2Array], walls: Array[PackedVector2Array]) -> void:
	g.lot.stalls.clear()
	g.columns.clear()
	g.lights.clear()
	if g.ramps.is_empty():
		return
	var main := g.ramps[0]
	var along := main.dir
	if along.is_zero_approx():
		along = g.lot.stall_dir
	g.lot.stall_dir = along
	var across := Vector2(-along.y, along.x)
	var origin := Vector2(main.end.x, main.end.z)
	var floor := _aisle_coordinates(g.outer, origin, along, across)
	var aisle_walls: Array[PackedVector2Array] = []
	for wall in walls:
		aisle_walls.append(_aisle_coordinates(wall, origin, along, across))
	var bounds := _bounds(floor)
	var network := AisleNetwork.new(floor, bounds, aisle_walls)
	var entries: Array[Vector2i] = []
	for r in g.ramps:
		var foot := Vector2(r.end.x, r.end.z) - origin
		var entry := network.entry(Vector2(foot.dot(along), foot.dot(across)))
		if network.grid.region.has_point(entry):
			entries.append(entry)
	if entries.is_empty():
		return
	network.open_lanes(entries)
	var lo := network.grid.region.position
	var hi := network.grid.region.end
	var first_x := ceili((bounds.position.x + STALL_WIDTH_M * 0.5) / AISLE_GRID_M.x)
	var aisles := range(ceili(float(lo.y) / AISLE_GRID_ROWS), ceili(float(hi.y) / AISLE_GRID_ROWS))
	var candidates: Array[ParkingLotBuilder.Stall] = []
	for aisle: int in aisles:
		var y := aisle * AISLE_GRID_ROWS
		for side: int in [-1, 1]:
			for x in range(first_x, hi.x, 2):
				var at := Vector2(x * AISLE_GRID_M.x, y * AISLE_GRID_M.y)
				if _in_cross_aisle(at.x, entries, STALL_WIDTH_M * 0.5):
					continue
				var centre := at + Vector2(0.0, side * (AISLE_M + STALL_DEPTH_M) * 0.5)
				var s := ParkingLotBuilder.Stall.new()
				s.centre = origin + along * centre.x + across * centre.y
				s.facing = across * side
				s.width = STALL_WIDTH_M
				s.depth = STALL_DEPTH_M
				var approach := at + Vector2(0.0, side * (AISLE_M * 0.5 - AISLE_CAR_HALF_M - 0.5))
				var lane := Vector2i(x, y + side)
				if _inside_floor(approach, floor, AISLE_GRID_CLEAR_M) and network.clears_walls(approach, Vector2(lane) * AISLE_GRID_M, AISLE_GRID_CLEAR_M) and _stall_fits(g, s, ramps) and network.join(lane):
					candidates.append(s)
	var half_stall := Vector2(STALL_WIDTH_M, STALL_DEPTH_M) * 0.5
	var columns: Dictionary[Vector2i, bool] = {}
	for s in candidates:
		var delta := s.centre - origin
		var at := Vector2(delta.dot(along), delta.dot(across))
		if _in_connector(Rect2(at - half_stall, half_stall * 2.0), network.connectors):
			continue
		s.index = g.lot.stalls.size()
		s.y = g.floor_y + 0.02
		g.lot.stalls.append(s)
		var x := roundi(at.x / AISLE_GRID_M.x)
		if posmod(x - first_x, COLUMN_STALL_STEP * 2) != 0:
			continue
		# At the corner where the stall backs meet, clear of every reserved strip.
		var back := at + Vector2(half_stall.x, signf(s.facing.dot(across)) * half_stall.y)
		var key := Vector2i(x, roundi(back.y * 2.0 / MODULE_M))
		var pad := Vector2.ONE * COLUMN_HALF_M * sqrt(2.0)
		if columns.has(key) or _in_cross_aisle(back.x, entries, pad.x) or _in_connector(Rect2(back - pad, pad * 2.0), network.connectors):
			continue
		var p := origin + along * back.x + across * back.y
		var h := COLUMN_HALF_M
		var footprint := PackedVector2Array([p + Vector2(-h, -h), p + Vector2(h, -h), p + Vector2(h, h), p + Vector2(-h, h)])
		if _inside_floor(p, g.outer, 1.0) and _clear_of_ramp_strips(footprint, ramps):
			g.columns.append(p)
			columns[key] = true
	var light_step := roundi(LIGHT_GRID_M / AISLE_GRID_M.x)
	for aisle: int in aisles:
		var y := aisle * AISLE_GRID_ROWS
		for x in range(lo.x, hi.x, light_step):
			if network.lanes.get(Vector2i(x, y), false):
				_keep_point(g, g.lights, origin + along * (x * AISLE_GRID_M.x) + across * (y * AISLE_GRID_M.y), 1.0)


static func _aisle_coordinates(poly: PackedVector2Array, origin: Vector2, along: Vector2, across: Vector2) -> PackedVector2Array:
	var local := PackedVector2Array()
	for p in poly:
		local.append(Vector2((p - origin).dot(along), (p - origin).dot(across)))
	return local


static func _in_cross_aisle(u: float, entries: Array[Vector2i], pad: float) -> bool:
	for at in entries:
		if absf(u - at.x * AISLE_GRID_M.x) < AISLE_M * 0.5 + pad:
			return true
	return false


static func _in_connector(rect: Rect2, connectors: PackedVector2Array) -> bool:
	var padded := rect.grow(AISLE_M * 0.5)
	for p in connectors:
		if padded.has_point(p):
			return true
	return false


static func _keep_point(g: Garage, into: PackedVector2Array, p: Vector2, clearance: float) -> void:
	if Geometry2D.is_point_in_polygon(p, g.outer) and _clear_of_edges(p, g.outer, clearance) and not _near_ramp(g, p, RAMP_WIDTH_M * 0.5 + 1.5, true):
		into.append(p)


static func _stall_fits(g: Garage, s: ParkingLotBuilder.Stall, ramps: Array[PackedVector2Array]) -> bool:
	var corners := ParkingLotBuilder.stall_corners(s)
	# A concave boundary can run through a stall even with all four corners inside.
	for i in range(corners.size()):
		var a := corners[i]
		var b := corners[(i + 1) % corners.size()]
		if not Geometry2D.is_point_in_polygon(a, g.outer) or not _clear_segment_of_edges(a, b, g.outer, STALL_EDGE_CLEAR_M):
			return false
	return _clear_of_ramp_strips(corners, ramps)


static func _clear_segment_of_edges(a: Vector2, b: Vector2, poly: PackedVector2Array, clearance: float) -> bool:
	for i in range(poly.size()):
		var closest := Geometry2D.get_closest_points_between_segments(a, b, poly[i], poly[(i + 1) % poly.size()])
		if closest[0].distance_squared_to(closest[1]) < clearance * clearance:
			return false
	return true


static func _clear_of_ramp_strips(corners: PackedVector2Array, ramps: Array[PackedVector2Array]) -> bool:
	for ramp in ramps:
		if not Geometry2D.intersect_polygons(corners, ramp).is_empty():
			return false
	return true


static func _inside_floor(p: Vector2, floor: PackedVector2Array, clearance: float) -> bool:
	return Geometry2D.is_point_in_polygon(p, floor) and _clear_of_edges(p, floor, clearance)


static func _bounds(poly: PackedVector2Array) -> Rect2:
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	return bounds


## Collect ramp and landing strips to keep stalls and columns away from the ramp walls.
static func _ramp_clearances(g: Garage, garages: Array[Garage]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for other in garages:
		for r in other.ramps:
			var a := Vector2(r.start.x, r.start.z)
			var b := Vector2(r.end.x, r.end.z)
			var bottom := g.floor_y - RAMP_DRIVING_HEIGHT_M
			if _ramp_wall_top(r) >= g.floor_y:
				bottom = -INF
			var span := Vector2(0.0, 1.0) if other == g else _ramp_span(r, bottom, g.floor_y + RAMP_DRIVING_HEIGHT_M)
			if span.x <= span.y:
				_keep_ramp_strip(out, g.lot.bounds, a.lerp(b, span.x), a.lerp(b, span.y), r.dir, RAMP_WIDTH_M * 0.5 + WALL_M)
			if other == g or absf(r.end.y - g.floor_y) <= RAMP_DRIVING_HEIGHT_M:
				_keep_ramp_strip(out, g.lot.bounds, b, b + r.dir * LANDING_M, r.dir, RAMP_WIDTH_M * 0.5)
	return out


## Project the crossing ramps' retaining walls where they meet the floor's driving height.
static func ramp_walls_at_floor(g: Garage, garages: Array[Garage]) -> Array[PackedVector2Array]:
	var walls: Array[PackedVector2Array] = []
	for other in garages:
		for r in other.ramps:
			# The primary ramp serves as the entrance to its own floor.
			if other == g and r == g.ramps[0]:
				continue
			if r.dir.is_zero_approx() or _ramp_wall_top(r) < g.floor_y:
				continue
			var span := _ramp_span(r, -INF, g.floor_y + RAMP_DRIVING_HEIGHT_M)
			if span.x >= span.y:
				continue
			var start := Vector2(r.start.x, r.start.z)
			var end := Vector2(r.end.x, r.end.z)
			var a := start.lerp(end, span.x)
			var b := start.lerp(end, span.y)
			for sign: float in [-1.0, 1.0]:
				var side := Vector2(-r.dir.y, r.dir.x) * sign
				var inner := side * (RAMP_WIDTH_M * 0.5)
				var outer := inner + side * WALL_M
				var wall := PackedVector2Array([a + inner, b + inner, b + outer, a + outer])
				if g.lot.bounds.intersects(_bounds(wall)):
					walls.append(wall)
	return walls


static func _ramp_wall_top(r: Ramp) -> float:
	return r.start.y + RAMP_WALL_TOP_M


static func _ramp_span(r: Ramp, low: float, high: float) -> Vector2:
	var rise := r.end.y - r.start.y
	if is_zero_approx(rise):
		return Vector2(0.0, 1.0) if r.start.y >= low and r.start.y <= high else Vector2(1.0, 0.0)
	var a := (low - r.start.y) / rise
	var b := (high - r.start.y) / rise
	return Vector2(maxf(0.0, minf(a, b)), minf(1.0, maxf(a, b)))


static func _keep_ramp_strip(out: Array[PackedVector2Array], bounds: Rect2, a: Vector2, b: Vector2, dir: Vector2, half_width: float) -> void:
	if dir.is_zero_approx():
		return
	var side := Vector2(-dir.y, dir.x) * (half_width + RAMP_STALL_CLEAR_M)
	var start := a - dir * RAMP_STALL_CLEAR_M
	var end := b + dir * RAMP_STALL_CLEAR_M
	var strip := PackedVector2Array([start - side, end - side, end + side, start + side])
	if bounds.intersects(_bounds(strip)):
		out.append(strip)


static func _long_axis(poly: PackedVector2Array) -> Array:
	var best := Vector2.RIGHT
	var best_len := 0.0
	for i in range(poly.size()):
		var e := poly[(i + 1) % poly.size()] - poly[i]
		if e.length() > best_len:
			best_len = e.length()
			best = e.normalized()
	return [best.x, best.y]


## True within `reach` of a ramp. With `landing`, also of the strip LANDING_M on past the
## ramp's foot, where a car comes off it onto the floor (issue #60: stalls and columns there
## blocked the way in).
static func _near_ramp(g: Garage, p: Vector2, reach: float, landing: bool = false) -> bool:
	for r in g.ramps:
		var a := Vector2(r.start.x, r.start.z)
		var b := Vector2(r.end.x, r.end.z)
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= reach:
			return true
		if landing and (b - a).length() > 0.01:
			var c := b + (b - a).normalized() * LANDING_M
			if Geometry2D.get_closest_point_to_segment(p, b, c).distance_to(p) <= reach:
				return true
	return false


## The garage-tier garage whose level `p` is on, or null: inside the outline below the
## ceiling, or on one of its ramps more than RAMP_TOP_M down from the street (so the minimap
## switches back near the top of the ramp, where the street comes into view).
static func level_at(garages: Array[Garage], p: Vector3) -> Garage:
	var q := Vector2(p.x, p.z)
	for g in garages:
		if g.tier != "garage" or g.outer.size() < 3:
			continue
		if p.y < g.ceiling_y - LEVEL_BELOW_CEILING_M and p.y > g.floor_y - 2.0 and Geometry2D.is_point_in_polygon(q, g.outer):
			return g
		for r in g.ramps:
			var a := Vector2(r.start.x, r.start.z)
			var b := Vector2(r.end.x, r.end.z)
			var ab := b - a
			if ab.length_squared() < 0.01:
				continue
			var t := (q - a).dot(ab) / ab.length_squared()
			if t < 0.0 or t > 1.0 or q.distance_to(a + ab * t) > RAMP_WIDTH_M * 0.5 + WALL_M:
				continue
			if t * ab.length() > RAMP_TOP_M and p.y < r.start.y + 2.0 and p.y > r.end.y - 2.0:
				return g
	return null


## Drops surface-lot stalls that would stand on a ramp's cut (a lot outline drawn over the
## driveway put a parked car on top of the portal).
static func clear_ramps(lots: Array[ParkingLotBuilder.Lot], garages: Array[Garage]) -> void:
	var reach := RAMP_WIDTH_M * 0.5 + COPING_M + 1.0
	for lot in lots:
		var near: Array[Garage] = []
		for g in garages:
			for r in g.ramps:
				if lot.bounds.grow(reach).has_point(Vector2(r.start.x, r.start.z)) or lot.bounds.grow(reach).has_point(Vector2(r.end.x, r.end.z)):
					near.append(g)
					break
		if near.is_empty():
			continue
		var kept: Array[ParkingLotBuilder.Stall] = []
		for s in lot.stalls:
			var clear := true
			for g in near:
				if _near_ramp(g, s.centre, reach + s.depth * 0.5):
					clear = false
					break
			if clear:
				s.index = kept.size()
				kept.append(s)
		lot.stalls = kept


## chunk -> [{"a", "b", "half", "clip"}]: the terrain cut over each ramp, clipped to the strip
## (TerrainBuilder) so it ends under the wall and coping, not on whole 4 m terrain cells.
static func holes_by_chunk(garages: Array[Garage]) -> Dictionary:
	var out := {}
	for g in garages:
		for r in g.ramps:
			var half := RAMP_WIDTH_M * 0.5 + HOLE_PAD_M
			var hole := {"a": Vector2(r.start.x, r.start.z), "b": Vector2(r.end.x, r.end.z), "half": half, "clip": true}
			var lo := RoadGeometry.chunk_of(Vector3(minf(r.start.x, r.end.x) - half, 0.0, minf(r.start.z, r.end.z) - half))
			var hi := RoadGeometry.chunk_of(Vector3(maxf(r.start.x, r.end.x) + half, 0.0, maxf(r.start.z, r.end.z) + half))
			for cx in range(lo.x, hi.x + 1):
				for cz in range(lo.y, hi.y + 1):
					var key := Vector2i(cx, cz)
					if not out.has(key):
						out[key] = []
					(out[key] as Array).append(hole)
	return out


## {"structure": chunk -> ChunkTriangles, "lights": chunk -> ChunkTriangles}
static func build(garages: Array[Garage]) -> Dictionary:
	var structure := {}
	var lights := {}
	for g in garages:
		for r in g.ramps:
			var out := _bucket(structure, (r.start + r.end) * 0.5)
			_ramp(out, r)
			_ramp_lights(_bucket(lights, (r.start + r.end) * 0.5), r)
			if g.tier == "door":
				_door(out, r)
			else:
				_entrance(_bucket(structure, r.start), _bucket(lights, r.start), r)
		if g.tier == "garage" and g.outer.size() >= 3:
			_box(structure, lights, g)
	return {"structure": structure, "lights": lights}


static func _bucket(buckets: Dictionary, p: Vector3) -> RoadMeshBuilder.ChunkTriangles:
	var c := RoadGeometry.chunk_of(p)
	if not buckets.has(c):
		buckets[c] = RoadMeshBuilder.ChunkTriangles.new()
	return buckets[c]


static func _quad(out: RoadMeshBuilder.ChunkTriangles, p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3, outward: Vector3, color: Color) -> void:
	BarrierBuilder._quad_facing(out, p0, p1, q0, q1, outward, color)


## Ramp floor, retaining walls (inner face, top, coping) from the floor up past the street.
static func _ramp(out: RoadMeshBuilder.ChunkTriangles, r: Ramp) -> void:
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var h := RAMP_WIDTH_M * 0.5
	var top_y := _ramp_wall_top(r)
	var s0 := r.start - side * h
	var s1 := r.start + side * h
	var e0 := r.end - side * h
	var e1 := r.end + side * h
	_quad(out, s0, s1, e0, e1, Vector3.UP, FLOOR_COLOR)
	for sgn: float in [-1.0, 1.0]:
		var a := r.start + side * (h * sgn)
		var b := r.end + side * (h * sgn)
		var a_top := Vector3(a.x, top_y, a.z)
		var b_top := Vector3(b.x, top_y, b.z)
		var inward := -side * sgn
		_quad(out, a, a_top, b, b_top, inward, WALL_COLOR)  # inner face
		var off := side * (WALL_M * sgn)
		_quad(out, a_top, a_top + off, b_top, b_top + off, Vector3.UP, WALL_COLOR)  # wall top
		var cope := side * (COPING_M * sgn)
		_quad(out, a_top + off, a_top + off + cope, b_top + off, b_top + off + cope, Vector3.UP, WALL_COLOR)


## Light strips down both ramp walls, so a ramp reads as a way in and not a pit (#89, #90).
static func _ramp_lights(out: RoadMeshBuilder.ChunkTriangles, r: Ramp) -> void:
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var length := Vector2(r.end.x - r.start.x, r.end.z - r.start.z).length()
	var d := RAMP_LIGHT_FIRST_M
	while d < length - 1.0:
		var t := d / length
		var floor_y := lerpf(r.start.y, r.end.y, t)
		var top_y := r.start.y + 0.25
		var y := minf(floor_y + RAMP_LIGHT_Y_M, top_y - 0.3)
		if y > floor_y + 0.6:  # the wall is tall enough here to carry a light
			for sgn: float in [-1.0, 1.0]:
				var c := r.start.lerp(r.end, t) + side * ((RAMP_WIDTH_M * 0.5 - 0.02) * sgn)
				c.y = y
				var inward := -side * sgn
				_quad(out, c - along * 0.6 - Vector3.UP * 0.06, c + along * 0.6 - Vector3.UP * 0.06, c - along * 0.6 + Vector3.UP * 0.06, c + along * 0.6 + Vector3.UP * 0.06, inward, LIGHT_COLOR)
		d += RAMP_LIGHT_STEP_M


## A public garage's way in: posts and a header beam across the ramp's mouth with a striped
## clearance bar under it, and a blue P sign on top whose letter glows at night (#89, #90).
static func _entrance(out: RoadMeshBuilder.ChunkTriangles, glow: RoadMeshBuilder.ChunkTriangles, r: Ramp) -> void:
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var hw := RAMP_WIDTH_M * 0.5 + WALL_M * 0.5
	var base := r.start + along * 0.4
	var street := r.start.y + 0.25
	var bar_y := street + CLEARANCE_M
	for sgn: float in [-1.0, 1.0]:  # posts on the wall tops
		BridgeBuilder._box(out, Vector3(base.x, bar_y + 0.6, base.z) + side * (hw * sgn), along, side, 0.2, 0.2, bar_y + 0.6 - street, WALL_COLOR)
	BridgeBuilder._box(out, Vector3(base.x, bar_y + 0.6, base.z), side, along, hw + 0.2, 0.25, 0.6, WALL_COLOR)  # header beam
	# Clearance bar: yellow and black stripes under the beam, facing the street.
	var n := 8
	for i in range(n):
		var a := -hw + (2.0 * hw) * float(i) / n
		var b := -hw + (2.0 * hw) * float(i + 1) / n
		var c := Color(0.95, 0.78, 0.1) if i % 2 == 0 else Color(0.08, 0.08, 0.08)
		var f := base - along * 0.27
		_quad(out, Vector3(f.x, bar_y - 0.25, f.z) + side * a, Vector3(f.x, bar_y - 0.25, f.z) + side * b, Vector3(f.x, bar_y, f.z) + side * a, Vector3(f.x, bar_y, f.z) + side * b, -along, c)
	# The sign: a blue panel above the beam's middle, the letter in the glow mesh just in front.
	var panel_c := Vector3(base.x, bar_y + 0.6 + SIGN_M * 0.5 + 0.1, base.z) - along * 0.26
	var u := side * (SIGN_M * 0.5)
	var v := Vector3.UP * (SIGN_M * 0.5)
	_quad(out, panel_c - u - v, panel_c + u - v, panel_c - u + v, panel_c + u + v, -along, SIGN_BLUE)
	var f := panel_c - along * 0.02
	var k := SIGN_M / 10.0  # the letter on a 10 x 10 grid: stem, top and bottom of the bowl, its side
	for rect: Rect2 in [Rect2(-2.5, -3.5, 1.4, 7.0), Rect2(-1.1, 2.1, 3.0, 1.4), Rect2(-1.1, -0.9, 3.0, 1.4), Rect2(1.9, -0.9, 1.4, 4.4)]:
		var x0 := side * (rect.position.x * k)
		var x1 := side * ((rect.position.x + rect.size.x) * k)
		var y0 := Vector3.UP * (rect.position.y * k)
		var y1 := Vector3.UP * ((rect.position.y + rect.size.y) * k)
		_quad(glow, f + x0 + y0, f + x1 + y0, f + x0 + y1, f + x1 + y1, -along, LIGHT_COLOR)


## The closed door at the ramp's foot, in a portal wall that rises past the street.
static func _door(out: RoadMeshBuilder.ChunkTriangles, r: Ramp) -> void:
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var hw := RAMP_WIDTH_M * 0.5 + WALL_M
	var base := r.end
	var top := r.start.y + PORTAL_ABOVE_M
	var l := base - side * hw
	var rr := base + side * hw
	_quad(out, l, Vector3(l.x, top, l.z), rr, Vector3(rr.x, top, rr.z), -along, WALL_COLOR)
	# Door panel just proud of the wall, with darker slats.
	var dh := DOOR_W_M * 0.5
	var front := base - along * 0.05
	var d0 := front - side * dh
	var d1 := front + side * dh
	_quad(out, d0, d0 + Vector3(0, DOOR_H_M, 0), d1, d1 + Vector3(0, DOOR_H_M, 0), -along, DOOR_COLOR)
	for k in range(1, 9):
		var y := DOOR_H_M * k / 9.0
		var t0 := front - along * 0.01 - side * dh + Vector3(0, y, 0)
		var t1 := front - along * 0.01 + side * dh + Vector3(0, y, 0)
		_quad(out, t0, t0 + Vector3(0, 0.06, 0), t1, t1 + Vector3(0, 0.06, 0), -along, SLAT_COLOR)


## One level: floor, ceiling cells (open over the ramps), walls (open where ramps enter),
## columns, light strips and stall lines.
static func _box(structure: Dictionary, lights: Dictionary, g: Garage) -> void:
	var poly := g.outer
	var idx := Geometry2D.triangulate_polygon(poly)
	for i in range(0, idx.size(), 3):
		var a := poly[idx[i]]
		var b := poly[idx[i + 1]]
		var c := poly[idx[i + 2]]
		var out := _bucket(structure, Vector3((a.x + b.x + c.x) / 3.0, g.floor_y, (a.y + b.y + c.y) / 3.0))
		_tri_up(out, Vector3(a.x, g.floor_y, a.y), Vector3(b.x, g.floor_y, b.y), Vector3(c.x, g.floor_y, c.y), FLOOR_COLOR)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in poly:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var x := floorf(lo.x / CELL_M) * CELL_M
	while x < hi.x:
		var z := floorf(lo.y / CELL_M) * CELL_M
		while z < hi.y:
			var centre := Vector2(x + CELL_M * 0.5, z + CELL_M * 0.5)
			if Geometry2D.is_point_in_polygon(centre, poly) and not _near_ramp(g, centre, RAMP_WIDTH_M * 0.5 + 0.2):
				var out := _bucket(structure, Vector3(centre.x, g.ceiling_y, centre.y))
				var y := g.ceiling_y
				_quad(out, Vector3(x, y, z), Vector3(x + CELL_M, y, z), Vector3(x, y, z + CELL_M), Vector3(x + CELL_M, y, z + CELL_M), Vector3.DOWN, CEILING_COLOR)
			z += CELL_M
		x += CELL_M
	# Walls, in pieces of at most CELL_M so the ramp openings are no wider than the ramps.
	var inside_sign := 1.0 if _signed_area(poly) > 0.0 else -1.0
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var n := int(ceil(a.distance_to(b) / CELL_M))
		var edge := (b - a).normalized()
		var inward2 := Vector2(-edge.y, edge.x) * inside_sign
		for k in range(n):
			var p := a.lerp(b, float(k) / n)
			var q := a.lerp(b, float(k + 1) / n)
			if _near_ramp(g, (p + q) * 0.5, RAMP_WIDTH_M * 0.5 + 0.5):
				continue
			var out := _bucket(structure, Vector3(p.x, g.floor_y, p.y))
			var p0 := Vector3(p.x, g.floor_y, p.y)
			var q0 := Vector3(q.x, g.floor_y, q.y)
			var up := Vector3(0, g.ceiling_y - g.floor_y, 0)
			_quad(out, p0, p0 + up, q0, q0 + up, Vector3(inward2.x, 0, inward2.y), WALL_COLOR)
	# Light strips over the aisles, columns where the stall backs meet.
	for c in g.lights:
		var light := _bucket(lights, Vector3(c.x, g.ceiling_y, c.y))
		var ly := g.ceiling_y - 0.03
		_quad(light, Vector3(c.x - 0.15, ly, c.y - 1.5), Vector3(c.x + 0.15, ly, c.y - 1.5), Vector3(c.x - 0.15, ly, c.y + 1.5), Vector3(c.x + 0.15, ly, c.y + 1.5), Vector3.DOWN, LIGHT_COLOR)
	for c in g.columns:
		BridgeBuilder._box(_bucket(structure, Vector3(c.x, g.floor_y, c.y)), Vector3(c.x, g.ceiling_y, c.y), Vector3.RIGHT, Vector3.BACK, COLUMN_HALF_M, COLUMN_HALF_M, g.ceiling_y - g.floor_y, COLUMN_COLOR)
	if g.lot != null:
		for s in g.lot.stalls:
			var out := _bucket(structure, Vector3(s.centre.x, g.floor_y, s.centre.y))
			var r := Vector2(-s.facing.y, s.facing.x)
			var back := s.centre + s.facing * s.depth * 0.5
			var front := s.centre - s.facing * s.depth * 0.5
			for sgn: float in [-1.0, 1.0]:
				var off := r * s.width * 0.5 * sgn
				var a := front + off
				var b := back + off
				var w := r * 0.06
				var y := g.floor_y + 0.01
				_quad(out, Vector3(a.x - w.x, y, a.y - w.y), Vector3(a.x + w.x, y, a.y + w.y), Vector3(b.x - w.x, y, b.y - w.y), Vector3(b.x + w.x, y, b.y + w.y), Vector3.UP, LINE_COLOR)


## One triangle wound to face up (Godot's front: (c - a) x (b - a) for (a, b, c)).
static func _tri_up(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	if (c - a).cross(b - a).y >= 0.0:
		out.add_triangle(a, b, c, color)
	else:
		out.add_triangle(a, c, b, color)


static func _signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


static func _clear_of_edges(p: Vector2, poly: PackedVector2Array, reach: float) -> bool:
	for i in range(poly.size()):
		if Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()]).distance_to(p) < reach:
			return false
	return true


## Vertex-coloured concrete with a faint glow: under a ceiling the sun and most of the sky
## light never reach, and without it the level read near black.
static func material() -> StandardMaterial3D:
	var m := BarrierBuilder.material()
	m.emission_enabled = true
	m.emission = Color(0.55, 0.55, 0.52)
	m.emission_energy_multiplier = 0.25
	return m


static func light_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = LIGHT_COLOR
	m.emission_enabled = true
	m.emission = LIGHT_COLOR
	m.emission_energy_multiplier = 2.0
	return m
