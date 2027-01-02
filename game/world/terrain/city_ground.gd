class_name CityGround
extends RefCounted
## Which ground is paved (add-paved-city-ground). Downtown the gaps between buildings are asphalt
## and concrete, not lawn. Nothing in a map says so, so the game works it out from what the map
## holds: a spot is city ground when enough of what surrounds it is built on and the nearest
## building is not a house, outside parks, water and yards (city_ground_config.json).
##
## How: each chunk gets a grid of points, one per ground height, with a margin round it wide
## enough that neighbouring chunks agree along their shared edge. Every footprint is filled into
## it, the built share is blurred over the surroundings, and two distance sweeps find whether a
## shop or a house is nearer. `setup` runs once per map; `for_chunk` only reads, so chunks may be
## built on worker threads.

const CONFIG_PATH := "res://world/terrain/city_ground_config.json"
const FAR := 1e9
const GREEN_MARGIN_M := 8.0  # a park just over a chunk edge keeps the points beside it green

## One chunk's share of the map.
class Cell:
	extends RefCounted
	var shops: Array[PackedVector2Array] = []  # any building people do not live in a house of
	var houses: Array[PackedVector2Array] = []
	var built: Array[PackedVector2Array] = []  # sheds, lots, and roads and walks as quads
	var green: Array[PackedVector2Array] = []  # parks, woods, water, yards: never paved


var config: Dictionary = {}
var _cells: Dictionary[Vector2i, Cell] = {}
var _chunk_m: float = RoadGeometry.CHUNK_SIZE_M


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY:
		config = parsed
	else:
		push_error("CityGround: cannot read %s" % CONFIG_PATH)


## Sorts a loaded map's footprints by the chunks they can matter to.
func setup(buildings: Array[BuildingBuilder.Building], graph: RoadGraph, lots: Array[ParkingLotBuilder.Lot],
		green_areas: Array, water: Array[WaterBuilder.WaterPolygon], yards: Dictionary) -> void:
	_cells.clear()
	if config.is_empty():
		return
	var reach := _margin_m()
	var ignored: Array = config["ignored_kinds"]
	for b in buildings:
		if b.rings.is_empty():
			continue
		for cell in _around(b.rings[0], reach):
			if b.kind in ignored:
				cell.built.append(b.rings[0])
			elif HouseBuilder.is_house(b):
				cell.houses.append(b.rings[0])
			else:
				cell.shops.append(b.rings[0])
	for id in graph.sorted_edge_ids():
		var e: RoadGraph.RoadEdge = graph.edges[id]
		if not e.tunnel:
			_add_ribbon(e.polyline, e.width_m, reach)
	for w in graph.pedestrian:
		if not w.covered:
			_add_ribbon(w.polyline, w.width_m, reach)
	for lot in lots:
		for cell in _around(lot.outer, reach):
			cell.built.append(lot.outer)
	for a: Dictionary in green_areas:
		_add_green(a["vertices"], a["triangles"])
	for w in water:
		_add_green(w.vertices, w.triangles)
	for coord: Vector2i in yards:
		for y: YardBuilder.Yard in yards[coord]["yards"]:
			for area in y.areas:
				_cell(coord).green.append(area.outer)


## How paved each of the chunk's ground heights is, 0 or 1, row by row from the north-west; empty
## when none of it is.
func for_chunk(ch: TerrainBuilder.ChunkHeights) -> PackedFloat32Array:
	var cell: Cell = _cells.get(Vector2i(ch.cx, ch.cz))
	if cell == null or cell.shops.is_empty():
		return PackedFloat32Array()
	var res := ch.resolution_m
	var margin := ceili(_margin_m() / res)
	var n := ch.samples + 2 * margin
	var origin := Vector2(ch.cx, ch.cz) * (ch.samples - 1) * res - Vector2.ONE * margin * res
	var built := _blank(n, 0.0)
	var shop := _blank(n, FAR)
	var house := _blank(n, FAR)
	for ring in cell.shops:
		_fill(built, n, origin, res, ring, 1.0)
		_fill(shop, n, origin, res, ring, 0.0)
	for ring in cell.houses:
		_fill(built, n, origin, res, ring, 1.0)
		_fill(house, n, origin, res, ring, 0.0)
	for ring in cell.built:
		_fill(built, n, origin, res, ring, 1.0)
	var green := _blank(n, 0.0)
	for ring in cell.green:
		_fill(green, n, origin, res, ring, 1.0)
	var half := roundi(float(config["blur_m"]) / res)
	var share := _blur(_blur(built, n, half), n, half)
	_spread(shop, n)
	_spread(house, n)
	var need := float(config["built_share"])
	var near := float(config["building_reach_m"]) / res
	var out := PackedFloat32Array()
	out.resize(ch.samples * ch.samples)
	var any := false
	for r in range(ch.samples):
		for c in range(ch.samples):
			var i := (r + margin) * n + c + margin
			if share[i] < need or shop[i] > near or shop[i] >= house[i] or _touches(green, n, i):
				continue
			out[r * ch.samples + c] = 1.0
			any = true
	return out if any else PackedFloat32Array()


