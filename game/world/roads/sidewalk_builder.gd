class_name SidewalkBuilder
extends RefCounted
## Ribbons for pedestrian ways: sidewalks and paths with a curb (their y already
## includes it from the import), crossings flush with the road as light strips.
## Vertices carry UV = (metres along the way, metres across from its centre line) and
## UV2 = (ribbon width, slab length) so the ground shader draws slab joints; a slab length of
## 0 (crossings, cycle lanes, steps) means no joints.

const SURFACE_LIFT_M := 0.02
const CROSSING_DROP_M := 0.0  # the import already places crossings 2 cm above the road, sidewalks on the curb
const VISIBLE_TO_M := 500.0
const MAX_WALK_GRADE := 0.25  # rise / run for ordinary walks; authored stairs and ramps may be steeper
const CLIFF_MIN_M := 1.5
const STREET_SEARCH_M := 16.0
const STREET_LEVEL_TOLERANCE_M := 1.25
const CURB_M := 0.12
const ROAD_MATCH_TOLERANCE_M := 0.55
const ROAD_CONTACT_MARGIN_M := 1.0  # includes a pavement edge and the walk immediately beside it
const ROAD_LANE_LIFT_M := 0.02  # a bike lane painted on the road sits this far above it, as crossings do
const ROAD_LANE_GAP_M := 0.5  # a cycleway whose edge is no farther than this from the road's edge is on the road (a road's mapped width often narrows at a corner)
const ROAD_LANE_SHIFT_MAX_M := 1.5  # a lane on the road moves at most this far off a sidewalk strip that overlaps it
const ROAD_LANE_SHIFT_CELL_M := 16.0  # sidewalk segments are looked up in cells this size
const ROAD_LANE_TRIES := 3
const JOIN_HEIGHT_M := 0.3  # a walk point this close in height to a lowered lane point at the same place is its join  # roads tried, nearest first, for each lane point: in a junction the nearest is often the cross street
const ROAD_LANE_STEP_M := 2.0  # a lane is checked (and given points) this often: it often has only its two ends
# Bits index the three directed edges of each emitted sidewalk triangle.
const FIRST_SIDE := 1
const SECOND_SIDE := 4
const START_CAP := 4
const END_CAP := 2
const COLORS := {
	"sidewalk": Color(0.72, 0.71, 0.68),
	"crossing": Color(0.4, 0.4, 0.41),  # road grey: the zebra stripes on top carry the crossing
	"footway": Color(0.70, 0.69, 0.66),
	"pedestrian": Color(0.70, 0.69, 0.66),
	"steps": Color(0.60, 0.59, 0.57),
	"path": Color(0.55, 0.50, 0.40),
	"track": Color(0.52, 0.47, 0.38),
	"cycleway": Color(0.22, 0.5, 0.3),  # Ottawa paints bike lanes green
}
## Slab length by kind, metres; kinds not listed get no joints.
const SLAB_M := {"sidewalk": 1.5, "footway": 1.5, "pedestrian": 1.5, "path": 2.0}


## True for walks that can shape the ground around them.
static func is_surface(w: RoadGraph.PedestrianWay) -> bool:
	return not w.covered and w.layer == 0 and w.profile.is_empty()


## Repair legacy level switches before the graph feeds either meshes or pedestrian routing.
static func repair_heights(graph: RoadGraph) -> void:
	for w in graph.pedestrian:
		if w.covered or w.layer < 0 or not w.profile.is_empty() or w.kind == "steps":
			continue
		var pl := w.polyline
		var steep := false
		for i in range(pl.size() - 1):
			if absf(pl[i].y - pl[i + 1].y) > _max_rise(pl[i], pl[i + 1]):
				steep = true
				break
		if steep:
			w.polyline = _repair_profile(graph, w)
	flush_road_lanes(graph)


