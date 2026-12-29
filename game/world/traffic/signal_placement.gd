class_name SignalPlacement
extends RefCounted
## Where the signals of a signalised junction stand (add-street-lights-and-signals).
##
## Approach: each approach (an edge carrying traffic into the node) is signalled from the far
## side of the junction, facing the drivers coming in, as in Ontario. The far side is the arm
## leaving the node most nearly straight on; its right-hand corner (seen by the approaching
## driver) is the pole's base. Working in the approach's frame (along = travel `t`, across =
## right of travel `r`, origin at the approach's end beside the node), each incoming lane's
## centre gives a head's across offset, so a head hangs straight ahead of the drivers it is
## for even where the far road's lanes sit to one side, and the pole's along offset is the heads' along offset.
## A wide approach (two or more incoming lanes, or a major road) hangs one head per lane from a
## mast arm reaching from the pole over the lanes; lanes past the arm's reach get a post on
## the far left. A small approach has a head on a post at the far right corner, and a second
## post at the far left when the road is wide. Walk signals stand at both ends of each marked
## crossing near a signalised node, facing across it.

const CORNER_OUT_M := 1.0  # the pole stands this far beyond the ribbon's edge
const SHARED_OUT_M := 0.22  # a walk signal on a shared pole stands this far out in front of it
const SAME_FACING_RAD := 0.6
const CROSSED_DOT := 0.5  # an arm within ~60 degrees of square to a crossing is one it crosses
const NO_WALK := -2  # a walk signal's phase when every phase releases traffic across it: a steady hand
const MAST_CLASSES := ["motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link", "primary_link", "secondary_link"]
const DEFAULTS := {
	"signal_arm_height_m": 5.6,
	"signal_arm_max_m": 12.0,
	"signal_post_head_m": 3.6,
	"signal_far_left_min_m": 10.0,
	"signal_no_far_arm_m": 4.0,
	"walk_head_m": 2.7,
	"walk_crossing_reach_m": 12.0,
	"signal_mast_merge_m": 3.0,
	"walk_on_mast_m": 5.0,
	"walk_share_post_m": 3.5,
}


## One signal structure: a pole at `base` (on the road surface), facing `facing` (yaw, the
## heads' fronts toward the drivers), with an arm of `arm_m` (0 for a post) and heads at
## `heads` (world centre of each head).
class Mast:
	extends RefCounted
	var node_id: String
	var edge_id: String
	var base: Vector3
	var yaw: float
	var across: Vector3  # unit, from the pole along the arm (over the lanes)
	var arm_m: float = 0.0
	var arm_y: float = 0.0
	var heads: PackedVector3Array = PackedVector3Array()


## A walk signal at one end of a crossing: `at` (the head's centre), facing `yaw`, showing
## the light of the traffic phase running alongside the crossing (`node_id`, `phase`; NO_WALK
## when no phase leaves the crossing clear).
class WalkHead:
	extends RefCounted
	var node_id: String
	var phase: int
	var base: Vector3
	var at: Vector3
	var yaw: float
	var own_pole: bool = true  # false when it hangs on a mast's pole or another walk signal's


## The masts for every signalised approach in `graph`.
static func masts(graph: RoadGraph, junctions: Dictionary, signals: SignalController, config: Dictionary = {}) -> Array[Mast]:
	var cfg := DEFAULTS.duplicate()
	cfg.merge(config, true)
	var out: Array[Mast] = []
	for nid in graph.sorted_node_ids():
		if not signals.is_signalised(nid):
			continue
		var node: RoadGraph.RoadNode = graph.nodes[nid]
		var j: JunctionBuilder.Junction = junctions.get(nid)
		var first := out.size()
		for eid in graph.incident(nid):
			var e: RoadGraph.RoadEdge = graph.edges[eid]
			if not (e.to_node == nid or not e.oneway):
				continue
			for m in approach_masts(graph, node, j, e, cfg):
				_add_mast(out, first, m, signals, float(cfg["signal_mast_merge_m"]))
	return out


