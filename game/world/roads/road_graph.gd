class_name RoadGraph
extends RefCounted
## In-memory road graph loaded from road_graph.v0.json (see docs/pack-format).
## Positions are local metres: x east, y up, z south.


class RoadNode:
	extends RefCounted
	var id: String
	var position: Vector3
	var ground_y: float
	var junction_type: String
	var control: String = "none"  # signals | stop | give_way | none


class RoadEdge:
	extends RefCounted
	var id: String
	var from_node: String
	var to_node: String
	var polyline: PackedVector3Array
	var road_class: String
	var lanes_forward: int
	var lanes_backward: int
	var oneway: bool
	var speed_kph: int
	var width_m: float
	var layer: int
	var bus: String = ""  # "only": buses only; "lane": forward lane bus_lane is reserved
	var bus_lane: int = -1
	var bridge: bool
	var tunnel: bool
	var profile: String = ""  # "tunnel": a dug road passage (RoadTunnelBuilder, add-road-tunnels)
	var top: PackedFloat32Array = PackedFloat32Array()  # with profile tunnel: the cover height per point
	var cut: Array[bool] = []  # with profile tunnel, per segment: cut open (portals, thin cover); else buried
	var control_to: String = "none"  # stop | signals | none for traffic arriving at to_node
	var control_from: String = "none"
	var name: String
	var osm_way_id: int
	var length_m: float
	## Paved shoulders outside the lanes, left and right of the direction of travel, inside
	## width_m (add-road-shoulders).
	var shoulder_left_m: float = 0.0
	var shoulder_right_m: float = 0.0

	## Width of the lanes alone: width_m less the shoulders.
	func carriageway_m() -> float:
		return maxf(width_m - shoulder_left_m - shoulder_right_m, 0.5)

	## Offset of the lanes' centre from the centreline (positive = right of travel).
	func carriageway_offset() -> float:
		return (shoulder_left_m - shoulder_right_m) * 0.5


class PedestrianWay:
	extends RefCounted
	var id: String
	var polyline: PackedVector3Array
	var road_class: String
	var kind: String  # sidewalk | crossing | footway | path | steps | cycleway | pedestrian | track
	var covered: bool = false  # passes under a road or building: not drawn as a ribbon
	var layer: int = 0
	var profile: String = ""  # "tunnel": a dug passage (UnderpassBuilder); "trench": ramps down to one
	var top: PackedFloat32Array = PackedFloat32Array()  # tunnel ceiling height per point
	var width_m: float
	var name: String


var meta: Dictionary = {}
var nodes: Dictionary = {}  # id -> RoadNode
var edges: Dictionary = {}  # id -> RoadEdge
var pedestrian: Array[PedestrianWay] = []
var bus_stops: Array = []  # [{"id", "position": Vector3, "edge"}]
var gores: Array = []  # [{"id", "points": PackedVector3Array, "half_m": PackedFloat32Array}] (add-road-shoulders 1.4)
var _incident: Dictionary = {}  # node id -> Array[String] of edge ids
var _roundabouts: Dictionary = {}  # edge id -> true, found once by roundabout_edges
var _roundabouts_found: bool = false
var _osm_node_aliases: Dictionary[int, String] = {}


## Loads a graph from an absolute or res:// path. Returns null and logs on failure.
static func load_from_file(path: String) -> RoadGraph:
	if not FileAccess.file_exists(path):
		push_error("RoadGraph: file not found: %s" % path)
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("RoadGraph: not a JSON object: %s" % path)
		return null
	return from_dict(parsed)


