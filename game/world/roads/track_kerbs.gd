class_name TrackKerbs
extends RefCounted
## Red and white kerbs beside a race track's corners (add-track-kerbs).
##
## Approach: named raceway edges are chained end to end into whole laps (an unnamed pit lane or
## connector gets no kerbs). The chain is sampled every couple of metres and its bend measured
## over a window. A corner is a run bending one way tighter than `max_radius_m` that turns far
## enough. Each marks its inside around the middle of its turn (the apex) and its outside from
## just before its end to a little way past it (the exit). Marks that would lie on another road,
## near one, or on the track itself are dropped, and each remaining run becomes a sloped strip
## along the ribbon's edge, in alternating stripes. Both ends slope down to the ground and are cut
## at 45 degrees, back to the track's edge; a kerb on a corner's inside is deeper than one at its exit. The
## strips join the barriers' mesh, so they are solid. `contains` answers whether a wheel is on
## one, for the rumble. Tunables are in track_kerbs.json.

const RULES_PATH := "res://world/roads/track_kerbs.json"
const CELL_M := 8.0
const MIN_DEPTH_M := 0.05  # the tip of a kerb's end
const SPACING_SLACK_M := 0.05  # clearances are checked at points up to a metre apart

static var _rules: Dictionary = {}
static var _pit_name: RegEx

var chunks: Dictionary = {}  # Vector2i -> RoadMeshBuilder.ChunkTriangles
var strips: Array[Dictionary] = []  # {"side": 1 right / -1 left, "length_m", "width_m", "points": the track-side line}
var _cells: Dictionary = {}  # Vector2i -> Array of [quad PackedVector2Array, height]


## One lap of track, or an open run of it.
class Chain:
	extends RefCounted
	var points := PackedVector3Array()
	var widths := PackedFloat32Array()
	var at := PackedFloat32Array()  # metres along, per point
	var normals := PackedVector2Array()
	var closed := false
	var edge_ids: Dictionary = {}

	func length() -> float:
		return at[at.size() - 1]

	## The segment holding `s` and the share of the way along it.
	func locate(s: float) -> Vector2:
		var want := fposmod(s, length()) if closed else clampf(s, 0.0, length())
		var i := clampi(at.bsearch(want, false) - 1, 0, points.size() - 2)
		return Vector2(i, clampf((want - at[i]) / maxf(at[i + 1] - at[i], 0.001), 0.0, 1.0))

	func centre(s: float) -> Vector3:
		var l := locate(s)
		return points[int(l.x)].lerp(points[int(l.x) + 1], l.y)

	## A point `out` metres beyond the ribbon's edge on `side`; matches the road mesh's edge.
	func beyond(s: float, side: float, out: float) -> Vector3:
		var l := locate(s)
		return _offset(int(l.x), side, out).lerp(_offset(int(l.x) + 1, side, out), l.y)

	func _offset(i: int, side: float, out: float) -> Vector3:
		var n := normals[i] * side * (widths[i] * 0.5 + out)
		return points[i] + Vector3(n.x, 0.0, n.y)


## The tunables (track_kerbs.json).
static func rules() -> Dictionary:
	if _rules.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
		if parsed is Dictionary:
			_rules = parsed
		else:
			push_error("TrackKerbs: cannot read %s" % RULES_PATH)
	return _rules


## Kerbs for every race track in the graph; none on a map without one.
static func build(graph: RoadGraph) -> TrackKerbs:
	var out := TrackKerbs.new()
	if graph == null or rules().is_empty():
		return out
	for chain in _chains(graph):
		out._add_chain(chain, graph)
	return out


## True when a point (a wheel's contact) is on a kerb.
func contains(p: Vector3) -> bool:
	var at := Vector2(p.x, p.z)
	for entry: Array in _cells.get(_cell(at), []):
		if absf(p.y - float(entry[1])) < float(rules()["feel"]["level_m"]) and Geometry2D.is_point_in_polygon(at, entry[0]):
			return true
	return false


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL_M)), int(floor(p.y / CELL_M)))