## Adds `m` unless one of its node's masts (from index `first` of `out`) already stands within
## `merge_m`, faces the same way and shows the same phase, as when a street reaches a junction
## as two edges; then the one with more heads stays.
static func _add_mast(out: Array[Mast], first: int, m: Mast, signals: SignalController, merge_m: float) -> void:
	for i in range(first, out.size()):
		var o := out[i]
		if (Vector2(o.base.x - m.base.x, o.base.z - m.base.z).length() <= merge_m
				and absf(angle_difference(o.yaw, m.yaw)) < SAME_FACING_RAD
				and signals.phase_of(o.node_id, o.edge_id) == signals.phase_of(m.node_id, m.edge_id)):
			if m.heads.size() > o.heads.size():
				out[i] = m
			return
	out.append(m)


## The masts signalling approach `e` into `node`.
static func approach_masts(graph: RoadGraph, node: RoadGraph.RoadNode, j: JunctionBuilder.Junction, e: RoadGraph.RoadEdge, cfg: Dictionary) -> Array[Mast]:
	var t2 := -graph.direction_from(e, node.id)  # travel, toward the node
	var r2 := Vector2(-t2.y, t2.x)  # right of travel
	var t := Vector3(t2.x, 0.0, t2.y)
	var r := Vector3(r2.x, 0.0, r2.y)
	var end := graph.end_point(e, node.id)
	var origin := Vector3(end.x, node.position.y, end.z)
	var trim: float = j.trims.get(e.id, 6.0) if j != null else 6.0
	origin -= t * trim  # where the approach's ribbon ends (the stop line side)
	var far := _far_arm(graph, node, e, t2)
	var along: float
	var far_half: float
	var far_lateral := 0.0
	if far != null:
		var far_trim: float = j.trims.get(far.id, 6.0) if j != null else 6.0
		var far_end := graph.end_point(far, node.id)
		var far_dir := graph.direction_from(far, node.id)
		var far_mouth := Vector3(far_end.x, node.position.y, far_end.z) + Vector3(far_dir.x, 0.0, far_dir.y) * far_trim
		along = (far_mouth - origin).dot(t)
		# The far road may sit off to one side and cross at an angle: its curbs, measured across
		# the approach at that point, are its half-width stretched by the angle either side of
		# where its centreline is.
		far_lateral = (far_mouth - origin).dot(r)
		far_half = far.width_m * 0.5 / maxf(absf(Vector2(far_dir.x, far_dir.y).dot(t2)), 0.5)
	else:
		# No road straight on (a T from its stem): the far curb of the road across.
		var across_half := 0.0
		for oid in graph.incident(node.id):
			if oid != e.id:
				across_half = maxf(across_half, (graph.edges[oid] as RoadGraph.RoadEdge).width_m * 0.5)
		along = trim + across_half + float(cfg["signal_no_far_arm_m"])
		far_half = e.width_m * 0.5
	along = maxf(along, 2.0)
	var yaw := atan2(-t.x, -t.z)  # faces back down the approach (a node's -Z is its front)
	var lanes := incoming_lane_offsets(e, node.id)
	var right_s := far_lateral + far_half + CORNER_OUT_M
	var left_s := far_lateral - far_half - CORNER_OUT_M
	if not lanes.is_empty():
		# Never inside the outermost incoming lanes (lane offsets run left to right).
		right_s = maxf(right_s, lanes[lanes.size() - 1] + CORNER_OUT_M)
		left_s = minf(left_s, lanes[0] - CORNER_OUT_M)
	var base_right := origin + t * along + r * right_s
	var masts: Array[Mast] = []
	var major := MAST_CLASSES.has(e.road_class)
	if lanes.size() >= 2 or major:
		var arm_y := node.position.y + float(cfg["signal_arm_height_m"])
		var reach := float(cfg["signal_arm_max_m"])
		var mast := _mast(node, e, base_right, yaw, -r)
		mast.arm_y = arm_y
		var leftover: PackedFloat32Array = PackedFloat32Array()
		var farthest := 0.0
		for s in lanes:
			var span := right_s - s
			if span <= reach - 0.4:
				mast.heads.append(origin + t * along + r * s + Vector3.UP * (arm_y - node.position.y - 0.55))
				farthest = maxf(farthest, span)
			else:
				leftover.append(s)
		mast.arm_m = farthest + 0.4
		masts.append(mast)
		if not leftover.is_empty():
			var post := _mast(node, e, origin + t * along + r * left_s, yaw, r)
			post.heads.append(post.base + Vector3.UP * float(cfg["signal_post_head_m"]))
			masts.append(post)
	else:
		var post := _mast(node, e, base_right, yaw, -r)
		post.heads.append(post.base + Vector3.UP * float(cfg["signal_post_head_m"]))
		masts.append(post)
		if e.width_m >= float(cfg["signal_far_left_min_m"]):
			var left := _mast(node, e, origin + t * along + r * left_s, yaw, r)
			left.heads.append(left.base + Vector3.UP * float(cfg["signal_post_head_m"]))
			masts.append(left)
	return masts


