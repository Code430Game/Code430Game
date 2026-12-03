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
const COPING_HALF_M := RAMP_WIDTH_M * 0.5 + WALL_M + COPING_M
const MOUTH_APPROACH_M := 3.0  # keep the driveway clear immediately in front of the portal
const DRIVEWAY_JOIN_TOLERANCE_M := 0.05  # legacy packs round the ramp endpoint separately
const APRON_FLAT_M := 6.0
const APRON_BLEND_M := 6.0
const BANK_PROBE_M := 2.0
const MAX_BANK_M := 1.5
const WALL_STEP_M := 1.0
const WALL_SAMPLE_PAD_M := 0.1
const PORTAL_INSET_M := 0.27  # the front of the clearance bar meets the start of the cut
const MOUTH_CUT_MAX_M := 12.0  # the longest open cut in front of a buried ramp's mouth
const MOUTH_CUT_STEP_M := 0.5
const SIGN_FACE_CLEAR_M := 0.06  # the sign stands this far in front of a buried mouth's face wall
const MOUTH_GROUND_CLEAR_M := 0.3  # a bank higher than a kerb above the road is cut away
const HOLE_PAD_M := 0.8  # the cut's edge lies this far past the ramp's side: behind the wall, under the coping
const CUT_EDGE_MARGIN_M := 0.002  # keep ground dressing on the supported side despite clip rounding
const DOOR_W_M := 4.6
const DOOR_H_M := 2.6
const PORTAL_ABOVE_M := 0.9  # portal wall rises this far above the street
const FOOT_COVER_M := 3.0
const ROOF_SLAB_M := 0.15
const RAMP_JOIN_EPSILON_M := 0.002
const COLUMN_HALF_M := 0.3
const COLUMN_STALL_STEP := 3
const LIGHT_GRID_M := 8.0
const STALL_WIDTH_M := 2.6
const STALL_DEPTH_M := 5.3
const STALL_EDGE_CLEAR_M := 0.4
const AISLE_M := 6.5
const LANDING_M := 12.0  # kept clear past a ramp's foot: room to drive off it and turn into an aisle
const TURNAROUND_HALF_M := 10.5  # a sedan's outside sweep through a U-turn, including its nose
const TURNAROUND_FORWARD_M := 8.0
const TURNAROUND_PROBE_HALF_M := 1.0  # sedan half-width with room to spare
const TURNAROUND_HEADING_DOT := cos(deg_to_rad(100.0))  # the floor doubles back beside the ramp
const MODULE_M := STALL_DEPTH_M * 2.0 + AISLE_M  # one aisle with a row of stalls each side
const AISLE_CAR_HALF_M := 1.2
const AISLE_GRID_CLEAR_M := 1.55  # leave room between the sampled route and the wall
const AISLE_GRID_ROWS := 13  # odd so every module has a cell at its aisle centre
const AISLE_GRID_M := Vector2(STALL_WIDTH_M * 0.5, MODULE_M / AISLE_GRID_ROWS)
const AISLE_ENTRY_SEARCH_M := 6.0
const AISLE_PARKING_COST := 12.0  # route along aisles before cutting across a parking row
const RAMP_STALL_CLEAR_M := 1.0  # clear the ramp wall and leave room beside it
const RAMP_DRIVING_HEIGHT_M := 2.5
const RAMP_APPROACH_CUT_M := 3.0  # clearance before the portal where a car lines up on the driveway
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
const FACADE_REACH_M := 3.0
const HEADER_DEPTH_M := 0.6
const CLEARANCE_M := 2.3  # the clearance bar's underside above the street
const RAMP_LIGHT_FIRST_M := 3.0
const RAMP_LIGHT_STEP_M := 5.0
const RAMP_LIGHT_Y_M := 2.0  # above the ramp floor


class Ramp:
	extends RefCounted
	var start: Vector3  # at the street, the driveway's end
	var end: Vector3  # at the garage floor or the door
	var dir: Vector2
	var osm_id: int
	var buried: bool = false  # the mapped approach already runs below ground
	var mouth_cut_m: float = 0.0  # buried ramps: how far the open cut runs back from the mouth through a bank
	var facade: String = ""
	var facade_explicit: bool = false
	var facade_ground_y: float = -INF
	var facade_at_m: float = INF

	## Horizontal length from the street to the foot.
	func length() -> float:
		return Vector2(end.x - start.x, end.z - start.z).length()


class Garage:
	extends RefCounted
	var id: String
	var tier: String  # "door" | "garage"
	var name: String
	var floor_y: float
	var ceiling_y: float
	var outer := PackedVector2Array()
	var holes: Array[PackedVector2Array] = []
	var floor_parts: Array[PackedVector2Array] = []  # convex pieces when the outline encloses holes
	var ramps: Array[Ramp] = []
	var turnarounds: Array[PackedVector2Array] = []
	var lot: ParkingLotBuilder.Lot  # garage tier only: the stalls, at floor height
	var columns := PackedVector2Array()  # where stall backs meet, every few stalls
	var lights := PackedVector2Array()  # over the aisles

	## Whether a plan-view point lies on the garage floor with room to its walls.
	func contains_floor(p: Vector2, clearance: float = 0.0) -> bool:
		if not Geometry2D.is_point_in_polygon(p, outer):
			return false
		if clearance > 0.0 and not GarageBuilder._clear_of_edges(p, outer, clearance):
			return false
		for hole in holes:
			if Geometry2D.is_point_in_polygon(p, hole) or (clearance > 0.0 and not GarageBuilder._clear_of_edges(p, hole, clearance)):
				return false
		return true