## Builds a graph from the parsed JSON dictionary.
static func from_dict(data: Dictionary) -> RoadGraph:
	var g := RoadGraph.new()
	g.meta = data.get("meta", {})
	for n: Dictionary in data.get("nodes", []):
		var node := RoadNode.new()
		node.id = n["id"]
		node.position = _vec(n["position"])
		node.ground_y = float(n.get("ground_y", 0.0))
		node.junction_type = n.get("junction_type", "junction")
		node.control = str(n.get("control", "none"))
		g.nodes[node.id] = node
		g._incident[node.id] = []
		for source_id: Variant in n.get("osm_node_ids", []):
			var osm_id := int(source_id)
			if node.id != "n%d" % osm_id:
				g._osm_node_aliases[osm_id] = node.id
	for e: Dictionary in data.get("edges", []):
		var edge := RoadEdge.new()
		edge.id = e["id"]
		edge.from_node = e["from"]
		edge.to_node = e["to"]
		var pl := PackedVector3Array()
		for p in e["polyline"]:
			pl.append(_vec(p))
		edge.polyline = pl
		edge.road_class = e["class"]
		edge.lanes_forward = int(e["lanes_forward"])
		edge.lanes_backward = int(e["lanes_backward"])
		edge.oneway = bool(e["oneway"])
		edge.speed_kph = int(e["speed_kph"])
		edge.width_m = float(e["width_m"])
		edge.bus = str(e.get("bus", ""))
		edge.bus_lane = int(e.get("bus_lane", -1))
		edge.shoulder_left_m = float(e.get("shoulder_left_m", 0.0))
		edge.shoulder_right_m = float(e.get("shoulder_right_m", 0.0))
		edge.layer = int(e["layer"])
		edge.bridge = bool(e["bridge"])
		edge.tunnel = bool(e["tunnel"])
		edge.profile = str(e.get("profile", ""))
		for t: Variant in e.get("top", []):
			edge.top.append(float(t))
		for c: Variant in e.get("cut", []):
			edge.cut.append(bool(c))
		edge.control_to = str(e.get("control_to", "none"))
		edge.control_from = str(e.get("control_from", "none"))
		edge.name = str(e["name"]) if e["name"] != null else ""
		edge.osm_way_id = int(e["osm_way_id"])
		edge.length_m = float(e["length_m"])
		g.edges[edge.id] = edge
		g._incident[edge.from_node].append(edge.id)
		if edge.to_node != edge.from_node:
			g._incident[edge.to_node].append(edge.id)
	for w: Dictionary in data.get("pedestrian_ways", []):
		var pw := PedestrianWay.new()
		pw.id = w["id"]
		var pl := PackedVector3Array()
		for pt in w["polyline"]:
			pl.append(_vec(pt))
		pw.polyline = pl
		pw.road_class = w["class"]
		pw.kind = w.get("kind", "footway")
		pw.width_m = float(w.get("width_m", 1.5))
		pw.covered = bool(w.get("covered", false))
		pw.layer = int(w.get("layer", 0))
		pw.profile = str(w.get("profile", ""))
		for t in w.get("top", []):
			pw.top.append(float(t))
		pw.name = str(w["name"]) if w.get("name") != null else ""
		g.pedestrian.append(pw)
	for st in data.get("bus_stops", []):
		var pos: Array = st["position"]
		g.bus_stops.append({"id": str(st["id"]), "position": Vector3(float(pos[0]), float(pos[1]), float(pos[2])), "edge": str(st["edge"])})
	for gore: Dictionary in data.get("gores", []):
		var pts := PackedVector3Array()
		for pt in gore["points"]:
			pts.append(_vec(pt))
		g.gores.append({"id": str(gore["id"]), "points": pts, "half_m": PackedFloat32Array(gore["half_m"])})
	return g


static func _vec(p: Array) -> Vector3:
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


## Edge ids touching a node.
func incident(node_id: String) -> Array:
	return _incident.get(node_id, [])


## Graph node id for an OSM node, including when the importer merged it into a junction.
func node_id_for_osm(osm_id: int) -> String:
	return _osm_node_aliases.get(osm_id, "n%d" % osm_id)


## Number of edges touching a node.
func degree(node_id: String) -> int:
	return incident(node_id).size()


## Control a car meets when it reaches `node_id` along `edge`: signals if the junction has
## signals on the node or any approach, else the approach's own stop (or an all-way stop on
## the node), else none.
func approach_control(edge: RoadEdge, node_id: String) -> String:
	if is_signalised(node_id):
		return "signals"
	var own := edge.control_to if edge.to_node == node_id else edge.control_from
	if own == "stop" or nodes[node_id].control == "stop":
		return "stop"
	return "none"


## True when the node or any approach into it carries traffic signals.
func is_signalised(node_id: String) -> bool:
	if nodes[node_id].control == "signals":
		return true
	for eid in incident(node_id):
		var e: RoadEdge = edges[eid]
		if (e.to_node == node_id and e.control_to == "signals") or (e.from_node == node_id and e.control_from == "signals"):
			return true
	return false