## Named raceway edges joined end to end, in a stable order. A piece that may be driven both ways
## can be mapped either way round, so each step is an edge and whether it runs `from` to `to`.
static func _chains(graph: RoadGraph) -> Array[Chain]:
	var at_node: Dictionary = {}  # node id -> Array of steps leaving it
	var ids: Array = graph.edges.keys()
	ids.sort()
	var track: Array[RoadGraph.RoadEdge] = []
	for id in ids:
		var e: RoadGraph.RoadEdge = graph.edges[id]
		if e.road_class != "raceway" or e.name == "" or _is_pit_lane(e.name) or e.polyline.size() < 2:
			continue
		track.append(e)
		at_node.get_or_add(e.from_node, []).append([e, true])
		at_node.get_or_add(e.to_node, []).append([e, false])
	var used: Dictionary = {}
	var out: Array[Chain] = []
	for first in track:
		if used.has(first.id):
			continue
		used[first.id] = true
		var run: Array = [[first, true]]
		while _first_node(run[0]) != _last_node(run[-1]):
			var next := _onward(run[-1], at_node.get(_last_node(run[-1]), []), used, true)
			if next.is_empty():
				break
			run.append(next)
		while _first_node(run[0]) != _last_node(run[-1]):
			var before := _onward(run[0], at_node.get(_first_node(run[0]), []), used, false)
			if before.is_empty():
				break
			run.push_front(before)
		out.append(_chain(run))
	return out


## A pit lane by its name, as the importer tells one: "Pit Straight" is a piece of the track.
static func _is_pit_lane(name: String) -> bool:
	if _pit_name == null:
		_pit_name = RegEx.create_from_string("(?i)" + str(rules()["pit_lane_name"]))
	return _pit_name.search(name) != null


static func _first_node(step: Array) -> String:
	return step[0].from_node if step[1] else step[0].to_node


static func _last_node(step: Array) -> String:
	return step[0].to_node if step[1] else step[0].from_node


## The unused piece that carries on from `step` (or leads into it), the same way's first; [] if none.
static func _onward(step: Array, options: Array, used: Dictionary, forward: bool) -> Array:
	var best: Array = []
	for option: Array in options:
		var e: RoadGraph.RoadEdge = option[0]
		# An option leaves this node when run its own way round; leading in is the reverse.
		var runs_forward: bool = option[1] if forward else not option[1]
		if used.has(e.id) or (e.oneway and not runs_forward):
			continue
		if best.is_empty() or (e.osm_way_id == step[0].osm_way_id and best[0].osm_way_id != step[0].osm_way_id):
			best = [e, runs_forward]
	if not best.is_empty():
		used[best[0].id] = true
	return best


static func _chain(run: Array) -> Chain:
	var c := Chain.new()
	c.closed = _first_node(run[0]) == _last_node(run[-1])
	for step: Array in run:
		var e: RoadGraph.RoadEdge = step[0]
		c.edge_ids[e.id] = true
		var line := e.polyline.duplicate()
		if not step[1]:
			line.reverse()
		for p in line:
			if not c.points.is_empty() and Vector2(p.x - c.points[-1].x, p.z - c.points[-1].z).length() < 0.01:
				continue
			c.at.append(0.0 if c.points.is_empty() else c.at[-1] + Vector2(p.x - c.points[-1].x, p.z - c.points[-1].z).length())
			c.points.append(p)
			c.widths.append(e.width_m)
	var first := c.points[1] - c.points[0]
	var last := c.points[-1] - c.points[-2]
	if c.closed:
		c.normals = RoadGeometry.miter_normals(c.points, Vector2(last.x, last.z).normalized(), Vector2(first.x, first.z).normalized())
	else:
		c.normals = RoadGeometry.miter_normals(c.points)
	return c


func _add_chain(c: Chain, graph: RoadGraph) -> void:
	var r := rules()
	var step := float(r["sample_m"])
	var n := int(floor(c.length() / step))
	if n < 8:
		return
	step = c.length() / n
	var marks := {1.0: _none(n), -1.0: _none(n)}
	var insides := {1.0: _none(n), -1.0: _none(n)}
	for corner in _corners(c, n, step):
		var inside: float = corner["side"]
		var length := float(corner["length_m"])
		var half := clampf(length * float(r["apex_share"]), float(r["apex_min_m"]), float(r["apex_max_m"])) * 0.5
		for m: PackedByteArray in [marks[inside], insides[inside]]:
			_mark(m, c, step, float(corner["apex"]) - half, float(corner["apex"]) + half)
		var end := float(corner["end"])
		var after := clampf(length * float(r["exit_after_share"]), float(r["exit_after_min_m"]), float(r["exit_after_max_m"]))
		_mark(marks[-inside], c, step, end - length * float(r["exit_before_share"]), end + after)
	for side: float in marks:
		_join_gaps(marks[side], c.closed, int(ceil(float(r["join_gap_m"]) / step)))
		# An exit kerb that runs into the next corner's inside one is as deep as that all along.
		for run: Vector2i in _runs(marks[side], c.closed):
			var width := float(r["width_m"])
			for i in range(run.x, run.y):
				if insides[side][i % n] == 1:
					width = float(r["inside_width_m"])
					break
			var clear := _none(n)
			for i in range(run.x, run.y):
				clear[i % n] = 0 if _blocked(c, (i % n) * step, (i % n + 1) * step, side, graph, width) else 1
			for part: Vector2i in _runs(clear, c.closed):
				if (part.y - part.x) * step >= float(r["min_length_m"]):
					_add_strip(c, side, part.x * step, part.y * step, width)