class EntranceArea:
	var ramp: Ramp
	var strip: PackedVector2Array
	var bounds: Rect2
	var apron_m: float
	var from_m: float  # along the ramp from its start: the exposed strip begins here (negative: in front)
	var to_m: float  # and ends here

	## `mouth_only`: a buried ramp, exposed only in the open cut in front of its mouth.
	func _init(r: Ramp, apron: float, mouth_only: bool = false) -> void:
		ramp = r
		apron_m = 0.0 if mouth_only else apron
		from_m = -r.mouth_cut_m if mouth_only else -MOUTH_APPROACH_M
		to_m = 0.0 if mouth_only else r.length()
		var start := Vector2(r.start.x, r.start.z)
		strip = TerrainBuilder.strip_rect({
			"a": start + r.dir * from_m, "b": start + r.dir * to_m, "half": COPING_HALF_M,
		})
		bounds = GarageBuilder._bounds(strip)
		if apron_m > 0.0:
			bounds = bounds.merge(GarageBuilder._bounds(TerrainBuilder.strip_rect({
				"a": start, "b": start + r.dir * to_m, "half": COPING_HALF_M,
			})).grow(apron_m))

	## True if a trunk, canopy or prop reaches the mouth, ramp or rounded terrain apron.
	func overlaps_circle(p: Vector2, radius: float) -> bool:
		if not bounds.intersects(Rect2(p, Vector2.ZERO).grow(radius), true):
			return false
		var offset := p - Vector2(ramp.start.x, ramp.start.z)
		var along := offset.dot(ramp.dir)
		var across := maxf(absf(ramp.dir.cross(offset)) - COPING_HALF_M, 0.0)
		var beyond := along - clampf(along, from_m, to_m)
		if Vector2(beyond, across).length_squared() <= radius * radius:
			return true
		beyond = along - clampf(along, 0.0, to_m)
		return apron_m > 0.0 and Vector2(beyond, across).length_squared() <= (apron_m + radius) ** 2

	## True if the padded segment reaches the exposed ramp or its apron.
	func overlaps_segment(a: Vector2, b: Vector2, radius: float) -> bool:
		if a == b:
			return overlaps_circle(a, radius)
		if not bounds.intersects(Rect2(a, Vector2.ZERO).expand(b).grow(radius), true):
			return false
		var start := Vector2(ramp.start.x, ramp.start.z)
		if _near_strip(a, b, start, to_m, from_m, radius):
			return true
		return apron_m > 0.0 and _near_strip(a, b, start, to_m, 0.0, radius + apron_m)

	func _near_strip(a: Vector2, b: Vector2, start: Vector2, length: float, from_m: float, radius: float) -> bool:
		var span := TerrainBuilder.strip_edge_span(a, b, start, ramp.dir, COPING_HALF_M, from_m, length)
		if span.x <= span.y:
			return true
		var side := ramp.dir.orthogonal() * COPING_HALF_M
		var first := start + ramp.dir * from_m
		var end := start + ramp.dir * length
		var corners := PackedVector2Array([first - side, end - side, end + side, first + side])
		for i in range(corners.size()):
			var closest := Geometry2D.get_closest_points_between_segments(a, b, corners[i], corners[(i + 1) % corners.size()])
			if closest[0].distance_squared_to(closest[1]) <= radius * radius:
				return true
		return false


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
			r.dir = Vector2(r.end.x - r.start.x, r.end.z - r.start.z).normalized()
			r.osm_id = int(e["osm_id"])
			r.facade_explicit = e.has("facade")
			r.facade = str(e["facade"]) if e.get("facade") != null else ""
			g.ramps.append(r)
		if g.tier == "garage" and g.outer.size() >= 3:
			_extend_turnarounds(g)
			g.lot = _lot_for(g, d, graph)
		out.append(g)
	if layout:
		layout_garages(out)
	return out


static func _extend_turnarounds(g: Garage) -> void:
	var centre := _bounds(g.outer).get_center()
	for r in g.ramps:
		if r.dir.is_zero_approx():
			continue
		var foot := Vector2(r.end.x, r.end.z)
		if _clear_segment_of_edges(foot, foot + r.dir * TURNAROUND_FORWARD_M, g.outer, TURNAROUND_PROBE_HALF_M):
			continue
		var doubles_back := (centre - foot).normalized().dot(r.dir) <= TURNAROUND_HEADING_DOT
		var landing := foot + r.dir * LANDING_M
		# A concave outline can pinch off the landing even when the floor continues ahead.
		var pinched := g.contains_floor(foot, TURNAROUND_PROBE_HALF_M) and g.contains_floor(landing, TURNAROUND_PROBE_HALF_M)
		if not doubles_back and not pinched:
			continue
		# Carry the walls and ceiling around the wider landing, and reserve it for driving.
		var pad := TerrainBuilder.strip_rect({
			"a": foot - r.dir * LANDING_M,
			"b": landing + r.dir * TURNAROUND_PROBE_HALF_M if pinched else foot + r.dir * TURNAROUND_FORWARD_M,
			"half": TURNAROUND_HALF_M,
		})
		var merged := Geometry2D.merge_polygons(g.outer, pad)
		var outlines: Array[PackedVector2Array] = []
		var holes: Array[PackedVector2Array] = []
		for ring in merged:
			if Geometry2D.is_polygon_clockwise(ring):
				holes.append(ring)
			else:
				outlines.append(ring)
		if outlines.size() != 1:
			continue
		# Bridging a pinch can close a courtyard. Keep the void and its walls.
		for hole in g.holes:
			for remainder in Geometry2D.clip_polygons(hole, pad):
				remainder.reverse()
				holes.append(remainder)
		g.outer = outlines[0]
		g.holes = holes
		g.turnarounds.append(pad)
	if not g.holes.is_empty():
		g.floor_parts = _floor_parts(g.outer, g.holes)