## True at a node the importer tagged as a fork (ramp leaving) or merge (ramp arriving).
func is_fork(node_id: String) -> bool:
	var t: String = nodes[node_id].junction_type
	return t == "fork" or t == "merge"


## At a fork or merge, the edge that continues straight through from `edge`: the incident
## edge whose direction is most opposite, never the ramp. A ramp leaves almost in line with
## its road, so direction alone can pick it. Returns "" when `edge` is the ramp (its partner
## would be a through edge, not a continuation) or the node is not a fork.
func through_partner(edge: RoadEdge, node_id: String) -> String:
	if not is_fork(node_id):
		return ""
	var ramp := _ramp_at(node_id)
	if edge.id == ramp:
		return ""
	var mine := direction_from(edge, node_id)
	var best := ""
	var best_dot := 1.0
	for other_id in incident(node_id):
		if other_id == edge.id or other_id == ramp:
			continue
		var d := mine.dot(direction_from(edges[other_id], node_id))
		if d < best_dot:
			best_dot = d
			best = other_id
	return best


## The edge that leaves or joins at a fork or merge: the narrowest, and of two as narrow the
## link road.
func _ramp_at(node_id: String) -> String:
	var ramp := ""
	for id in incident(node_id):
		if ramp == "" or edges[id].width_m < edges[ramp].width_m:
			ramp = id
		elif edges[id].width_m == edges[ramp].width_m and edges[id].road_class.ends_with("_link") and not edges[ramp].road_class.ends_with("_link"):
			ramp = id
	return ramp


## The edge's end point at the given node. At a merged junction this can sit beside the node
## position: each carriageway keeps its own straight line through the junction.
func end_point(edge: RoadEdge, node_id: String) -> Vector3:
	return edge.polyline[0] if edge.from_node == node_id else edge.polyline[edge.polyline.size() - 1]


## Unit direction (xz plane) of an edge leaving the given node, and the edge's
## first point away from the node. Returns {"dir": Vector2, "next": Vector3}.
func direction_from(edge: RoadEdge, node_id: String) -> Vector2:
	var pl := edge.polyline
	var a: Vector3
	var b: Vector3
	if edge.from_node == node_id:
		a = pl[0]
		b = pl[1]
	else:
		a = pl[pl.size() - 1]
		b = pl[pl.size() - 2]
	var d := Vector2(b.x - a.x, b.z - a.z)
	return d.normalized() if d.length_squared() > 0.0 else Vector2.RIGHT


const INDEX_CELL_M := 64.0
var _segment_index: Dictionary = {}  # Vector2i cell -> Array of [edge id, segment index]


## Nearest edge to a position in the xz plane. Returns {"edge": RoadEdge, "distance": float,
## "point": Vector3, "t": float along the polyline in metres}, or {} when nothing is within `radius`.
## Optional limits restrict elevation, eligible edges, and distance beyond the paved ribbon.
func nearest_edge(position: Vector3, radius: float = 60.0, max_dy: float = INF, accept: Callable = Callable(), ribbon_margin: float = INF) -> Dictionary:
	if _segment_index.is_empty():
		_build_segment_index()
	var p := Vector2(position.x, position.z)
	var best := {}
	var best_d := radius
	var filtered := accept.is_valid()
	var cells := int(ceil(radius / INDEX_CELL_M))
	var centre := Vector2i(int(floor(p.x / INDEX_CELL_M)), int(floor(p.y / INDEX_CELL_M)))
	for dx in range(-cells, cells + 1):
		for dz in range(-cells, cells + 1):
			for item in _segment_index.get(Vector2i(centre.x + dx, centre.y + dz), []):
				var e: RoadEdge = edges[item[0]]
				if filtered and not accept.call(e):
					continue
				var i: int = item[1]
				var a := Vector2(e.polyline[i].x, e.polyline[i].z)
				var b := Vector2(e.polyline[i + 1].x, e.polyline[i + 1].z)
				var q := Geometry2D.get_closest_point_to_segment(p, a, b)
				var d := q.distance_to(p)
				if d < best_d and d <= e.width_m * 0.5 + ribbon_margin:
					var t := a.distance_to(q)
					var y := lerpf(e.polyline[i].y, e.polyline[i + 1].y, t / maxf(a.distance_to(b), 0.001))
					if absf(y - position.y) > max_dy:
						continue  # a road on another level (a deck above, a road below)
					best_d = d
					best = {"edge": e, "distance": d, "point": Vector3(q.x, y, q.y), "segment": i, "t": t}
	return best


