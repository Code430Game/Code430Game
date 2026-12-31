class_name LaneGraph
extends RefCounted
## Lane-level paths derived from the road graph, for traffic agents.
##
## Each drivable edge yields one path per lane, running in the lane's travel
## direction on the trimmed polyline (so paths end at the junction boundary).
## Forward lanes sit on the right of travel (Canada drives on the right):
## offset from the centreline = divider + (k + 0.5) * lane width, where the
## divider is the boundary between directions. Junctions get connector paths
## (curves and short lane-change hand-offs) from every arriving lane to
## every lane of every legal outgoing edge. Dead ends get a U-turn connector.

const THROUGH_COS := 0.85  # within about 32 degrees: carrying straight on, not turning
const HANDOFF_COS := cos(deg_to_rad(5.0))
const MIN_CURVE_HANDLE_M := 0.05
const REVERSAL_COS := cos(deg_to_rad(150.0))
## Roads traffic never enters: parking aisles and driveways, and race tracks (add-race-tracks).
const PLAYER_ONLY_CLASSES := ["parking", "raceway"]
const HIGHWAY_CLASSES := ["motorway", "motorway_link", "trunk", "trunk_link"]
const CONNECTOR_STEPS := 6
const MIN_PATH_LENGTH_M := 1.0
const SHORTEST_ROAD_M := 0.1  # a road shorter than this (two OSM nodes on one spot) gets no lanes


class LanePath:
	extends RefCounted
	var id: int
	var edge_id: String  # "" for connectors
	var road_class: String
	var lane_index: int = 0
	var is_connector: bool = false
	var bus_only: bool = false  # reserved for buses: cars never enter it
	var parking_only: bool = false  # a parking aisle or driveway: traffic never enters it, players drive it
	var tunnel: bool = false  # underground road: traffic keeps out unless nothing else continues
	var through_heading: Vector3 = Vector3.ZERO  # travel direction for a straight lane-change hand-off
	var curve_handles := PackedVector3Array()  # entry and exit tangent offsets for a curved through connector
	var added_lane: bool = false  # a supplemental straight-on exit, behind its continuing lane
	var merge_taper_start: float = 0.0  # distance along this lane
	var merge_lane_index: int = -1  # neighbouring lane when this lane ends in a taper
	var straightness: float = 1.0  # connectors: cos of the turn angle, for straight-preferring choice
	var points: PackedVector3Array
	var cumulative: PackedFloat32Array  # distance at each point
	var length: float = 0.0
	var speed_kph: int = 40
	var next: PackedInt32Array = PackedInt32Array()  # ids of paths that may follow this one
	var junction_node: String = ""  # connectors: the node they cross

	func position_at(distance: float) -> Vector3:
		if points.size() < 2:
			return points[0] if points.size() == 1 else Vector3.ZERO
		var sample := _sample_at(distance)
		if not curve_handles.is_empty():
			if distance >= length:
				return points[-1]
			var chord := points[-1] - points[0]
			var t := sample / float(points.size() - 1)
			return points[0] + Vector3.ZERO.bezier_interpolate(curve_handles[0], chord - curve_handles[1], chord, t)
		var i := mini(int(sample), points.size() - 2)
		return points[i].lerp(points[i + 1], sample - i)

	func _sample_at(distance: float) -> float:
		if distance >= length:
			return cumulative.size() - 1
		var d := maxf(distance, 0.0)
		var i := clampi(cumulative.bsearch(d) - 1, 0, cumulative.size() - 2)
		var seg := cumulative[i + 1] - cumulative[i]
		var t := (d - cumulative[i]) / seg if seg > 0.0 else 0.0
		return i + t

	## Distance along the path of the point nearest `pos` (x, z only) and how far off the path it is.
	func closest(pos: Vector3) -> Vector2:
		var best := Vector2(0.0, INF)
		for i in range(points.size() - 1):
			var a := points[i]
			var b := points[i + 1]
			var ab := Vector2(b.x - a.x, b.z - a.z)
			var l2 := ab.length_squared()
			var t := 0.0
			if l2 > 0.0:
				t = clampf(Vector2(pos.x - a.x, pos.z - a.z).dot(ab) / l2, 0.0, 1.0)
			var q := Vector2(a.x, a.z) + ab * t
			var d := Vector2(pos.x, pos.z).distance_to(q)
			if d < best.y:
				best = Vector2(cumulative[i] + (cumulative[i + 1] - cumulative[i]) * t, d)
		return best

	func direction_at(distance: float) -> Vector3:
		if through_heading != Vector3.ZERO:
			return through_heading
		if not curve_handles.is_empty():
			var t := _sample_at(distance) / float(points.size() - 1)
			var u := 1.0 - t
			var chord := points[-1] - points[0]
			# Evaluate locally so short handles retain their heading far from the map origin.
			var middle := chord - curve_handles[0] - curve_handles[1]
			var tangent := curve_handles[0] * (u * u) + middle * (2.0 * u * t) + curve_handles[1] * (t * t)
			tangent.y = 0.0
			if tangent.length_squared() > 1e-9:
				return tangent.normalized()
		var a := position_at(maxf(distance - 0.5, 0.0))
		var b := position_at(minf(distance + 0.5, length))
		var d := b - a
		d.y = 0.0
		return d.normalized() if d.length_squared() > 1e-9 else Vector3.FORWARD