static func _mast(node: RoadGraph.RoadNode, e: RoadGraph.RoadEdge, base: Vector3, yaw: float, across: Vector3) -> Mast:
	var m := Mast.new()
	m.node_id = node.id
	m.edge_id = e.id
	m.base = base
	m.yaw = yaw
	m.across = across
	return m


## The arm leaving `node` most nearly straight on from travel `t2` (within 45 degrees), or null.
static func _far_arm(graph: RoadGraph, node: RoadGraph.RoadNode, e: RoadGraph.RoadEdge, t2: Vector2) -> RoadGraph.RoadEdge:
	var best: RoadGraph.RoadEdge = null
	var best_dot := cos(deg_to_rad(45.0))
	for oid in graph.incident(node.id):
		if oid == e.id:
			continue
		var o: RoadGraph.RoadEdge = graph.edges[oid]
		var d := graph.direction_from(o, node.id).dot(t2)
		if d > best_dot:
			best_dot = d
			best = o
	return best


## Across offsets (right of travel, from the approach's centreline) of the lanes carrying
## traffic from `e` into `node_id`, left to right.
static func incoming_lane_offsets(e: RoadGraph.RoadEdge, node_id: String) -> PackedFloat32Array:
	var arriving_forward := e.to_node == node_id
	var n := e.lanes_forward if arriving_forward else e.lanes_backward
	var m := e.lanes_backward if arriving_forward else e.lanes_forward
	if e.oneway:
		n = maxi(e.lanes_forward, 1)
		m = 0
	n = maxi(n, 1)
	var total := maxi(n + m, 1)
	var cw := e.carriageway_m()
	var lane_w := cw / float(total)
	# carriageway_offset is right of the edge's own direction; arriving backward flips it.
	var centre := e.carriageway_offset() * (1.0 if arriving_forward else -1.0)
	var out := PackedFloat32Array()
	for k in range(n):
		out.append(centre - cw * 0.5 + (float(m + k) + 0.5) * lane_w)
	return out