func _build_segment_index() -> void:
	for eid in edges:
		var e: RoadEdge = edges[eid]
		for i in range(e.polyline.size() - 1):
			var a := e.polyline[i]
			var b := e.polyline[i + 1]
			for cx in range(int(floor(minf(a.x, b.x) / INDEX_CELL_M)), int(floor(maxf(a.x, b.x) / INDEX_CELL_M)) + 1):
				for cz in range(int(floor(minf(a.z, b.z) / INDEX_CELL_M)), int(floor(maxf(a.z, b.z) / INDEX_CELL_M)) + 1):
					var key := Vector2i(cx, cz)
					if not _segment_index.has(key):
						_segment_index[key] = []
					_segment_index[key].append([eid, i])


## Sorted edge ids for deterministic iteration.
func sorted_edge_ids() -> Array:
	var ids := edges.keys()
	ids.sort()
	return ids


## Sorted node ids for deterministic iteration.
func sorted_node_ids() -> Array:
	var ids := nodes.keys()
	ids.sort()
	return ids


## A roundabout is at most this far around, and at least this round (1 is a circle, a square 0.79).
const ROUNDABOUT_MAX_M := 400.0
const ROUNDABOUT_ROUNDNESS := 0.8
## The circle bends at most this much at any point; a block of one-way streets has sharper corners.
const ROUNDABOUT_BEND_DEG := 75.0


## Ids of the one-way roads that make up roundabouts, as keys. Maps do not mark them, so they are
## told by their shape: following one-way roads, always keeping left at each node (exits leave on
## the right), comes back to the start around a small, round loop.
func roundabout_edges() -> Dictionary:
	if _roundabouts_found:
		return _roundabouts
	_roundabouts_found = true
	for start_id: String in sorted_edge_ids():
		if _roundabouts.has(start_id) or not edges[start_id].oneway:
			continue
		var ring := _ring_from(edges[start_id])
		for eid in ring:
			_roundabouts[eid] = true
	return _roundabouts


func _ring_from(first: RoadEdge) -> Array[String]:
	var ring: Array[String] = []
	var outline := PackedVector2Array()
	var edge := first
	var around := 0.0
	while true:
		ring.append(edge.id)
		for i in range(edge.polyline.size() - 1):
			outline.append(Vector2(edge.polyline[i].x, edge.polyline[i].z))
			around += outline[-1].distance_to(Vector2(edge.polyline[i + 1].x, edge.polyline[i + 1].z))
		if around > ROUNDABOUT_MAX_M:
			return []
		if edge.to_node == first.from_node:
			break
		var arriving := -direction_from(edge, edge.to_node)
		var next: RoadEdge = null
		var most_left := deg_to_rad(ROUNDABOUT_BEND_DEG)
		for eid: String in incident(edge.to_node):
			var other: RoadEdge = edges[eid]
			if not other.oneway or other.from_node != edge.to_node or ring.has(eid):
				continue
			var turn := arriving.angle_to(direction_from(other, edge.to_node))  # left is negative
			if absf(turn) <= deg_to_rad(ROUNDABOUT_BEND_DEG) and turn < most_left:
				most_left = turn
				next = other
		if next == null:
			return []
		edge = next
	return ring if _is_round(outline, around) else ([] as Array[String])


static func _is_round(outline: PackedVector2Array, around: float) -> bool:
	var area := 0.0
	var n := outline.size()
	for i in range(n):
		area += outline[i].cross(outline[(i + 1) % n]) * 0.5
		var into := outline[i] - outline[i - 1]
		var out := outline[(i + 1) % n] - outline[i]
		if into.length() > 0.5 and out.length() > 0.5 and absf(into.angle_to(out)) > deg_to_rad(ROUNDABOUT_BEND_DEG):
			return false
	# Right-hand traffic goes round anticlockwise seen from above: a negative area with z south.
	return n >= 6 and around > 0.0 and -area * 4.0 * PI / (around * around) >= ROUNDABOUT_ROUNDNESS