var paths: Array[LanePath] = []
var _by_edge_end: Dictionary = {}  # node id -> Array[int] of lane path ids arriving at that node
var _by_edge_start: Dictionary = {}  # node id -> Array[int] of lane path ids leaving that node


## Builds lane paths and connectors, reserving the specified garage access edges for players.
static func build(graph: RoadGraph, junctions: Dictionary, garage_access: Dictionary = {}) -> LaneGraph:
	var lg := LaneGraph.new()
	for eid in graph.sorted_edge_ids():
		var edge: RoadGraph.RoadEdge = graph.edges[eid]
		var trim_start := 0.0
		var trim_end := 0.0
		if junctions.has(edge.from_node):
			trim_start = junctions[edge.from_node].trims.get(eid, 0.0)
		if junctions.has(edge.to_node):
			trim_end = junctions[edge.to_node].trims.get(eid, 0.0)
		var pl := RoadGeometry.trim(edge.polyline, trim_start, trim_end)
		var total := RoadGeometry.length_xz(pl)
		if total < MIN_PATH_LENGTH_M and graph.degree(edge.from_node) > 1 and graph.degree(edge.to_node) > 1:
			pl = _short_road(edge.polyline, trim_start, trim_end)
			total = RoadGeometry.length_xz(pl)
		if pl.size() < 2 or total < SHORTEST_ROAD_M:
			continue
		var taper := RoadMeshBuilder.taper_for(graph, edge, junctions)
		var start_partner := _taper_partner(graph, edge, edge.from_node, taper["start"])
		var end_partner := _taper_partner(graph, edge, edge.to_node, taper["end"])
		if start_partner != null or end_partner != null:
			pl = RoadGeometry.densify_ends(pl, taper["length"], 5.0)
		var normals := RoadGeometry.miter_normals(pl,
			RoadMeshBuilder.continuation_dir(graph, edge, edge.from_node, junctions),
			RoadMeshBuilder.continuation_dir(graph, edge, edge.to_node, junctions))
		for index in range(edge.lanes_forward + edge.lanes_backward):
			var forward := index < edge.lanes_forward
			var k := index if forward else index - edge.lanes_forward
			var offset := _lane_offset(edge, forward, k)
			var start := _seam_offset(start_partner, edge.from_node, forward, k, offset, true)
			var finish := _seam_offset(end_partner, edge.to_node, forward, k, offset, false)
			var points := _offset_polyline(pl, normals, offset, start, finish, edge.width_m * 0.5, taper)
			if not forward:
				points.reverse()
			var lp := lg._add_lane(edge, index, points, edge.from_node if forward else edge.to_node,
				edge.to_node if forward else edge.from_node)
			lp.bus_only = edge.bus == "only" or (forward and edge.bus == "lane" and k == edge.bus_lane)
			lp.parking_only = PLAYER_ONLY_CLASSES.has(edge.road_class) or garage_access.has(eid)
			var partner := end_partner if forward else start_partner
			if partner != null:
				var node_id := edge.to_node if forward else edge.from_node
				var count := partner.lanes_forward if partner.from_node == node_id else partner.lanes_backward
				if count > 0 and k >= count:
					var zone := minf(taper["length"], total * 0.5)
					lp.merge_taper_start = _lane_distance_at_taper_start(lp, pl, forward, zone)
					lp.merge_lane_index = (0 if forward else edge.lanes_forward) + count - 1
	for nid in graph.sorted_node_ids():
		lg._connect_node(graph, nid)
	# A connector into a reserved lane is reserved too, so lane choice sees it one step early.
	for lp in lg.paths:
		if lp.is_connector and lp.next.size() == 1:
			lp.bus_only = lg.paths[lp.next[0]].bus_only
			lp.parking_only = lg.paths[lp.next[0]].parking_only
			lp.tunnel = lg.paths[lp.next[0]].tunnel
	return lg