## Bike lanes painted on the road (a cycleway mapped beside its street, its ribbon touching or
## overlapping the road's) come from the import at curb height like a sidewalk, 12 cm or more
## above the asphalt: a car that drifts onto one climbs its edge, and where it meets a junction
## the step is a ledge that damages the car (add-map-survey found them). Each point of such a
## lane is put on the road instead, ROAD_LANE_LIFT_M above it; a cycleway behind the curb, or
## away from roads, keeps its height. Returns the number of points moved.
static func flush_road_lanes(graph: RoadGraph) -> int:
	var widest := 0.0
	for e: RoadGraph.RoadEdge in graph.edges.values():
		widest = maxf(widest, e.width_m)
	# Points other walks share with a lane (a crossing or sidewalk meeting it): lowered with the
	# lane, and the other walk ramps down to them like a curb cut, so the two still meet.
	var lowered := {}
	var joins := {}
	for o in graph.pedestrian:
		if o.kind != "cycleway":
			for q in o.polyline:
				joins[_join_key(q)] = true
	var sidewalks := _sidewalk_cells(graph)
	var moved := 0
	for w in graph.pedestrian:
		if w.kind != "cycleway" or w.covered or not w.profile.is_empty():
			continue
		var accept := func(e: RoadGraph.RoadEdge) -> bool:
			return e.layer == w.layer and not e.tunnel and e.road_class != "parking"
		# Points every ROAD_LANE_STEP_M: a lane with only its ends would stay high wherever it
		# swings onto the road between them.
		var pl := _densify(w.polyline, ROAD_LANE_STEP_M)
		var reach := maxf(STREET_SEARCH_M, widest * 0.5 + w.width_m * 0.5 + ROAD_LANE_GAP_M)
		var target := PackedFloat32Array()
		var on_road: Array[bool] = []
		var road_at := PackedVector2Array()
		var here := 0
		for i in range(pl.size()):
			target.append(pl[i].y)
			on_road.append(false)
			road_at.append(Vector2(pl[i].x, pl[i].z))
			var n := _road_beside(graph, pl, i, w, reach, accept)
			if n.is_empty():
				continue
			on_road[i] = true
			target[i] = (n["point"] as Vector3).y + ROAD_LANE_LIFT_M
			road_at[i] = Vector2((n["point"] as Vector3).x, (n["point"] as Vector3).z)
		# A sidewalk strip overlapping a lane on the road puts a curb-high edge where the car's
		# wheels run: the lane moves toward the road until the two just meet.
		var before := pl.duplicate()
		var shifted := _clear_sidewalks(pl, on_road, joins, sidewalks, w.width_m, road_at)
		if shifted:
			for i in range(pl.size()):
				if on_road[i]:
					var n := _road_beside(graph, pl, i, w, reach, accept)
					if n.is_empty():
						pl[i] = before[i]  # the move took it off the road: it stays where it was
					else:
						target[i] = (n["point"] as Vector3).y + ROAD_LANE_LIFT_M
		# Where the lane leaves the road, a lowered point rises back to the next kept one no
		# steeper than a walk may: a ramp on the road side, never a step.
		var low := PackedFloat32Array()
		var high := PackedFloat32Array()
		low.resize(pl.size())
		high.resize(pl.size())
		low.fill(-INF)
		high.fill(INF)
		for pass_dir in [1, -1]:
			var start := 0 if pass_dir == 1 else pl.size() - 1
			var lo := -INF
			var hi := INF
			var i := start
			while i >= 0 and i < pl.size():
				if i != start:
					var rise := _max_rise(pl[i], pl[i - pass_dir])
					lo -= rise
					hi += rise
				if not on_road[i]:
					lo = target[i]
					hi = target[i]
				low[i] = maxf(low[i], lo)
				high[i] = minf(high[i], hi)
				i += pass_dir
		for i in range(pl.size()):
			if not on_road[i]:
				continue
			var y := clampf(target[i], low[i], high[i]) if low[i] <= high[i] else (low[i] + high[i]) * 0.5
			if absf(pl[i].y - y) > 0.005:
				lowered[_join_key(pl[i])] = [y, w.layer, pl[i].y]
				pl[i].y = y
				here += 1
		if here > 0 or shifted:
			w.polyline = pl
			moved += here
	if not lowered.is_empty():
		for o in graph.pedestrian:
			if o.kind != "cycleway":
				_meet_lowered(o, lowered)
	return moved


## Sidewalk segments by ROAD_LANE_SHIFT_CELL_M cell: [a, b, half width] in each cell they reach.
static func _sidewalk_cells(graph: RoadGraph) -> Dictionary:
	var cells := {}
	var pad := ROAD_LANE_SHIFT_MAX_M + 4.0
	for o in graph.pedestrian:
		if o.kind != "sidewalk" or o.covered:
			continue
		for i in range(o.polyline.size() - 1):
			var a := o.polyline[i]
			var b := o.polyline[i + 1]
			var lo := Vector2i(floori((minf(a.x, b.x) - pad) / ROAD_LANE_SHIFT_CELL_M), floori((minf(a.z, b.z) - pad) / ROAD_LANE_SHIFT_CELL_M))
			var hi := Vector2i(floori((maxf(a.x, b.x) + pad) / ROAD_LANE_SHIFT_CELL_M), floori((maxf(a.z, b.z) + pad) / ROAD_LANE_SHIFT_CELL_M))
			for cx in range(lo.x, hi.x + 1):
				for cz in range(lo.y, hi.y + 1):
					var c := Vector2i(cx, cz)
					if not cells.has(c):
						cells[c] = []
					(cells[c] as Array).append([a, b, o.width_m * 0.5])
	return cells