## How paved the ground is at a spot inside the chunk, between its points.
static func sample(ch: TerrainBuilder.ChunkHeights, paved: PackedFloat32Array, x: float, z: float) -> float:
	var at := Vector2(x, z) / ch.resolution_m - Vector2(ch.cx, ch.cz) * (ch.samples - 1)
	at = at.clamp(Vector2.ZERO, Vector2.ONE * (ch.samples - 1.001))
	var c := int(at.x)
	var r := int(at.y)
	var i := r * ch.samples + c
	return lerpf(lerpf(paved[i], paved[i + 1], at.x - c),
		lerpf(paved[i + ch.samples], paved[i + ch.samples + 1], at.x - c), at.y - r)


## Everything that can change a point of a chunk lies this close to it.
func _margin_m() -> float:
	return maxf(2.0 * float(config["blur_m"]), float(config["building_reach_m"]))


func _cell(coord: Vector2i) -> Cell:
	if not _cells.has(coord):
		_cells[coord] = Cell.new()
	return _cells[coord]


## The chunks within `reach` of a shape's bounds.
func _around(shape: PackedVector2Array, reach: float) -> Array[Cell]:
	var out: Array[Cell] = []
	if shape.is_empty():
		return out
	var box := Rect2(shape[0], Vector2.ZERO)
	for p in shape:
		box = box.expand(p)
	box = box.grow(reach)
	var low := Vector2i((box.position / _chunk_m).floor())
	var high := Vector2i((box.end / _chunk_m).floor())
	for cz in range(low.y, high.y + 1):
		for cx in range(low.x, high.x + 1):
			out.append(_cell(Vector2i(cx, cz)))
	return out


func _add_ribbon(line: PackedVector3Array, width_m: float, reach: float) -> void:
	for i in range(line.size() - 1):
		var a := Vector2(line[i].x, line[i].z)
		var b := Vector2(line[i + 1].x, line[i + 1].z)
		if a.is_equal_approx(b):
			continue
		var side := (b - a).normalized().orthogonal() * width_m * 0.5
		var quad := PackedVector2Array([a + side, b + side, b - side, a - side])
		for cell in _around(quad, reach):
			cell.built.append(quad)


func _add_green(vertices: PackedVector2Array, triangles: PackedInt32Array) -> void:
	for t in range(0, triangles.size() - 2, 3):
		var tri := PackedVector2Array([vertices[triangles[t]], vertices[triangles[t + 1]], vertices[triangles[t + 2]]])
		for cell in _around(tri, GREEN_MARGIN_M):
			cell.green.append(tri)


static func _blank(n: int, value: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n * n)
	out.fill(value)
	return out


## Writes `value` to every grid point inside the ring (even-odd, row by row).
static func _fill(grid: PackedFloat32Array, n: int, origin: Vector2, res: float, ring: PackedVector2Array, value: float) -> void:
	var low := INF
	var high := -INF
	for p in ring:
		low = minf(low, p.y)
		high = maxf(high, p.y)
	var count := ring.size()
	for r in range(maxi(ceili((low - origin.y) / res), 0), mini(floori((high - origin.y) / res), n - 1) + 1):
		var z := origin.y + r * res
		var crossings := PackedFloat32Array()
		for i in range(count):
			var a := ring[i]
			var b := ring[(i + 1) % count]
			if (a.y <= z) != (b.y <= z):
				crossings.append((a.x + (b.x - a.x) * (z - a.y) / (b.y - a.y) - origin.x) / res)
		crossings.sort()
		for k in range(0, crossings.size() - 1, 2):
			for c in range(maxi(ceili(crossings[k]), 0), mini(floori(crossings[k + 1]), n - 1) + 1):
				grid[r * n + c] = value


## Mean over `half` points each way, rows then columns, with running sums. Past the edge is empty.
static func _blur(grid: PackedFloat32Array, n: int, half: int) -> PackedFloat32Array:
	var out := grid
	var scale := 1.0 / (2 * half + 1)
	for pass_step: Vector2i in [Vector2i(1, n), Vector2i(n, 1)]:  # along, between lines
		var from := out
		out = PackedFloat32Array()
		out.resize(n * n)
		for line in range(n):
			var base := line * pass_step.y
			var sum := 0.0
			for k in range(half):
				sum += from[base + k * pass_step.x]
			for k in range(n):
				if k + half < n:
					sum += from[base + (k + half) * pass_step.x]
				if k - half - 1 >= 0:
					sum -= from[base + (k - half - 1) * pass_step.x]
				out[base + k * pass_step.x] = sum * scale
	return out


## Turns zeros among FARs into the distance to the nearest zero, in points (two chamfer sweeps).
static func _spread(grid: PackedFloat32Array, n: int) -> void:
	for r in range(1, n):
		for c in range(1, n - 1):
			var i := r * n + c
			grid[i] = minf(grid[i], minf(minf(grid[i - 1], grid[i - n]) + 1.0, minf(grid[i - n - 1], grid[i - n + 1]) + 1.414))
	for r in range(n - 2, -1, -1):
		for c in range(n - 2, 0, -1):
			var i := r * n + c
			grid[i] = minf(grid[i], minf(minf(grid[i + 1], grid[i + n]) + 1.0, minf(grid[i + n - 1], grid[i + n + 1]) + 1.414))


## True when the point or one beside it is green: pavement fades out before a park, not in it.
static func _touches(green: PackedFloat32Array, n: int, i: int) -> bool:
	for dr: int in [-n, 0, n]:
		if green[i + dr - 1] + green[i + dr] + green[i + dr + 1] > 0.0:
			return true
	return false
