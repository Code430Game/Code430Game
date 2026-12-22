class_name MapExtent
extends RefCounted
## Where the loaded map is (add-map-horizon): the chunk cells it covers, in the map's own grid
## (so a turned grid, add-rotated-map-grid, gives turned edges for free).
##
## A district set covers its districts' border rectangles; a single pack its border, or the
## chunks its terrain has. The edge is every side of a covered cell whose neighbour isn't
## covered, merged into straight runs: that is where the invisible walls stand and what the
## maps draw. Heights along the edge (`samples`) seed the horizon past it.

var chunk_m: float = 256.0
var cells: Dictionary = {}  # Vector2i -> true


## The extent covering the chunk rectangles `rects` (x0..x1-1 by z0..z1-1, like a border).
static func from_rects(rects: Array[Rect2i], chunk_size_m: float = 256.0) -> MapExtent:
	var e := MapExtent.new()
	e.chunk_m = chunk_size_m
	for r in rects:
		for x in range(r.position.x, r.end.x):
			for z in range(r.position.y, r.end.y):
				e.cells[Vector2i(x, z)] = true
	return e


## The extent covering exactly these chunk cells.
static func from_cells(coords: Array, chunk_size_m: float = 256.0) -> MapExtent:
	var e := MapExtent.new()
	e.chunk_m = chunk_size_m
	for c: Vector2i in coords:
		e.cells[c] = true
	return e


func is_empty() -> bool:
	return cells.is_empty()


## Whether the point (local x, z) lies on a covered chunk.
func covers(p: Vector2) -> bool:
	return cells.has(Vector2i(floori(p.x / chunk_m), floori(p.y / chunk_m)))


## The axis-aligned bounds of every covered chunk, in metres.
func bounds() -> Rect2:
	if cells.is_empty():
		return Rect2()
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	return Rect2(Vector2(lo) * chunk_m, Vector2(hi - lo + Vector2i.ONE) * chunk_m)


## The edge as straight runs: [{"a": Vector2, "b": Vector2, "out": Vector2}], `out` the unit
## direction off the map. Sorted, so the same extent always gives the same list.
func edges() -> Array:
	# Unit sides keyed by (line, outward side) and a position along it; then runs of
	# consecutive positions merge into one edge.
	var sides: Dictionary = {}  # [axis, line, out sign] -> Array[int]
	for c: Vector2i in cells:
		for d: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			if cells.has(c + d):
				continue
			var key: Array
			if d.x == 0:
				key = [0, c.y + (1 if d.y > 0 else 0), d.y]  # a side along x at z = line
				sides.get_or_add(key, []).append(c.x)
			else:
				key = [1, c.x + (1 if d.x > 0 else 0), d.x]  # a side along z at x = line
				sides.get_or_add(key, []).append(c.y)
	var keys := sides.keys()
	keys.sort()
	var out: Array = []
	for key: Array in keys:
		var at: Array = sides[key]
		at.sort()
		var start: int = at[0]
		var prev: int = at[0]
		for i in range(1, at.size() + 1):
			if i < at.size() and int(at[i]) == prev + 1:
				prev = at[i]
				continue
			out.append(_edge(key, start, prev + 1))
			if i < at.size():
				start = at[i]
				prev = at[i]
	return out


func _edge(key: Array, from: int, to: int) -> Dictionary:
	var line := float(key[1]) * chunk_m
	if int(key[0]) == 0:
		return {"a": Vector2(from * chunk_m, line), "b": Vector2(to * chunk_m, line), "out": Vector2(0, signf(key[2]))}
	return {"a": Vector2(line, from * chunk_m), "b": Vector2(line, to * chunk_m), "out": Vector2(signf(key[2]), 0)}


## Points every `step_m` along every edge (both ends included), each with the ground height
## just inside the map from `ground` (x, z -> height or NAN; NAN samples are dropped):
## [{"at": Vector2, "h": float}].
func samples(ground: Callable, step_m: float = 64.0) -> Array:
	var out: Array = []
	for e: Dictionary in edges():
		var a: Vector2 = e["a"]
		var b: Vector2 = e["b"]
		var inward: Vector2 = -(e["out"] as Vector2) * 0.5
		var along := (b - a).normalized() * 0.5
		var n := maxi(1, ceili(a.distance_to(b) / step_m))
		for i in range(n + 1):
			var p := a.lerp(b, float(i) / n)
			# Probe inside the map: inward, and at the run's ends toward its middle too, so a
			# corner's probe never lands on the (excluded) far side of the chunk grid.
			var probe := p + inward + (along if i == 0 else (-along if i == n else Vector2.ZERO))
			var h: float = ground.call(probe.x, probe.y)
			if not is_nan(h):
				out.append({"at": p, "h": h})
	return out