## A road between two junctions that would trim it away completely (a stub to a dead end
## stays dropped, so traffic never turns into it just to turn around): both trims shrink by the
## same share so it keeps MIN_PATH_LENGTH_M of lane, or it keeps its whole length when it is
## shorter than that. Dropping it would leave each end looking like a dead end, so traffic
## U-turned mid-street (George Street, report acb6c803).
static func _short_road(polyline: PackedVector3Array, trim_start: float, trim_end: float) -> PackedVector3Array:
	var spare := RoadGeometry.length_xz(polyline) - MIN_PATH_LENGTH_M
	var trims := trim_start + trim_end
	if spare <= 0.0 or trims <= 0.0:
		return polyline
	var k := minf(1.0, spare / trims)
	return RoadGeometry.trim(polyline, trim_start * k, trim_end * k)


static func _lane_width(edge: RoadGraph.RoadEdge) -> float:
	return edge.carriageway_m() / maxi(edge.lanes_forward + edge.lanes_backward, 1)


static func _lane_offset(edge: RoadGraph.RoadEdge, forward: bool, index: int) -> float:
	var width := _lane_width(edge)
	var divider := edge.carriageway_offset() + edge.carriageway_m() * 0.5 - edge.lanes_forward * width
	return divider + (index + 0.5) * width * (1.0 if forward else -1.0)


static func _taper_partner(graph: RoadGraph, edge: RoadGraph.RoadEdge, node_id: String, half_width: float) -> RoadGraph.RoadEdge:
	if half_width < 0.0:
		return null
	return graph.edges.get(RoadMeshBuilder.partner_across(graph, edge, node_id))


static func _seam_offset(partner: RoadGraph.RoadEdge, node_id: String, forward: bool,
		index: int, offset: float, at_start: bool) -> float:
	if partner == null:
		return offset
	var leaving := forward == at_start
	var partner_forward := (partner.to_node == node_id) == leaving
	var count := partner.lanes_forward if partner_forward else partner.lanes_backward
	if count == 0:
		return offset
	var partner_offset := _lane_offset(partner, partner_forward, mini(index, count - 1))
	return partner_offset if partner_forward == forward else -partner_offset