## The walk signals at the marked crossings near each signalised node.
static func walk_heads(graph: RoadGraph, junctions: Dictionary, signals: SignalController, config: Dictionary = {}) -> Array[WalkHead]:
	var cfg := DEFAULTS.duplicate()
	cfg.merge(config, true)
	var out: Array[WalkHead] = []
	var reach := float(cfg["walk_crossing_reach_m"])
	var nodes := signals.signalised_nodes()
	nodes.sort()
	for w in graph.pedestrian:
		if w.kind != "crossing" or w.covered or w.polyline.size() < 2:
			continue
		var a := w.polyline[0]
		var b := w.polyline[w.polyline.size() - 1]
		var mid := (a + b) * 0.5
		var d2 := Vector2(b.x - a.x, b.z - a.z)
		if d2.length() < 1.0:
			continue
		d2 = d2.normalized()
		var best := ""
		var best_d := INF
		for nid: String in nodes:
			var p: Vector3 = (graph.nodes[nid] as RoadGraph.RoadNode).position
			var j: JunctionBuilder.Junction = junctions.get(nid)
			var limit := reach
			if j != null:
				for v: float in j.trims.values():
					limit = maxf(limit, v + reach)
			var dist := Vector2(mid.x - p.x, mid.z - p.z).length()
			if dist < limit and dist < best_d:
				best_d = dist
				best = nid
		if best == "":
			continue
		# The traffic running alongside the crossing: the arm most nearly parallel to it, whose
		# phase must not also release an arm the crossing crosses (on a skewed junction both
		# can share a phase; then the crossing keeps the hand, phase NO_WALK).
		var crossed := {}
		for eid in graph.incident(best):
			var ph := signals.phase_of(best, eid)
			if ph >= 0 and absf(graph.direction_from(graph.edges[eid], best).dot(d2)) < CROSSED_DOT:
				crossed[ph] = true
		var phase := -1
		var best_dot := 0.0
		var any_phase := false
		for eid in graph.incident(best):
			var dd := absf(graph.direction_from(graph.edges[eid], best).dot(d2))
			var ph := signals.phase_of(best, eid)
			if ph < 0:
				continue
			any_phase = true
			if dd >= CROSSED_DOT and not crossed.has(ph) and dd > best_dot:
				best_dot = dd
				phase = ph
		if not any_phase:
			continue
		if phase < 0:
			phase = NO_WALK
		for end_pair: Array in [[a, b], [b, a]]:
			var from: Vector3 = end_pair[0]
			var to: Vector3 = end_pair[1]
			var dir := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
			var h := WalkHead.new()
			h.node_id = best
			h.phase = phase
			h.base = from - dir * 0.6  # just behind the kerb, off the crossing
			h.at = h.base + Vector3.UP * float(cfg["walk_head_m"])
			h.yaw = atan2(dir.x, dir.z)  # its front (+Z) faces across, toward the far end
			out.append(h)
	return out


## Hangs walk signals on a pole that already stands close by, as real corners do: a mast's within
## `walk_on_mast_m`, else another walk signal's post within `walk_share_post_m`.
static func share_poles(walks: Array[WalkHead], masts: Array[Mast], config: Dictionary = {}) -> void:
	var cfg := DEFAULTS.duplicate()
	cfg.merge(config, true)
	var poles := {}  # node id -> PackedVector3Array of mast bases
	for m in masts:
		if not poles.has(m.node_id):
			poles[m.node_id] = PackedVector3Array()
		poles[m.node_id].append(m.base)
	var posts := {}  # node id -> PackedVector3Array of walk posts standing on their own
	for w in walks:
		var pole: Variant = _nearest_within(poles.get(w.node_id, PackedVector3Array()), w.base, float(cfg["walk_on_mast_m"]))
		if pole == null:
			pole = _nearest_within(posts.get(w.node_id, PackedVector3Array()), w.base, float(cfg["walk_share_post_m"]))
		if pole == null:
			if not posts.has(w.node_id):
				posts[w.node_id] = PackedVector3Array()
			posts[w.node_id].append(w.base)
			continue
		w.own_pole = false
		w.at = Vector3(pole.x, w.at.y, pole.z) + Basis(Vector3.UP, w.yaw) * Vector3.BACK * SHARED_OUT_M
		w.base = pole


static func _nearest_within(points: PackedVector3Array, at: Vector3, reach: float) -> Variant:
	var best: Variant = null
	var best_d := reach
	for p in points:
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if d <= best_d:
			best_d = d
			best = p
	return best