## Moves the on-road points of `pl` (not its joins) away from sidewalk strips that overlap the
## lane's ribbon, by up to ROAD_LANE_SHIFT_MAX_M, eased between neighbours. Whether any moved.
static func _clear_sidewalks(pl: PackedVector3Array, on_road: Array[bool], joins: Dictionary, cells: Dictionary, width: float, road_at: PackedVector2Array) -> bool:
	var shifts: Array[Vector2] = []
	var fixed: Array[bool] = []
	var any := false
	for i in range(pl.size()):
		var s := Vector2.ZERO
		var pinned := not on_road[i] or joins.has(_join_key(pl[i]))
		if not pinned:
			var p := Vector2(pl[i].x, pl[i].z)
			var c := Vector2i(floori(p.x / ROAD_LANE_SHIFT_CELL_M), floori(p.y / ROAD_LANE_SHIFT_CELL_M))
			var deepest := 0.0
			for seg: Array in cells.get(c, []):
				var a: Vector3 = seg[0]
				var b: Vector3 = seg[1]
				var q := Geometry2D.get_closest_point_to_segment(p, Vector2(a.x, a.z), Vector2(b.x, b.z))
				var d := q.distance_to(p)
				var depth := width * 0.5 + float(seg[2]) - d
				var ab := Vector2(b.x - a.x, b.z - a.z)
				var t := clampf((q - Vector2(a.x, a.z)).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
				if d < 0.05 or depth <= deepest or absf(lerpf(a.y, b.y, t) - pl[i].y) > STREET_LEVEL_TOLERANCE_M:
					continue
				var away := (p - q) / d
				if away.dot(road_at[i] - p) <= 0.0:
					continue  # moving off this strip would take the lane away from its road
				deepest = depth
				s = away * minf(depth, ROAD_LANE_SHIFT_MAX_M)
		shifts.append(s)
		fixed.append(pinned)
		any = any or s != Vector2.ZERO
	if not any:
		return false
	# Eased: each moving point first takes the largest of its own and its neighbours' moves (so
	# the overlap stays cleared), then the average of the three, so the lane bends over a few
	# metres instead of zigzagging.
	var widest: Array[Vector2] = shifts.duplicate()
	for i in range(pl.size()):
		if fixed[i]:
			continue
		for k in [i - 1, i + 1]:
			if k >= 0 and k < pl.size() and shifts[k].length() > widest[i].length():
				widest[i] = shifts[k]
	for i in range(pl.size()):
		if fixed[i]:
			shifts[i] = Vector2.ZERO
			continue
		var sum: Vector2 = widest[i] * 2.0
		var n := 2.0
		for k in [i - 1, i + 1]:
			if k >= 0 and k < pl.size() and not fixed[k]:
				sum += widest[k]
				n += 1.0
		shifts[i] = sum / n
	for i in range(pl.size()):
		pl[i] += Vector3(shifts[i].x, 0.0, shifts[i].y)
	return true


## The nearest road (of up to ROAD_LANE_TRIES) whose edge the lane's ribbon at point `i` reaches
## within ROAD_LANE_GAP_M: `nearest_edge`'s result, or {} when none does.
static func _road_beside(graph: RoadGraph, pl: PackedVector3Array, i: int, w: RoadGraph.PedestrianWay, reach: float, accept: Callable) -> Dictionary:
	var tried: Array[RoadGraph.RoadEdge] = []
	var untried := func(e: RoadGraph.RoadEdge) -> bool:
		return not tried.has(e) and accept.call(e)
	for _k in range(ROAD_LANE_TRIES):
		var n := graph.nearest_edge(pl[i], reach, STREET_LEVEL_TOLERANCE_M, untried, w.width_m * 0.5 + ROAD_LANE_GAP_M)
		if n.is_empty():
			return {}
		var e: RoadGraph.RoadEdge = n["edge"]
		if float(n["distance"]) - e.width_m * 0.5 - _toward(pl, i, n["point"], w.width_m * 0.5) <= ROAD_LANE_GAP_M:
			return n
		tried.append(e)
	return {}


## Puts `o`'s points that a lowered lane point shares (same place, layer and height) at the
## lane's new height, then carries the walk grade outward from each along `o`, moving its next
## points only as far as MAX_WALK_GRADE needs: a curb cut, however short or sloped its segments.
static func _meet_lowered(o: RoadGraph.PedestrianWay, lowered: Dictionary) -> void:
	var pl := o.polyline
	var moved: Array[int] = []
	for j in range(pl.size()):
		var key := _join_key(pl[j])
		if not lowered.has(key):
			continue
		var l: Array = lowered[key]
		if int(l[1]) != o.layer or absf(pl[j].y - float(l[2])) > JOIN_HEIGHT_M:
			continue  # another level over the same spot (a footbridge), not this join
		pl[j].y = float(l[0])
		moved.append(j)
	if moved.is_empty():
		return
	for j in moved:
		for dir in [1, -1]:
			var k: int = j + dir
			while k >= 0 and k < pl.size() and not moved.has(k):
				var rise := _max_rise(pl[k], pl[k - dir])
				var y := clampf(pl[k].y, pl[k - dir].y - rise, pl[k - dir].y + rise)
				if absf(y - pl[k].y) <= 0.0005:
					break
				pl[k].y = y
				k += dir
	o.polyline = pl


static func _toward(pl: PackedVector3Array, i: int, at: Vector3, half: float) -> float:
	var a := pl[maxi(i - 1, 0)]
	var b := pl[mini(i + 1, pl.size() - 1)]
	var along := Vector2(b.x - a.x, b.z - a.z)
	var to_road := Vector2(at.x - pl[i].x, at.z - pl[i].z)
	if along.length() < 0.001 or to_road.length() < 0.001:
		return half
	return half * absf(along.normalized().cross(to_road.normalized()))


static func _join_key(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x * 100.0), roundi(p.z * 100.0))