static func _none(n: int) -> PackedByteArray:
	var a := PackedByteArray()
	a.resize(n)
	return a


## Each corner as {"side": the inside (1 right, -1 left), "apex", "end", "length_m"}, metres along.
func _corners(c: Chain, n: int, step: float) -> Array[Dictionary]:
	var r := rules()
	var w := float(r["bend_window_m"])
	var bend := PackedFloat32Array()  # radians a metre, positive to the right
	for i in range(n):
		var s := (i + 0.5) * step
		if not c.closed and (s < w or s > c.length() - w):
			bend.append(0.0)
			continue
		var a := c.centre(s - w)
		var b := c.centre(s)
		var d := c.centre(s + w)
		bend.append(Vector2(b.x - a.x, b.z - a.z).angle_to(Vector2(d.x - b.x, d.z - b.z)) / w)
	var out: Array[Dictionary] = []
	for side: float in [1.0, -1.0]:
		var tight := _none(n)
		for i in range(n):
			tight[i] = 1 if bend[i] * side > 1.0 / float(r["max_radius_m"]) else 0
		_join_gaps(tight, c.closed, int(ceil(float(r["corner_gap_m"]) / step)))
		for run: Vector2i in _runs(tight, c.closed):
			var turn := 0.0
			for i in range(run.x, run.y):
				turn += bend[i % n] * side * step
			if rad_to_deg(turn) < float(r["min_turn_deg"]):
				continue
			var so_far := 0.0
			var apex := run.x
			while so_far < turn * 0.5 and apex < run.y:
				so_far += bend[apex % n] * side * step
				apex += 1
			out.append({"side": side, "apex": apex * step, "end": run.y * step, "length_m": (run.y - run.x) * step})
	return out


static func _mark(marks: PackedByteArray, c: Chain, step: float, from: float, to: float) -> void:
	var n := marks.size()
	for i in range(int(round(from / step)), int(round(to / step))):
		if c.closed:
			marks[posmod(i, n)] = 1
		elif i >= 0 and i < n:
			marks[i] = 1


## Runs of 1s as [first, one past the last]; on a closed lap one may run past the end.
static func _runs(marks: PackedByteArray, closed: bool) -> Array[Vector2i]:
	var n := marks.size()
	var out: Array[Vector2i] = []
	var from := 0
	if closed:
		while from < n and marks[from] == 1:
			from += 1
		if from == n:
			return [Vector2i(0, n)]
	var i := from
	while i < from + n:
		if marks[i % n] == 0:
			i += 1
			continue
		var j := i
		while j < from + n and marks[j % n] == 1:
			j += 1
		out.append(Vector2i(i, j))
		i = j
	return out


static func _join_gaps(marks: PackedByteArray, closed: bool, gap: int) -> void:
	var runs := _runs(marks, closed)
	for k in range(runs.size() if closed else runs.size() - 1):
		var next := runs[(k + 1) % runs.size()].x + (marks.size() if k == runs.size() - 1 else 0)
		if next - runs[k].y <= gap:
			for i in range(runs[k].y, next):
				marks[i % marks.size()] = 1


## True when the kerb between `from` and `to` would lie on or near another road, or on another
## part of the track: checked across its whole mesh, from
## the lip under the asphalt to the skirt, at both ends and the middle.
func _blocked(c: Chain, from: float, to: float, side: float, graph: RoadGraph, width: float) -> bool:
	var r := rules()
	var others := func(e: RoadGraph.RoadEdge) -> bool: return not c.edge_ids.has(e.id)
	var own := func(e: RoadGraph.RoadEdge) -> bool: return c.edge_ids.has(e.id)
	for s: float in [from, (from + to) * 0.5, to]:
		for across: float in [0.0, 0.5, 1.0]:
			var out := lerpf(float(r["profile"][0][0]), width + float(r["skirt_m"][0]), across)
			var at := c.beyond(s, side, out)
			if not graph.nearest_edge(at, 40.0, 4.0, others, float(r["clear_of_roads_m"]) + SPACING_SLACK_M).is_empty():
				return true
			# The track's own edge is the kerb's inside: only its outside can lie on another part.
			if out > 0.0 and not graph.nearest_edge(at, 40.0, 4.0, own, 0.0).is_empty():
				return true
	return false