static func _floor_parts(outer: PackedVector2Array, holes: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var parts := _triangles(outer)
	for hole in holes:
		for cut in _triangles(hole):
			var bounds := _bounds(cut)
			var kept: Array[PackedVector2Array] = []
			for part in parts:
				if bounds.intersects(_bounds(part)):
					kept.append_array(TerrainBuilder.subtract_convex(part, cut))
				else:
					kept.append(part)
			parts = kept
	return parts


static func _triangles(poly: PackedVector2Array) -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = []
	var idx := Geometry2D.triangulate_polygon(poly)
	for i in range(0, idx.size(), 3):
		parts.append(PackedVector2Array([poly[idx[i]], poly[idx[i + 1]], poly[idx[i + 2]]]))
	return parts


static func _lot_for(g: Garage, d: Dictionary, graph: RoadGraph) -> ParkingLotBuilder.Lot:
	var rings: Array = []
	for outline: PackedVector2Array in [g.outer] + g.holes:
		var ring: Array = []
		for p in outline:
			ring.append([p.x, p.y])
		rings.append(ring)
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
		"rings": rings,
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
	for wall: PackedVector2Array in walls + g.holes:
		aisle_walls.append(_aisle_coordinates(wall, origin, along, across))
	ramps.append_array(g.holes)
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
	var out := g.turnarounds.duplicate()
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
			# A turnaround runs alongside the primary ramp, where its retaining walls
			# separate the landing from the descent.
			if other == g and r == g.ramps[0] and g.turnarounds.is_empty():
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
		if p.y < g.ceiling_y - LEVEL_BELOW_CEILING_M and p.y > g.floor_y - 2.0 and g.contains_floor(q):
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


## Index exposed ramp, mouth and apron footprints by the chunks they overlap.
static func entrance_areas_by_chunk(garages: Array[Garage], aprons: Dictionary) -> Dictionary:
	var padded := {}
	for chunk: Array in aprons.values():
		for apron: Dictionary in chunk:
			padded[apron["ramp"]] = float(apron["flat"]) + float(apron["blend"])
	var out := {}
	for g in garages:
		for r in g.ramps:
			if r.dir.is_zero_approx() or (r.buried and r.mouth_cut_m <= 0.0):
				continue
			var area := EntranceArea.new(r, padded.get(r, 0.0), r.buried)
			var lo := _entrance_chunk(area.bounds.position)
			var hi := _entrance_chunk(area.bounds.end)
			for x in range(lo.x, hi.x + 1):
				for z in range(lo.y, hi.y + 1):
					var key := Vector2i(x, z)
					if not out.has(key):
						out[key] = []
					(out[key] as Array).append(area)
	return out


## Return the exposed entrances touching the bounds of a placement.
static func entrance_areas_near(index: Dictionary, bounds: Rect2) -> Array[EntranceArea]:
	var lo := _entrance_chunk(bounds.position)
	var hi := _entrance_chunk(bounds.end)
	var seen := {}
	var areas: Array[EntranceArea] = []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			for area: EntranceArea in index.get(Vector2i(x, z), []):
				if not seen.has(area) and area.bounds.intersects(bounds, true):
					seen[area] = true
					areas.append(area)
	return areas


static func _entrance_chunk(p: Vector2) -> Vector2i:
	return RoadGeometry.chunk_of(Vector3(p.x, 0.0, p.y))


## True if a surface prop with this centreline and radius overlaps an exposed entrance.
static func blocks_entrance(index: Dictionary, a: Vector2, b: Vector2, radius: float) -> bool:
	for area in entrance_areas_near(index, Rect2(a, Vector2.ZERO).expand(b).grow(radius)):
		if area.overlaps_segment(a, b, radius):
			return true
	return false


## Drop surface stalls and signs overlapping the exposed entrance.
static func clear_ramps(lots: Array[ParkingLotBuilder.Lot], index: Dictionary) -> void:
	var sign := ParkingLotBuilder.SIGN_SIZE_M
	var sign_radius := Vector2(sign.x, sign.z).length() * 0.5
	for lot in lots:
		var strips: Array[PackedVector2Array] = []
		for area in entrance_areas_near(index, lot.bounds):
			strips.append(area.strip)
		if strips.is_empty():
			continue
		var kept: Array[ParkingLotBuilder.Stall] = []
		for s in lot.stalls:
			if _clear_of_ramp_strips(ParkingLotBuilder.stall_corners(s), strips):
				kept.append(s)
		lot.stalls = kept
		if lot.sign_spot.is_finite() and blocks_entrance(index, lot.sign_spot, lot.sign_spot, sign_radius):
			lot.sign_spot = Vector2.INF


## Reserve garage access spurs, including paired one-way driveways to the same junction.
static func access_edges(garages: Array[Garage], graph: RoadGraph) -> Dictionary:
	var edges := {}
	for g in garages:
		for r in g.ramps:
			var node := graph.node_id_for_osm(r.osm_id)
			var spurs := PackedStringArray()
			var approach := ""
			var terminal := true
			for id: String in graph.incident(node):
				var edge: RoadGraph.RoadEdge = graph.edges[id]
				if edge.road_class == "parking":
					continue
				if edge.tunnel or edge.layer < 0:
					if edge.road_class == "service":
						edges[id] = true
					continue
				var other := edge.to_node if edge.from_node == node else edge.from_node
				if edge.road_class not in ["service", "residential"] or (approach != "" and approach != other):
					terminal = false
				approach = other
				spurs.append(id)
			if terminal:
				for id in spurs:
					edges[id] = true
	return edges


## Keep the terrain over ramps reached underground wherever it already clears the roof.
static func classify_buried_ramps(garages: Array[Garage], graph: RoadGraph, ground: Callable) -> void:
	for g in garages:
		for r in g.ramps:
			var incident := graph.incident(graph.node_id_for_osm(r.osm_id))
			r.buried = not incident.is_empty() and incident.all(func(id: String) -> bool:
				var edge: RoadGraph.RoadEdge = graph.edges[id]
				return edge.tunnel or edge.layer < 0) and _has_roof_cover(g, r, ground)
			r.mouth_cut_m = _mouth_cut_length(r, ground) if r.buried else 0.0


## How far back from a buried ramp's mouth the ground stands above the road: the bank a car
## would drive into (City Hall P2, #215), cut open so the approach keeps full headroom.
static func _mouth_cut_length(r: Ramp, ground: Callable) -> float:
	var along := Vector2(r.dir.x, r.dir.y)
	var side := r.dir.orthogonal()
	var half := RAMP_WIDTH_M * 0.5 + WALL_M
	var cut := 0.0
	var d := 0.0
	while d <= MOUTH_CUT_MAX_M:
		var p := Vector2(r.start.x, r.start.z) - along * d
		# The road may climb away from the mouth: measure a side against the road beside it.
		var centre: float = ground.call(p.x, p.y)
		var road := maxf(r.start.y, centre) if is_finite(centre) else r.start.y
		var bank := is_finite(centre) and centre > r.start.y + MOUTH_GROUND_CLEAR_M
		for across: float in [-half, half]:
			var y: float = ground.call(p.x + side.x * across, p.y + side.y * across)
			if is_finite(y) and y > road + MOUTH_GROUND_CLEAR_M:
				bank = true
		if not bank:
			break
		cut = d + MOUTH_CUT_STEP_M
		d += MOUTH_CUT_STEP_M
	return cut


static func _has_roof_cover(g: Garage, r: Ramp, ground: Callable) -> bool:
	var length := r.length()
	if r.dir.is_zero_approx():
		return false
	var half := RAMP_WIDTH_M * 0.5 + WALL_M
	var side := r.dir.orthogonal()
	var steps := maxi(1, ceili(length / WALL_STEP_M))
	for i in range(steps + 1):
		var t := float(i) / steps
		var p := r.start.lerp(r.end, t)
		var roof := _ramp_roof_y(r, t * length, length, g.ceiling_y) + ROOF_SLAB_M
		for across: float in [-half, 0.0, half]:
			var y: float = ground.call(p.x + side.x * across, p.z + side.y * across)
			if not is_finite(y) or y < roof:
				return false
	return true


## chunk -> [{"a", "b", "half", "clip"}]: the terrain cut over each ramp, clipped to the strip
## (TerrainBuilder) so it ends under the wall and coping, not on whole 4 m terrain cells.
static func holes_by_chunk(garages: Array[Garage]) -> Dictionary:
	var out := {}
	for g in garages:
		for r in g.ramps:
			if r.dir.is_zero_approx() or (r.buried and r.mouth_cut_m <= 0.0):
				continue
			var half := RAMP_WIDTH_M * 0.5 + HOLE_PAD_M
			var start := r.start
			var end := r.end
			if r.buried:
				# Only the bank in front of the mouth is cut; the ground over the ramp stays.
				end = r.start
				start = r.start - Vector3(r.dir.x, 0.0, r.dir.y) * r.mouth_cut_m
			var hole := {"a": Vector2(start.x, start.z), "b": Vector2(end.x, end.z), "half": half, "clip": true}
			if not r.buried:
				hole["ramp"] = r
			var lo := RoadGeometry.chunk_of(Vector3(minf(start.x, end.x) - half, 0.0, minf(start.z, end.z) - half))
			var hi := RoadGeometry.chunk_of(Vector3(maxf(start.x, end.x) + half, 0.0, maxf(start.z, end.z) + half))
			for cx in range(lo.x, hi.x + 1):
				for cz in range(lo.y, hi.y + 1):
					var key := Vector2i(cx, cz)
					if not out.has(key):
						out[key] = []
					(out[key] as Array).append(hole)
	return out


## Pick the nearest blocking facade for legacy entrances and describe the wall cuts.
static func facade_openings(garages: Array[Garage], buildings: Array[BuildingBuilder.Building]) -> Dictionary:
	var out := {}
	var bounds := {}
	var by_id := {}
	for building in buildings:
		if not building.rings.is_empty() and building.kind not in BuildingBuilder.CANOPY_KINDS:
			bounds[building] = _bounds(building.rings[0])
			by_id[building.id] = building
	for g in garages:
		for r in g.ramps:
			if r.buried or r.dir.is_zero_approx():
				continue
			if not r.facade_explicit:
				r.facade = _nearby_facade(r, bounds)
			var building: BuildingBuilder.Building = by_id.get(r.facade)
			if building == null:
				continue
			r.facade_ground_y = building.ground_y
			for ring in building.rings:
				r.facade_at_m = minf(r.facade_at_m, _opening_start(ring, r))
			var opening := BuildingBuilder.Opening.new()
			opening.start = Vector2(r.start.x, r.start.z)
			opening.along = r.dir
			opening.length = r.length()
			opening.approach = FACADE_REACH_M
			opening.half = RAMP_WIDTH_M * 0.5 + WALL_M
			opening.top = _ramp_wall_top(r) + CLEARANCE_M + HEADER_DEPTH_M
			if not out.has(r.facade):
				out[r.facade] = []
			(out[r.facade] as Array).append(opening)
		for pad in g.turnarounds:
			_clear_foundations(pad, g.ceiling_y, bounds, out)
	return out


static func _clear_foundations(pad: PackedVector2Array, ceiling: float, bounds: Dictionary, openings: Dictionary) -> void:
	var area := _bounds(pad)
	var along := pad[1] - pad[0]
	for building: BuildingBuilder.Building in bounds:
		if not area.intersects(bounds[building]) or building.ground_y - BuildingBuilder.WALL_EMBED_M >= ceiling:
			continue
		# The extruded facade's buried skirt can cut across the expanded parking level.
		var opening := BuildingBuilder.Opening.new()
		opening.start = (pad[0] + pad[3]) * 0.5
		opening.along = along.normalized()
		opening.length = along.length()
		opening.half = TURNAROUND_HALF_M
		opening.top = minf(ceiling, building.ground_y)
		if not openings.has(building.id):
			openings[building.id] = []
		(openings[building.id] as Array).append(opening)


static func _nearby_facade(r: Ramp, bounds: Dictionary) -> String:
	var start := Vector2(r.start.x, r.start.z)
	var drop := r.start.y - r.end.y
	var length := r.length()
	var shallow := minf(length, length * RAMP_DRIVING_HEIGHT_M / drop) if drop > 0.0 else length
	var strip := TerrainBuilder.strip_rect({
		"a": start, "b": start + r.dir * shallow, "half": RAMP_WIDTH_M * 0.5 + WALL_M,
	})
	var search := Rect2(start, Vector2.ZERO).grow(FACADE_REACH_M)
	var best := ""
	var nearest := FACADE_REACH_M
	for b: BuildingBuilder.Building in bounds:
		if not search.intersects(bounds[b], true):
			continue
		var distance := INF
		for ring in b.rings:
			for i in range(ring.size()):
				var p := Geometry2D.get_closest_point_to_segment(start, ring[i], ring[(i + 1) % ring.size()])
				distance = minf(distance, start.distance_to(p))
		if distance > nearest or (distance == nearest and not best.is_empty() and best < b.id):
			continue
		var blocked := false
		for overlap in Geometry2D.intersect_polygons(b.rings[0], strip):
			var pieces: Array[PackedVector2Array] = [overlap]
			for i in range(1, b.rings.size()):
				var remainder: Array[PackedVector2Array] = []
				for piece in pieces:
					remainder.append_array(Geometry2D.clip_polygons(piece, b.rings[i]))
				pieces = remainder
			if not pieces.is_empty():
				blocked = true
				break
		if blocked:
			nearest = distance
			best = b.id
	return best


## Index the terrain aprons whose original banks rise above the ramp walls.
static func aprons_by_chunk(garages: Array[Garage], ground: Callable) -> Dictionary:
	var out := {}
	var coping := COPING_HALF_M
	var reach := Vector3.ONE * (coping + APRON_FLAT_M + APRON_BLEND_M)
	for g in garages:
		for r in g.ramps:
			if r.buried or r.dir.is_zero_approx():
				continue
			var length := r.length()
			var steps := maxi(1, ceili(length / WALL_STEP_M))
			var side := Vector2(-r.dir.y, r.dir.x)
			var high_bank := false
			for i in range(steps + 1):
				var p := r.start.lerp(r.end, float(i) / steps)
				var off := side * (coping + BANK_PROBE_M)
				if ground.call(p.x + off.x, p.z + off.y) > _ramp_wall_top(r) + MAX_BANK_M or ground.call(p.x - off.x, p.z - off.y) > _ramp_wall_top(r) + MAX_BANK_M:
					high_bank = true
					break
			if not high_bank:
				continue
			var apron := {
				"start": r.start, "along": r.dir, "length": length, "half": coping,
				"flat": APRON_FLAT_M, "blend": APRON_BLEND_M, "ramp": r,
			}
			var lo := RoadGeometry.chunk_of(r.start.min(r.end) - reach)
			var hi := RoadGeometry.chunk_of(r.start.max(r.end) + reach)
			for x in range(lo.x, hi.x + 1):
				for z in range(lo.y, hi.y + 1):
					var key := Vector2i(x, z)
					if not out.has(key):
						out[key] = []
					(out[key] as Array).append(apron)
	return out


## Cut overlapping pavement out of the driving space while keeping any deck above it.
static func clear_pavement(mesh: RoadMeshBuilder.ChunkTriangles, holes: Array) -> RoadMeshBuilder.ChunkTriangles:
	var cuts: Array[Array] = []
	for hole: Dictionary in holes:
		var r: Ramp = hole.get("ramp")
		if r != null and not r.dir.is_zero_approx():
			cuts.append(_driving_space(r, RAMP_WIDTH_M * 0.5 + WALL_M))
	return _cut_faces(mesh, cuts)


## Remove ground dressing across the full terrain cut, including a buried ramp's open mouth.
static func clear_terrain_cuts(mesh: RoadMeshBuilder.ChunkTriangles, holes: Array) -> RoadMeshBuilder.ChunkTriangles:
	var cuts: Array[Array] = []
	for hole: Dictionary in holes:
		if not hole.get("clip", false):
			continue
		var a: Vector2 = hole["a"]
		var b: Vector2 = hole["b"]
		var dir := (b - a).normalized()
		if dir.is_zero_approx():
			continue
		var along := Vector3(dir.x, 0.0, dir.y)
		var side := Vector3(-dir.y, 0.0, dir.x)
		var start := Vector3(a.x, 0.0, a.y) - along * CUT_EDGE_MARGIN_M
		var end := Vector3(b.x, 0.0, b.y) + along * CUT_EDGE_MARGIN_M
		var half := float(hole["half"]) + CUT_EDGE_MARGIN_M
		cuts.append([
			Plane(along, start), Plane(-along, end),
			Plane(side, start - side * half), Plane(-side, start + side * half),
		])
	return _cut_faces(mesh, cuts)


static func _driving_space(r: Ramp, half: float, approach_m: float = 0.0) -> Array[Plane]:
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var side := Vector3(-along.z, 0.0, along.x)
	var up := (Vector3.UP + along * ((r.start.y - r.end.y) / r.length())).normalized()
	return [
		Plane(along, r.start - along * approach_m), Plane(-along, r.end),
		Plane(side, r.start - side * half), Plane(-side, r.start + side * half),
		Plane(up, r.start - Vector3.UP * 0.02),
		Plane(-up, r.start + Vector3.UP * RAMP_DRIVING_HEIGHT_M),
	]


static func _cut_faces(mesh: RoadMeshBuilder.ChunkTriangles, cuts: Array[Array], keep_floor: bool = false) -> RoadMeshBuilder.ChunkTriangles:
	if cuts.is_empty() or mesh.is_empty():
		return mesh
	var result := RoadMeshBuilder.ChunkTriangles.new()
	var textured := mesh.uvs.size() == mesh.vertices.size()
	for i in range(0, mesh.vertices.size(), 3):
		var colour := mesh.colors[i]
		if keep_floor and colour == FLOOR_COLOR:
			result.add_triangle(mesh.vertices[i], mesh.vertices[i + 1], mesh.vertices[i + 2], colour)
			continue
		var source := PackedVector3Array([mesh.vertices[i], mesh.vertices[i + 1], mesh.vertices[i + 2]])
		var pieces: Array[PackedVector3Array] = [source]
		for planes in cuts:
			var remaining: Array[PackedVector3Array] = []
			for piece in pieces:
				remaining.append_array(_outside_cut(piece, planes))
			pieces = remaining
		for piece in pieces:
			for j in range(1, piece.size() - 1):
				var a := piece[0]
				var b := piece[j]
				var c := piece[j + 1]
				if (b - a).cross(c - a).length_squared() <= 1e-10:
					continue
				if textured:
					_add_textured_cut(result, a, b, c, mesh, i)
				else:
					result.add_triangle(a, b, c, colour)
	return result


static func _add_textured_cut(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3, c: Vector3, source: RoadMeshBuilder.ChunkTriangles, i: int) -> void:
	# The clipped vertices stay on the source triangle, so its barycentric weights
	# preserve the sidewalk's along/across UVs through the opening.
	var origin := source.vertices[i]
	var ab := source.vertices[i + 1] - origin
	var ac := source.vertices[i + 2] - origin
	var normal := ab.cross(ac)
	var weight_b := ac.cross(normal) / normal.length_squared()
	var weight_c := normal.cross(ab) / normal.length_squared()
	var uv0 := source.uvs[i]
	var uv_ab := source.uvs[i + 1] - uv0
	var uv_ac := source.uvs[i + 2] - uv0
	var uv := PackedVector2Array()
	for p: Vector3 in [a, b, c]:
		var d := p - origin
		uv.append(uv0 + uv_ab * d.dot(weight_b) + uv_ac * d.dot(weight_c))
	out.add_triangle_uv(a, b, c, source.colors[i], uv[0], uv[1], uv[2], source.uv2s[i])


static func _outside_cut(poly: PackedVector3Array, planes: Array) -> Array[PackedVector3Array]:
	# Keep the piece outside each plane, and test the piece inside against the next plane.
	for plane: Plane in planes:
		var outside := true
		for p in poly:
			if plane.distance_to(p) > 0.0:
				outside = false
				break
		if outside:
			return [poly]
	var kept: Array[PackedVector3Array] = []
	for plane: Plane in planes:
		var inside := PackedVector3Array()
		var outside := PackedVector3Array()
		var a := poly[-1]
		var da := plane.distance_to(a)
		for b in poly:
			var db := plane.distance_to(b)
			if (da < 0.0) != (db < 0.0):
				var p := a.lerp(b, da / (da - db))
				inside.append(p)
				outside.append(p)
			if db < 0.0:
				outside.append(b)
			else:
				inside.append(b)
			a = b
			da = db
		if outside.size() >= 3:
			kept.append(outside)
		if inside.size() < 3:
			break
		poly = inside
	return kept


## Build garage structures and lights by chunk, with paved transitions from narrow driveways.
static func build(garages: Array[Garage], ground: Callable = Callable(), graph: RoadGraph = null) -> Dictionary:
	var structure := {}
	var lights := {}
	for g in garages:
		for r in g.ramps:
			if r.dir.is_zero_approx():
				continue
			var out := _bucket(structure, (r.start + r.end) * 0.5)
			var roof_start := 0.0 if r.buried else (_roof_start(g, r, ground) if g.tier == "garage" else INF)
			var neighbour_cuts: Array[Array] = []
			for other in g.ramps:
				if other != r and not other.dir.is_zero_approx():
					# A neighbouring ramp's coping can reach across the driveway at its mouth.
					neighbour_cuts.append(_driving_space(other, RAMP_WIDTH_M * 0.5, RAMP_APPROACH_CUT_M))
			var geometry := RoadMeshBuilder.ChunkTriangles.new() if not neighbour_cuts.is_empty() else out
			_ramp(geometry, r, ground, roof_start, g.ceiling_y)
			if geometry != out:
				geometry = _cut_faces(geometry, neighbour_cuts, true)
				out.vertices.append_array(geometry.vertices)
				out.colors.append_array(geometry.colors)
			_ramp_lights(_bucket(lights, (r.start + r.end) * 0.5), r)
			if r.buried and r.mouth_cut_m > 0.0:
				_mouth_cut(_bucket(structure, r.start), r, ground, g.ceiling_y)
			if g.tier == "door":
				_door(out, r)
			elif not r.buried or r.mouth_cut_m > 0.0:
				_entrance(_bucket(structure, r.start), _bucket(lights, r.start), r)
			if g.tier == "garage" and not r.buried and graph != null:
				_driveway_apron(structure, r, graph)
		if g.tier == "garage" and g.outer.size() >= 3:
			_box(structure, lights, g)
	return {"structure": structure, "lights": lights}


static func _driveway_apron(structure: Dictionary, r: Ramp, graph: RoadGraph) -> void:
	var node := graph.node_id_for_osm(r.osm_id)
	var incident := graph.incident(node)
	if incident.size() != 1:
		return
	var edge: RoadGraph.RoadEdge = graph.edges[incident[0]]
	if edge.road_class != "service" or edge.width_m >= RAMP_WIDTH_M or edge.tunnel or edge.layer < 0:
		return
	if r.start.distance_to(graph.end_point(edge, node)) > DRIVEWAY_JOIN_TOLERANCE_M:
		return
	var length := RoadGeometry.length_xz(edge.polyline)
	if length < MOUTH_APPROACH_M:
		return
	var from_m := MOUTH_APPROACH_M if node == edge.from_node else length - MOUTH_APPROACH_M
	var approach := RoadGeometry.point_at(edge.polyline, from_m)
	var delta := Vector2(r.start.x - approach.x, r.start.z - approach.z)
	if delta.dot(r.dir) <= 0.0 or absf(delta.cross(r.dir)) > WALL_M:
		return
	# Stay below the road ribbon and flare to the full ramp width. This keeps a wheel
	# on the driveway where a junction cap retreats or the ribbon leaves a low shoulder.
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var outer := side * (edge.width_m * 0.5)
	var inner := side * (RAMP_WIDTH_M * 0.5)
	_quad(_bucket(structure, r.start), approach - outer, approach + outer,
		r.start - inner, r.start + inner, Vector3.UP, FLOOR_COLOR)


static func _bucket(buckets: Dictionary, p: Vector3) -> RoadMeshBuilder.ChunkTriangles:
	var c := RoadGeometry.chunk_of(p)
	if not buckets.has(c):
		buckets[c] = RoadMeshBuilder.ChunkTriangles.new()
	return buckets[c]


static func _quad(out: RoadMeshBuilder.ChunkTriangles, p0: Vector3, p1: Vector3, q0: Vector3, q1: Vector3, outward: Vector3, color: Color) -> void:
	BarrierBuilder._quad_facing(out, p0, p1, q0, q1, outward, color)


static func _ramp_edge_span(a: Vector2, b: Vector2, r: Ramp, half: float) -> Vector2:
	return TerrainBuilder.strip_edge_span(a, b, Vector2(r.start.x, r.start.z), r.dir, half, 0.0, r.length())


static func _opening_start(poly: PackedVector2Array, r: Ramp) -> float:
	var start := Vector2(r.start.x, r.start.z)
	if Geometry2D.is_point_in_polygon(start, poly):
		return 0.0
	var first := INF
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var span := _ramp_edge_span(a, b, r, RAMP_WIDTH_M * 0.5 + WALL_M)
		if span.x <= span.y:
			var enter := minf((a.lerp(b, span.x) - start).dot(r.dir), (a.lerp(b, span.y) - start).dot(r.dir))
			first = minf(first, enter)
	return first


static func _roof_start(g: Garage, r: Ramp, ground: Callable) -> float:
	var length := r.length()
	var first := minf(length - FOOT_COVER_M, minf(r.facade_at_m, _opening_start(g.outer, r)))
	# Extend the cover uphill while the roof height fits below the surrounding ground.
	if ground.is_valid():
		var d := first - WALL_STEP_M
		while d > PORTAL_INSET_M:
			var p := r.start.lerp(r.end, d / length)
			if ground.call(p.x, p.z) < _ramp_roof_y(r, d, length, g.ceiling_y):
				break
			first = d
			d -= WALL_STEP_M
	return maxf(PORTAL_INSET_M * 2.0, first - RAMP_JOIN_EPSILON_M)


static func _ramp_roof_y(r: Ramp, d: float, length: float, garage_ceiling: float) -> float:
	var ceiling := garage_ceiling
	if r.facade_ground_y > ceiling:
		# The building's ground floor covers the entrance. Drop to the garage ceiling at the foot.
		ceiling = lerpf(garage_ceiling, r.facade_ground_y, clampf((length - d) / FOOT_COVER_M, 0.0, 1.0))
	return maxf(lerpf(r.start.y, r.end.y, d / length) + RAMP_DRIVING_HEIGHT_M, ceiling)


## Build the ramp floor, split retaining walls, and the roof where the ramp meets its level.
static func _ramp(out: RoadMeshBuilder.ChunkTriangles, r: Ramp, ground: Callable, roof_start: float, ceiling_y: float) -> void:
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var h := RAMP_WIDTH_M * 0.5
	var slab := Vector3.UP * ROOF_SLAB_M
	_quad(out, r.start - side * h, r.start + side * h, r.end - side * h, r.end + side * h, Vector3.UP, FLOOR_COLOR)
	var length := r.length()
	var steps := maxi(1, ceili(length / WALL_STEP_M))
	var stations := PackedFloat32Array([0.0])
	for i in range(1, steps + 1):
		stations.append(length * i / steps)
	if roof_start < length:
		stations.append(roof_start)
		var drop := r.start.y - r.end.y
		if drop > 0.0:
			var join := length * (r.start.y + RAMP_DRIVING_HEIGHT_M - maxf(ceiling_y, r.facade_ground_y)) / drop
			if join > roof_start and join < length:
				stations.append(join)
		if r.facade_ground_y > ceiling_y and length - FOOT_COVER_M > roof_start:
			stations.append(length - FOOT_COVER_M)
		stations.sort()
	for i in range(1, stations.size()):
		var d0 := stations[i - 1]
		var d1 := stations[i]
		if is_equal_approx(d0, d1):
			continue
		var a := r.start.lerp(r.end, d0 / length)
		var b := r.start.lerp(r.end, d1 / length)
		var covered := d0 + RAMP_JOIN_EPSILON_M >= roof_start
		var a_roof := Vector3(a.x, _ramp_roof_y(r, d0, length, ceiling_y), a.z)
		var b_roof := Vector3(b.x, _ramp_roof_y(r, d1, length, ceiling_y), b.z)
		if covered:
			var width := side * (h + WALL_M)
			_quad(out, a_roof - width, a_roof + width, b_roof - width, b_roof + width, Vector3.DOWN, CEILING_COLOR)
			_quad(out, a_roof - width + slab, a_roof + width + slab, b_roof - width + slab, b_roof + width + slab, Vector3.UP, CEILING_COLOR)
			if absf(d0 - roof_start) <= RAMP_JOIN_EPSILON_M:
				_quad(out, a_roof - width, a_roof + width, a_roof - width + slab, a_roof + width + slab, -along, CEILING_COLOR)
		for sgn: float in [-1.0, 1.0]:
			var outward := side * sgn
			var off := outward * WALL_M
			var cope := outward * COPING_M
			var a_inner := a + outward * h
			var b_inner := b + outward * h
			if r.buried:
				_quad(out, a_inner, Vector3(a_inner.x, a_roof.y, a_inner.z),
					b_inner, Vector3(b_inner.x, b_roof.y, b_inner.z), -outward, WALL_COLOR)
				continue
			var a_top := _sample_wall_top(r, a_inner, outward, ground)
			var b_top := _sample_wall_top(r, b_inner, outward, ground)
			if covered:
				# Continue both inner walls up to the roof wherever the ground is lower.
				# Keep coping at ground level outside the tunnel.
				var a_wall := Vector3(a_inner.x, maxf(a_roof.y, a_top.y), a_inner.z)
				var b_wall := Vector3(b_inner.x, maxf(b_roof.y, b_top.y), b_inner.z)
				_quad(out, a_inner, a_wall, b_inner, b_wall, -outward, WALL_COLOR)
				var a_outer := Vector3(a_inner.x, maxf(a_roof.y + ROOF_SLAB_M, a_top.y), a_inner.z) + off
				var b_outer := Vector3(b_inner.x, maxf(b_roof.y + ROOF_SLAB_M, b_top.y), b_inner.z) + off
				if a_outer.y > a_top.y or b_outer.y > b_top.y:
					_quad(out, a_top + off, a_outer, b_top + off, b_outer, outward, WALL_COLOR)
			else:
				_quad(out, a_inner, a_top, b_inner, b_top, -outward, WALL_COLOR)
			_quad(out, a_top, a_top + off, b_top, b_top + off, Vector3.UP, WALL_COLOR)
			_quad(out, a_top + off, a_top + off + cope, b_top + off, b_top + off + cope, Vector3.UP, WALL_COLOR)


## The open cut in front of a buried ramp: walls up to the bank either side, coping over the
## terrain cut's edge, and a face wall from the roof slab up to the ground over the mouth.
static func _mouth_cut(out: RoadMeshBuilder.ChunkTriangles, r: Ramp, ground: Callable, ceiling_y: float) -> void:
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var h := RAMP_WIDTH_M * 0.5
	var steps := maxi(1, ceili(r.mouth_cut_m / WALL_STEP_M))
	for i in range(steps):
		var a := r.start - along * (r.mouth_cut_m * (1.0 - float(i) / steps))
		var b := r.start - along * (r.mouth_cut_m * (1.0 - float(i + 1) / steps))
		for sgn: float in [-1.0, 1.0]:
			var outward := side * sgn
			var off := outward * WALL_M
			var a_inner := a + outward * h
			var b_inner := b + outward * h
			var a_top := Vector3(a_inner.x, maxf(a_inner.y, _bank_y(ground, a_inner + outward * HOLE_PAD_M)), a_inner.z)
			var b_top := Vector3(b_inner.x, maxf(b_inner.y, _bank_y(ground, b_inner + outward * HOLE_PAD_M)), b_inner.z)
			_quad(out, a_inner, a_top, b_inner, b_top, -outward, WALL_COLOR)
			_quad(out, a_top, a_top + off, b_top, b_top + off, Vector3.UP, WALL_COLOR)
			_quad(out, a_top + off, a_top + off + outward * COPING_M, b_top + off, b_top + off + outward * COPING_M, Vector3.UP, WALL_COLOR)
	var length := r.length()
	var slab_top := _ramp_roof_y(r, 0.0, length, ceiling_y) + ROOF_SLAB_M
	var w := side * (h + WALL_M)
	var face_top := slab_top
	for across: float in [-1.0, 0.0, 1.0]:
		face_top = maxf(face_top, _bank_y(ground, r.start + w * across - along * MOUTH_CUT_STEP_M))
	if face_top > slab_top:
		var lo := Vector3(r.start.x, slab_top, r.start.z)
		var hi := Vector3(r.start.x, face_top, r.start.z)
		_quad(out, lo - w, lo + w, hi - w, hi + w, -along, WALL_COLOR)


static func _bank_y(ground: Callable, p: Vector3) -> float:
	if not ground.is_valid():
		return p.y
	var y: float = ground.call(p.x, p.z)
	return y if is_finite(y) else p.y


static func _sample_wall_top(r: Ramp, inner: Vector3, side: Vector3, ground: Callable) -> Vector3:
	var top := _ramp_wall_top(r)
	if ground.is_valid():
		var coping := inner + side * (WALL_M + COPING_M)
		var bank := coping + side * BANK_PROBE_M
		for p: Vector3 in [inner + side * WALL_M, coping, bank]:
			var y: float = ground.call(p.x, p.z)
			if is_finite(y):
				top = maxf(top, y if p != bank else y - MAX_BANK_M + WALL_SAMPLE_PAD_M)
	return Vector3(inner.x, top, inner.z)


## Light strips down both ramp walls, so a ramp reads as a way in and not a pit (#89, #90).
static func _ramp_lights(out: RoadMeshBuilder.ChunkTriangles, r: Ramp) -> void:
	var side := Vector3(-r.dir.y, 0.0, r.dir.x)
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var length := r.length()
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
	var base := r.start + along * PORTAL_INSET_M
	var street := r.start.y + 0.25
	var bar_y := street + CLEARANCE_M
	for sgn: float in [-1.0, 1.0]:  # posts on the wall tops
		BridgeBuilder._box(out, Vector3(base.x, bar_y + HEADER_DEPTH_M, base.z) + side * (hw * sgn), along, side, 0.2, 0.2, bar_y + HEADER_DEPTH_M - street, WALL_COLOR)
	BridgeBuilder._box(out, Vector3(base.x, bar_y + HEADER_DEPTH_M, base.z), side, along, hw + 0.2, 0.25, HEADER_DEPTH_M, WALL_COLOR)  # header beam
	# Clearance bar: yellow and black stripes under the beam, facing the street.
	var n := 8
	for i in range(n):
		var a := -hw + (2.0 * hw) * float(i) / n
		var b := -hw + (2.0 * hw) * float(i + 1) / n
		var c := Color(0.95, 0.78, 0.1) if i % 2 == 0 else Color(0.08, 0.08, 0.08)
		var f := r.start
		_quad(out, Vector3(f.x, bar_y - 0.25, f.z) + side * a, Vector3(f.x, bar_y - 0.25, f.z) + side * b, Vector3(f.x, bar_y, f.z) + side * a, Vector3(f.x, bar_y, f.z) + side * b, -along, c)
	# The sign: a blue panel above the beam's middle, the letter in the glow mesh just in front.
	# A buried ramp's face wall stands on the mouth line: keep the panel in front of it.
	var panel_out := 0.26 + (SIGN_FACE_CLEAR_M if r.buried else 0.0)
	var panel_c := Vector3(base.x, bar_y + HEADER_DEPTH_M + SIGN_M * 0.5 + 0.1, base.z) - along * panel_out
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
	var top := r.end.y + maxf(DOOR_H_M, RAMP_DRIVING_HEIGHT_M) if r.buried else r.start.y + PORTAL_ABOVE_M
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


## Build exact floor and ceiling outlines and split the walls at each opening.
static func _box(structure: Dictionary, lights: Dictionary, g: Garage) -> void:
	var half := RAMP_WIDTH_M * 0.5 + WALL_M
	var strips: Array[PackedVector2Array] = []
	for r in g.ramps:
		var strip := TerrainBuilder.strip_rect({"a": Vector2(r.start.x, r.start.z), "b": Vector2(r.end.x, r.end.z), "half": half})
		if not strip.is_empty():
			strips.append(strip)
	var floor := _triangles(g.outer) if g.holes.is_empty() else g.floor_parts
	for part in floor:
		var bounds := _bounds(part)
		var centre := bounds.get_center()
		if part.size() == 3:
			centre = (part[0] + part[1] + part[2]) / 3.0
		var out := _bucket(structure, Vector3(centre.x, g.floor_y, centre.y))
		var a := part[0]
		for i in range(1, part.size() - 1):
			var b := part[i]
			var c := part[i + 1]
			_tri_up(out, Vector3(a.x, g.floor_y, a.y), Vector3(b.x, g.floor_y, b.y), Vector3(c.x, g.floor_y, c.y), FLOOR_COLOR)
		var pieces: Array[PackedVector2Array] = [part]
		for strip in strips:
			var remainder: Array[PackedVector2Array] = []
			for piece in pieces:
				remainder.append_array(TerrainBuilder.subtract_convex(piece, strip))
			pieces = remainder
		for piece in pieces:
			var p := piece[0]
			for j in range(1, piece.size() - 1):
				var q := piece[j]
				var s := piece[j + 1]
				var pa := Vector3(p.x, g.ceiling_y, p.y)
				var pb := Vector3(q.x, g.ceiling_y, q.y)
				var pc := Vector3(s.x, g.ceiling_y, s.y)
				if (pb - pa).cross(pc - pa).y > 0.0:
					out.add_triangle(pa, pb, pc, CEILING_COLOR)
				else:
					out.add_triangle(pa, pc, pb, CEILING_COLOR)
	_box_walls(structure, g, half)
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


static func _box_walls(structure: Dictionary, g: Garage, half: float) -> void:
	var reverse_winding := _signed_area(g.outer) > 0.0
	for ring: PackedVector2Array in [g.outer] + g.holes:
		for i in range(ring.size()):
			for panel in _box_wall_panels(ring[i], ring[(i + 1) % ring.size()], g, half):
				var low := panel[0]
				var high := panel[0]
				for p in panel:
					low = low.min(p)
					high = high.max(p)
				var out := _bucket(structure, (low + high) * 0.5)
				var a := panel[0]
				for j in range(1, panel.size() - 1):
					var b := panel[j + 1] if reverse_winding else panel[j]
					var c := panel[j] if reverse_winding else panel[j + 1]
					if not (b - a).cross(c - a).is_zero_approx():
						out.add_triangle(a, b, c, WALL_COLOR)


static func _box_wall_panels(a: Vector2, b: Vector2, g: Garage, half: float) -> Array[PackedVector3Array]:
	var p := Vector3(a.x, g.floor_y, a.y)
	var q := Vector3(b.x, g.floor_y, b.y)
	var up := Vector3.UP * (g.ceiling_y - g.floor_y)
	var panels: Array[PackedVector3Array] = [PackedVector3Array([p, q, q + up, p + up])]
	var along_edge := (q - p).normalized()
	for r in g.ramps:
		if r.dir.is_zero_approx():
			continue
		var span := _ramp_edge_span(a, b, r, half)
		if span.x >= span.y:
			continue
		# Cut only the part of the original opening above the driving surface.
		var along_ramp := Vector3(r.dir.x, 0.0, r.dir.y)
		var floor_normal := (Vector3.UP + along_ramp * ((r.start.y - r.end.y) / r.length())).normalized()
		var opening: Array[Plane] = [
			Plane(along_edge, p.lerp(q, span.x)), Plane(-along_edge, p.lerp(q, span.y)),
			Plane(floor_normal, r.start),
		]
		var remaining: Array[PackedVector3Array] = []
		for panel in panels:
			remaining.append_array(_outside_cut(panel, opening))
		panels = remaining
	return panels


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