## `pl` with points added so none of its segments is longer than `step` metres.
static func _densify(pl: PackedVector3Array, step: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in range(pl.size()):
		if i > 0:
			var a := pl[i - 1]
			var b := pl[i]
			var n := int(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)) / step)
			for k in range(1, n + 1):
				var t := float(k) / (n + 1)
				out.append(a.lerp(b, t))
		out.append(pl[i])
	return out


static func _repair_profile(graph: RoadGraph, w: RoadGraph.PedestrianWay) -> PackedVector3Array:
	var pl := w.polyline.duplicate()
	var anchors := PackedFloat32Array()
	anchors.resize(pl.size())
	anchors.fill(-INF)
	var ceilings := PackedFloat32Array()
	ceilings.resize(pl.size())
	ceilings.fill(INF)
	var accept := func(e: RoadGraph.RoadEdge) -> bool:
		return e.layer == w.layer and not e.tunnel and (w.layer != 0 or not e.bridge) and e.road_class != "parking"
	# Confirm the original height against the surface ribbon before replacing
	# it. The grade passes can move stations beyond the steep segment itself.
	for i in range(pl.size()):
		var original := pl[i] - Vector3.UP * CURB_M
		var contact := graph.nearest_edge(original, STREET_SEARCH_M, ROAD_MATCH_TOLERANCE_M, accept, ROAD_CONTACT_MARGIN_M)
		if not contact.is_empty():
			anchors[i] = pl[i].y
			ceilings[i] = pl[i].y
	for i in range(pl.size() - 1):
		# Matching only at the low point can find a garage approach on the nominal
		# surface layer. The other end of the discontinuity gives the street height.
		var a := w.polyline[i]
		var b := w.polyline[i + 1]
		var drop := absf(a.y - b.y)
		if drop < CLIFF_MIN_M or drop <= _max_rise(a, b):
			continue
		var low_idx := i if a.y < b.y else i + 1
		if is_finite(ceilings[low_idx]):
			continue
		var low := w.polyline[low_idx]
		var original := low - Vector3.UP * CURB_M
		var high := b if a.y < b.y else a
		var match_low := graph.nearest_edge(original, STREET_SEARCH_M, ROAD_MATCH_TOLERANCE_M)
		if match_low.is_empty() or accept.call(match_low["edge"]):
			continue
		var street := graph.nearest_edge(Vector3(low.x, high.y - CURB_M, low.z), STREET_SEARCH_M, STREET_LEVEL_TOLERANCE_M, accept)
		if not street.is_empty():
			var p: Vector3 = street["point"]
			pl[low_idx].y = p.y + CURB_M
			anchors[low_idx] = pl[low_idx].y
			var away := 1 if low_idx == i else -1
			var station := low_idx + away
			while station >= 0 and station < pl.size() and absf(w.polyline[station].y - high.y) <= STREET_LEVEL_TOLERANCE_M:
				anchors[station] = maxf(anchors[station], w.polyline[station].y)
				station += away

	# The lower and upper envelopes give the smallest maximum correction to an
	# unanchored profile. Both bounds propagate from confirmed road contacts.
	# If contacts conflict, the lower contact's ceiling keeps the grade within the limit.
	var below := PackedFloat32Array()
	var above := PackedFloat32Array()
	var runs := PackedFloat32Array()
	for i in range(pl.size()):
		below.append(pl[i].y)
		above.append(pl[i].y)
		runs.append(_max_rise(pl[i - 1], pl[i]) if i > 0 else 0.0)
	for i in range(1, pl.size()):
		_limit_station(i, i - 1, runs[i], below, above, anchors, ceilings)
	for i in range(pl.size() - 2, -1, -1):
		_limit_station(i, i + 1, runs[i + 1], below, above, anchors, ceilings)
	for i in range(pl.size()):
		pl[i].y = minf(maxf((below[i] + above[i]) * 0.5, anchors[i]), ceilings[i])
	return pl