func _add_strip(c: Chain, side: float, from: float, to: float, width: float = float(rules()["width_m"])) -> void:
	var r := rules()
	var stripe := (to - from) / maxf(round((to - from) / float(r["stripe_m"])), 1.0)
	# A cross-section at every stripe's ends and at every bend of the road's own edge.
	var stops: Array[float] = []
	for k in range(int(round((to - from) / stripe)) + 1):
		stops.append(from + k * stripe)
	for s: float in [from + width, to - width]:  # where the 45 degree ends reach full depth
		if s > from + 0.05 and s < to - 0.05:
			stops.append(s)
	for lap in ([0.0, c.length()] if c.closed else [0.0]):
		for s in c.at:
			if s + lap > from + 0.05 and s + lap < to - 0.05:
				stops.append(s + lap)
	stops.sort()
	var red := _color("red")
	var white := _color("white")
	var line := PackedVector3Array()
	for k in range(stops.size() - 1):
		var a := stops[k]
		var b := stops[k + 1]
		if b - a < 0.01:
			continue
		var paint := red if int(floor(((a + b) * 0.5 - from) / stripe)) % 2 == 0 else white
		var pa := _section(c, side, a, _height(a, from, to), _depth(a, from, to, width))
		var pb := _section(c, side, b, _height(b, from, to), _depth(b, from, to, width))
		var chunk: RoadMeshBuilder.ChunkTriangles = chunks.get_or_add(RoadGeometry.chunk_of((pa[1] + pb[1]) * 0.5), RoadMeshBuilder.ChunkTriangles.new())
		for j in range(pa.size() - 1):
			if side > 0.0:
				chunk.add_quad(pa[j], pa[j + 1], pb[j], pb[j + 1], paint)
			else:
				chunk.add_quad(pa[j + 1], pa[j], pb[j + 1], pb[j], paint)
		_index([c.beyond(a, side, 0.0), c.beyond(b, side, 0.0), c.beyond(b, side, _depth(b, from, to, width)), c.beyond(a, side, _depth(a, from, to, width))])
		if line.is_empty():
			line.append(c.beyond(a, side, 0.0))
		line.append(c.beyond(b, side, 0.0))
	strips.append({"side": side, "length_m": to - from, "width_m": width, "points": line})


func _height(s: float, from: float, to: float) -> float:
	var r := rules()
	return float(r["height_m"]) * clampf(minf(s - from, to - s) / float(r["taper_m"]), 0.0, 1.0)


## How far out from the track the kerb reaches: a metre more for every metre from its end, so the
## ends are cut at 45 degrees.
static func _depth(s: float, from: float, to: float, width: float) -> float:
	return clampf(minf(s - from, to - s), MIN_DEPTH_M, width)


## The kerb's cross-section from the track outwards, ending in a skirt under the grass. The profile
## is drawn for `width_m` and stretched to `depth`.
func _section(c: Chain, side: float, s: float, height: float, depth: float) -> PackedVector3Array:
	var r := rules()
	var out := PackedVector3Array()
	for p: Array in r["profile"]:
		# Inside the edge the strip dips under the asphalt, so no seam shows.
		var y := float(p[1]) * (height if float(p[0]) > 0.0 else float(r["height_m"]))
		var across := float(p[0]) * (depth / float(r["width_m"]) if float(p[0]) > 0.0 else 1.0)
		out.append(c.beyond(s, side, across) + Vector3.UP * y)
	var skirt: Array = r["skirt_m"]
	out.append(c.beyond(s, side, depth + float(skirt[0])) + Vector3.DOWN * float(skirt[1]))
	return out


func _index(corners: Array) -> void:
	var quad := PackedVector2Array()
	var box := Rect2(Vector2(corners[0].x, corners[0].z), Vector2.ZERO)
	for p: Vector3 in corners:
		quad.append(Vector2(p.x, p.z))
		box = box.expand(quad[-1])
	var lo := _cell(box.position)
	var hi := _cell(box.end)
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			_cells.get_or_add(Vector2i(x, y), []).append([quad, corners[0].y])


static func _color(name: String) -> Color:
	var v: Array = rules()["colors"][name]
	return Color(float(v[0]), float(v[1]), float(v[2]))