static func _offset_polyline(pl: PackedVector3Array, normals: PackedVector2Array,
		offset: float, start: float, finish: float, base_half_width: float, taper: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var total := RoadGeometry.length_xz(pl)
	var zone := minf(taper["length"], total * 0.5)
	var walked := 0.0
	for i in range(pl.size()):
		if i > 0:
			walked += Vector2(pl[i].x - pl[i - 1].x, pl[i].z - pl[i - 1].z).length()
		var distance := minf(walked, total - walked)
		var seam := start if walked < total * 0.5 else finish
		var eased := lerpf(seam, offset, smoothstep(0.0, zone, distance))
		var half_width := RoadMeshBuilder.half_width_at(base_half_width, walked, total, taper)
		var n := normals[i] * clampf(eased, -half_width, half_width)
		out.append(pl[i] + Vector3(n.x, 0.0, n.y))
	return out


## Maps the road taper boundary to distance along the offset lane.
static func _lane_distance_at_taper_start(lane: LanePath, pl: PackedVector3Array,
		forward: bool, zone: float) -> float:
	var remaining := zone
	for i in range(lane.points.size() - 1, 0, -1):
		var end := i if forward else pl.size() - 1 - i
		var prev := end - 1 if forward else end + 1
		var segment := Vector2(pl[end].x - pl[prev].x, pl[end].z - pl[prev].z).length()
		if segment > 0.0 and remaining <= segment:
			return lerpf(lane.cumulative[i], lane.cumulative[i - 1], remaining / segment)
		remaining -= segment
	return 0.0


func _add_lane(edge: RoadGraph.RoadEdge, lane_index: int, points: PackedVector3Array, start_node: String, end_node: String) -> LanePath:
	var lp := LanePath.new()
	lp.id = paths.size()
	lp.edge_id = edge.id
	lp.road_class = edge.road_class
	lp.lane_index = lane_index
	lp.speed_kph = edge.speed_kph
	lp.tunnel = edge.tunnel
	_set_points(lp, points)
	paths.append(lp)
	if not _by_edge_start.has(start_node):
		_by_edge_start[start_node] = []
	_by_edge_start[start_node].append(lp.id)
	if not _by_edge_end.has(end_node):
		_by_edge_end[end_node] = []
	_by_edge_end[end_node].append(lp.id)
	return lp


static func _set_points(lp: LanePath, points: PackedVector3Array) -> void:
	lp.points = points
	lp.cumulative = PackedFloat32Array()
	var d := 0.0
	lp.cumulative.append(0.0)
	for i in range(points.size() - 1):
		d += Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
		lp.cumulative.append(d)
	lp.length = d


func _connect_node(graph: RoadGraph, nid: String) -> void:
	var arriving: Array = _by_edge_end.get(nid, [])
	var leaving: Array = _by_edge_start.get(nid, [])
	# Leaving lanes grouped by their road.
	var by_road := {}
	for b_id in leaving:
		var b: LanePath = paths[b_id]
		if not by_road.has(b.edge_id):
			by_road[b.edge_id] = []
		by_road[b.edge_id].append(b)
	var reversals := {}  # arriving lane id -> outgoing lanes deferred until normal exits are known
	for edge_id: String in by_road:
		var outs: Array = by_road[edge_id]
		# Arriving lanes that carry straight on into this road (a road continuing past a node,
		# a fork, a merge, straight across a junction) keep their lane: each joins the lane
		# nearest where it ends, and a lane that only starts here (an added lane) takes the
		# nearest arriving one. All-to-all here let cars hop sideways across lanes over a node a
		# few metres long (#93, #107). Turns still reach every lane of the road they turn into.
		var through := {}  # arriving lane id -> legal through lanes on this road
		var arrivals_by_exit := {}  # outgoing lane id -> arriving through lanes
		for a_id in arriving:
			var a: LanePath = paths[a_id]
			if a.edge_id == edge_id:
				continue  # U-turns: dead ends only, below
			var dir_in := a.direction_at(a.length)
			for b: LanePath in outs:
				var straightness := dir_in.dot(b.direction_at(0.0))
				if straightness < REVERSAL_COS:
					if not b.parking_only and a.road_class not in HIGHWAY_CLASSES and b.road_class not in HIGHWAY_CLASSES:
						if not reversals.has(a.id):
							reversals[a.id] = []
						reversals[a.id].append(b)
				elif straightness >= THROUGH_COS:
					if not through.has(a.id):
						through[a.id] = []
					through[a.id].append(b)
					if not arrivals_by_exit.has(b.id):
						arrivals_by_exit[b.id] = []
					arrivals_by_exit[b.id].append(a)
				else:
					_add_connector(a, b, nid, graph)
		var fed := {}
		for a_id: int in through:
			var a: LanePath = paths[a_id]
			var best := _nearest_start(through[a_id], a.points[a.points.size() - 1])
			_add_connector(a, best, nid, graph, true)
			fed[best.id] = true
		for b: LanePath in outs:
			if not fed.has(b.id) and arrivals_by_exit.has(b.id):
				var nearest := _nearest_end(arrivals_by_exit[b.id], b.points[0])
				_add_connector(nearest, b, nid, graph, true, true)
	for a_id in arriving:
		var a: LanePath = paths[a_id]
		if reversals.has(a.id):
			var has_exit := false
			for connector_id in a.next:
				if not paths[paths[connector_id].next[0]].parking_only:
					has_exit = true
					break
			if not has_exit:
				for b: LanePath in reversals[a.id]:
					_add_connector(a, b, nid, graph)
		var public_exit := false
		for connector_id in a.next:
			if not paths[paths[connector_id].next[0]].parking_only:
				public_exit = true
				break
		if a.next.is_empty() or (not a.parking_only and not public_exit):
			# Dead end (or only way out is back the same road, or into a driveway traffic may not
			# use): U-turn to a lane leaving along our own edge.
			for b_id in leaving:
				var b: LanePath = paths[b_id]
				if b.edge_id == a.edge_id:
					_add_connector(a, b, nid, graph)


## The lane in `lanes` whose first point is nearest `p`.
static func _nearest_start(lanes: Array, p: Vector3) -> LanePath:
	var best: LanePath = lanes[0]
	for l: LanePath in lanes:
		if l.points[0].distance_to(p) < best.points[0].distance_to(p):
			best = l
	return best


## The lane in `lanes` whose last point is nearest `p`.
static func _nearest_end(lanes: Array, p: Vector3) -> LanePath:
	var best: LanePath = lanes[0]
	for l: LanePath in lanes:
		if l.points[l.points.size() - 1].distance_to(p) < best.points[best.points.size() - 1].distance_to(p):
			best = l
	return best


func _add_connector(a: LanePath, b: LanePath, nid: String, graph: RoadGraph, through: bool = false, added: bool = false) -> void:
	var p0 := a.points[a.points.size() - 1]
	var p2 := b.points[0]
	var dir_in := a.direction_at(a.length)
	var dir_out := b.direction_at(0.0)
	var straightness := dir_in.dot(dir_out)
	var pts := PackedVector3Array()
	var handles := PackedVector3Array()
	var handoff := false
	if through and straightness >= HANDOFF_COS:
		# Follow the incoming lane to the exit station. A small residual offset can
		# be blended on the destination lane, including at a zero-length seam.
		var advance := maxf((p2 - p0).dot(dir_in), 0.0)
		var end := p0 + dir_in * advance
		if advance > 0.001:
			end.y = p2.y
		var offset := end - p2
		offset.y = 0.0
		var width := minf(_lane_width(graph.edges[a.edge_id]), _lane_width(graph.edges[b.edge_id]))
		if offset.length() <= width:
			handoff = true
			pts = PackedVector3Array([p0, end])
	if through and not handoff:
		# A cubic follows both lane headings and reaches the next lane exactly,
		# even when the two tangent lines are parallel or their intersection is behind us.
		var chord := p2 - p0
		var handle := maxf(Vector2(chord.x, chord.z).length() / 3.0, MIN_CURVE_HANDLE_M)
		handles = PackedVector3Array([dir_in * handle, dir_out * handle])
		pts.append(p0)
		for step in range(1, CONNECTOR_STEPS):
			var t := float(step) / CONNECTOR_STEPS
			pts.append(p0 + Vector3.ZERO.bezier_interpolate(handles[0], chord - handles[1], chord, t))
		pts.append(p2)
	elif not through:
		# Control point: where the incoming and outgoing lane lines would meet, or the midpoint bent toward the centre.
		var hit: Variant = Geometry2D.line_intersects_line(Vector2(p0.x, p0.z), Vector2(dir_in.x, dir_in.z), Vector2(p2.x, p2.z), Vector2(-dir_out.x, -dir_out.z))
		var ctrl: Vector3
		if hit != null and Vector2(p0.x, p0.z).distance_to(hit) < 60.0:
			ctrl = Vector3(hit.x, (p0.y + p2.y) * 0.5, hit.y)
		else:
			ctrl = (p0 + p2) * 0.5
		for s in range(CONNECTOR_STEPS + 1):
			var t := float(s) / CONNECTOR_STEPS
			pts.append(p0.lerp(ctrl, t).lerp(ctrl.lerp(p2, t), t))
	var c := LanePath.new()
	c.id = paths.size()
	c.edge_id = ""
	c.road_class = a.road_class
	c.is_connector = true
	c.added_lane = added
	if handoff:
		c.through_heading = dir_in
	c.curve_handles = handles
	c.junction_node = nid if graph.degree(nid) >= 3 and not graph.is_fork(nid) else ""
	c.straightness = straightness
	c.speed_kph = mini(a.speed_kph, b.speed_kph)
	_set_points(c, pts)
	c.next.append(b.id)
	paths.append(c)
	a.next.append(c.id)


## Lane paths (not connectors) within `radius` of a position, for spawning.
func lanes_near(position: Vector3, radius: float) -> Array[LanePath]:
	var out: Array[LanePath] = []
	for lp in paths:
		if lp.is_connector or lp.points.is_empty():
			continue
		var mid := lp.position_at(lp.length * 0.5)
		if Vector2(mid.x - position.x, mid.z - position.z).length() <= radius:
			out.append(lp)
	return out


## Picks a following path, preferring straighter turns. Returns -1 at a true dead end.
## Picks a following path, preferring straight ones. `preferred` narrows the candidates
## when any pass it (a bus heads for a bus lane), else `allowed` does (a car keeps out of bus
## lanes); when nothing passes either, any candidate will do.
func choose_next(lp: LanePath, rng: RandomNumberGenerator, allowed: Callable = Callable(), preferred: Callable = Callable()) -> int:
	if lp.next.is_empty():
		return -1
	# Parking aisles and driveways are never traffic's, even when nothing else continues:
	# a street ending in a driveway is a dead end to traffic.
	var options := PackedInt32Array()
	for n in lp.next:
		if not paths[n].parking_only:
			options.append(n)
	if options.is_empty():
		return -1
	var open_options := options
	for test: Callable in [preferred, allowed]:
		if not test.is_valid():
			continue
		var filtered := PackedInt32Array()
		for n in open_options:
			if test.call(paths[n]):
				filtered.append(n)
		if not filtered.is_empty():
			options = filtered
			break
	# An added lane is a fallback for its own road. Keep other turning choices and lane restrictions.
	var continuing_roads := {}
	for n in options:
		var candidate: LanePath = paths[n]
		if candidate.is_connector and candidate.straightness >= THROUGH_COS and not candidate.added_lane:
			continuing_roads[paths[candidate.next[0]].edge_id] = true
	var preferred_options := PackedInt32Array()
	for n in options:
		var candidate: LanePath = paths[n]
		if not candidate.added_lane or not continuing_roads.has(paths[candidate.next[0]].edge_id):
			preferred_options.append(n)
	options = preferred_options
	var total := 0.0
	var weights := PackedFloat32Array()
	for n in options:
		var w := 0.15 + maxf(paths[n].straightness, 0.0) * 1.0
		weights.append(w)
		total += w
	var r := rng.randf() * total
	for i in range(options.size()):
		r -= weights[i]
		if r <= 0.0:
			return options[i]
	return options[options.size() - 1]