static func _max_rise(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length() * MAX_WALK_GRADE


static func _limit_station(i: int, from: int, rise: float, below: PackedFloat32Array, above: PackedFloat32Array, anchors: PackedFloat32Array, ceilings: PackedFloat32Array) -> void:
	below[i] = minf(below[i], below[from] + rise)
	above[i] = maxf(above[i], above[from] - rise)
	anchors[i] = maxf(anchors[i], anchors[from] - rise)
	ceilings[i] = minf(ceilings[i], ceilings[from] + rise)


## Build sidewalk triangles and record exceptions to the usual side-edge bank masks.
static func build(ways: Array[RoadGraph.PedestrianWay], bank_edges: Dictionary = {}) -> Dictionary:
	var buckets := {}
	for w in ways:
		if w.polyline.size() < 2 or w.covered:
			continue
		var surface := is_surface(w)
		var lift := SURFACE_LIFT_M - (CROSSING_DROP_M if w.kind == "crossing" else 0.0)
		var color: Color = COLORS.get(w.kind, COLORS["footway"])
		var slab := float(SLAB_M.get(w.kind, 0.0))
		var uv2 := Vector2(w.width_m, slab)
		var half := w.width_m * 0.5
		var pl := RoadGeometry.split_at_chunk_bounds(w.polyline)
		var along := PackedFloat32Array([0.0])
		for i in range(1, pl.size()):
			along.append(along[i - 1] + Vector2(pl[i].x - pl[i - 1].x, pl[i].z - pl[i - 1].z).length())
		var normals := RoadGeometry.miter_normals(pl)
		var left := PackedVector3Array()
		var right := PackedVector3Array()
		for i in range(pl.size()):
			var n := normals[i] * w.width_m * 0.5
			var p := pl[i] + Vector3(0.0, lift, 0.0)
			left.append(p + Vector3(n.x, 0.0, n.y))
			right.append(p - Vector3(n.x, 0.0, n.y))
		for i in range(pl.size() - 1):
			var chunk := RoadGeometry.chunk_of_segment(pl[i], pl[i + 1])
			if not buckets.has(chunk):
				buckets[chunk] = RoadMeshBuilder.ChunkTriangles.new()
			var tris: RoadMeshBuilder.ChunkTriangles = buckets[chunk]
			var at_start := i == 0
			var at_end := i == pl.size() - 2
			if not surface or at_start or at_end:
				if not bank_edges.has(chunk):
					bank_edges[chunk] = {}
				var edges: Dictionary = bank_edges[chunk]
				var first := tris.vertices.size()
				if not surface or at_start:
					edges[first] = (FIRST_SIDE | START_CAP) if surface else 0
				if not surface or at_end:
					edges[first + 3] = (SECOND_SIDE | END_CAP) if surface else 0
			# The same two triangles add_quad would make, with along/across UVs.
			var ur0 := Vector2(along[i], -half)
			var ul0 := Vector2(along[i], half)
			var ur1 := Vector2(along[i + 1], -half)
			var ul1 := Vector2(along[i + 1], half)
			tris.add_triangle_uv(right[i], right[i + 1], left[i], color, ur0, ur1, ul0, uv2)
			tris.add_triangle_uv(left[i], right[i + 1], left[i + 1], color, ul0, ur1, ul1, uv2)
	return buckets


static func material() -> Material:
	var m := SurfaceDetail.material("concrete", 0.95)
	m.set_shader_parameter("joints", true)
	m.set_shader_parameter("snow_cover", 1.0)  # sidewalks whiten under snow; roads are ploughed
	return m
