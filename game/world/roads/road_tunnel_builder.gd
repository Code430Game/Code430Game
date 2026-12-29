class_name RoadTunnelBuilder
extends RefCounted
## Passages for road edges with the `tunnel` profile (add-road-tunnels; the importer's
## dig_road_tunnels). Each segment is either buried or cut (the edge's `cut` flags):
## - buried: the hill or the street above is the roof and the ground is left as it is; the
##   passage is only its inside: walls just outside the road edge from the bed to the ceiling,
##   the ceiling HEADROOM_M over the road, and a floor across under the road ribbon.
## - cut (the portals, and wherever the cover is too thin): as the underpasses, the terrain is
##   cut away in a strip HOLE_HALF_M wider than the road (holes_by_chunk) and thick walls from
##   the inner face out to the cut edge stand up to the cover (`top`), under a terrain-coloured
##   roof wider than the cut; the ceiling stays HEADROOM_M up (the cover where lower).
## A headwall closes each portal and each change between cut and buried, from the ceiling up
## to the cover, with wall ends from the inner to the outer face. The road ribbon itself is
## the road builder's. Faces have both windings so they read from inside and out; everything
## carries collision (it rides with the underpass mesh).
##
## Looks (update-tunnel-looks): where the cover leaves full headroom over both ends of a
## segment, the ceiling is an arch (the shape of a bored tunnel): the walls stand to SPRING_M
## and the arch rises to the crown at HEADROOM_M over the road's centre, inside the box the
## importer allows for. Shallow segments keep the flat ceiling (cut-and-cover), and a face
## fills the gap where an arch meets one. Each portal's headwall follows the opening in
## portal concrete, with a trim ring standing proud around it and wing walls flaring out.
## Lights along the crown are a separate mesh (lights_by_chunk).

const HEADROOM_M := 4.8  # road to ceiling underside (osm_import.underpasses.ROAD_HEADROOM_M)
const FLOOR_DROP_M := 0.05  # the floor across the passage sits this far under the road ribbon
const WALL_IN_M := UnderpassBuilder.WALL_IN_M  # osm_import.underpasses.ROAD_WALL_IN_M
const HOLE_HALF_M := UnderpassBuilder.HOLE_HALF_M
const ROOF_HALF_M := UnderpassBuilder.ROOF_HALF_M
const BEND_DOT := 0.9998  # cos of about 1 degree: a sharper joint inside a cut gets a bend hole
const MAX_MITER := 2.0  # the bend hole reaches at most this many half-widths out (a miter cap)
const SPRING_M := 3.0  # road to where an arched ceiling leaves the walls
const ARCH_STEPS := 8  # faces across an arch
const HOLE_OVERLAP_M := 0.05  # neighbouring cuts reach this far into each other
const PORTAL_COLOR := Color(0.50, 0.49, 0.46)
const TRIM_COLOR := Color(0.58, 0.57, 0.54)
const TRIM_W := 0.5  # the portal trim ring's width around the opening
const TRIM_PROUD := 0.3  # how far the trim stands out from the portal face
const WING_M := 6.0  # wing wall length out from the portal
const WING_FLARE_DEG := 30.0  # wing walls turn this far out from the road's line
const WING_END_H := 0.8  # a wing wall steps down to this height over the road at its end
const WING_CAP_M := 0.6  # a wing wall starts this far over the trim ring's top (the cover where lower)
const WING_FOOT_M := 1.0  # wing walls reach this far under the road, into sloping ground
const LIGHT_EVERY_M := 6.0  # ceiling lights along the crown
const LIGHT_LEN_M := 1.2
const LIGHT_HALF_W := 0.15
const LIGHT_DROP_M := 0.04  # under the ceiling, so the panel never sinks into it


## chunk -> RoadMeshBuilder.ChunkTriangles for every tunnel road edge, added to `buckets`.
static func build(edges: Dictionary, buckets: Dictionary = {}) -> Dictionary:
	for e: RoadGraph.RoadEdge in _tunnels(edges):
		var pl := e.polyline
		var normals := RoadGeometry.miter_normals(pl)
		var hw := e.width_m * 0.5
		var inner := hw + WALL_IN_M
		var outer := hw + HOLE_HALF_M
		var roof := hw + ROOF_HALF_M
		var last := pl.size() - 2
		for i in range(pl.size() - 1):
			var chunk := RoadGeometry.chunk_of_segment(pl[i], pl[i + 1])
			if not buckets.has(chunk):
				buckets[chunk] = RoadMeshBuilder.ChunkTriangles.new()
			var out: RoadMeshBuilder.ChunkTriangles = buckets[chunk]
			var cut := is_cut(e, i)
			var arch := is_arched(e, i)
			var p0 := pl[i]
			var p1 := pl[i + 1]
			var top0 := e.top[i]
			var top1 := e.top[i + 1]
			var c0 := ceiling(p0.y, top0)
			var c1 := ceiling(p1.y, top1)
			var n0 := Vector3(normals[i].x, 0.0, normals[i].y)
			var n1 := Vector3(normals[i + 1].x, 0.0, normals[i + 1].y)
			var f0 := p0 + Vector3.DOWN * FLOOR_DROP_M
			var f1 := p1 + Vector3.DOWN * FLOOR_DROP_M
			var floor_half := outer if cut else inner
			UnderpassBuilder._both(out, f0 + n0 * floor_half, f0 - n0 * floor_half, f1 + n1 * floor_half, f1 - n1 * floor_half, UnderpassBuilder.FLOOR_COLOR)
			for side: float in [-1.0, 1.0]:
				var w0 := f0 + n0 * inner * side
				var w1 := f1 + n1 * inner * side
				# The inner face stops where the ceiling starts (the arch's spring); over a cut it
				# stands to the cover, and so does the outer face.
				var h0 := p0.y + SPRING_M if arch else (top0 if cut else c0)
				var h1 := p1.y + SPRING_M if arch else (top1 if cut else c1)
				UnderpassBuilder._both(out, w0, w1, Vector3(w0.x, h0, w0.z), Vector3(w1.x, h1, w1.z), UnderpassBuilder.WALL_COLOR)
				if cut:
					var o0 := f0 + n0 * outer * side
					var o1 := f1 + n1 * outer * side
					UnderpassBuilder._both(out, o0, o1, Vector3(o0.x, top0, o0.z), Vector3(o1.x, top1, o1.z), UnderpassBuilder.WALL_COLOR)
			var s0 := opening(p0, n0, inner, c0, arch)
			var s1 := opening(p1, n1, inner, c1, arch)
			# The ceiling: the opening outline's top run, from one spring (or wall top) to the other.
			for k in range(1, s0.size() - 2):
				UnderpassBuilder._both(out, s0[k], s0[k + 1], s1[k], s1[k + 1], UnderpassBuilder.CEILING_COLOR)
			if arch:
				# Where the next or previous segment has a flat ceiling, fill between the arch and it.
				if i > 0 and not is_arched(e, i - 1):
					_fill_over(out, s0, c0, UnderpassBuilder.CEILING_COLOR)
				if i < last and not is_arched(e, i + 1):
					_fill_over(out, s1, c1, UnderpassBuilder.CEILING_COLOR)
			if cut:
				var r0l := Vector3(p0.x + n0.x * roof, top0, p0.z + n0.z * roof)
				var r0r := Vector3(p0.x - n0.x * roof, top0, p0.z - n0.z * roof)
				var r1l := Vector3(p1.x + n1.x * roof, top1, p1.z + n1.z * roof)
				var r1r := Vector3(p1.x - n1.x * roof, top1, p1.z - n1.z * roof)
				out.add_quad(r0r, r0l, r1r, r1l, UnderpassBuilder.ROOF_TOP_COLOR)
				# A headwall where the cut ends: at a portal, or where the passage goes under the ground.
				if i == 0 or not is_cut(e, i - 1):
					_headwall(out, f0, n0, inner, outer, top0, s0, PORTAL_COLOR if i == 0 else UnderpassBuilder.WALL_COLOR)
				if i == last or not is_cut(e, i + 1):
					_headwall(out, f1, n1, inner, outer, top1, s1, PORTAL_COLOR if i == last else UnderpassBuilder.WALL_COLOR)
				if i == 0:
					var away0 := Vector3(p0.x - p1.x, 0.0, p0.z - p1.z).normalized()
					_portal(out, p0, n0, away0, inner, outer, top0, c0, arch)
				if i == last:
					var away1 := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()
					_portal(out, p1, n1, away1, inner, outer, top1, c1, arch)
	return buckets


## chunk -> RoadMeshBuilder.ChunkTriangles: lit panels along the ceiling of every tunnel road
## edge, one every LIGHT_EVERY_M, each wholly inside the edge and tilted with the ceiling
## (no collision; drawn with the garage lights' material).
static func lights_by_chunk(edges: Dictionary, out: Dictionary = {}) -> Dictionary:
	for e: RoadGraph.RoadEdge in _tunnels(edges):
		var total := 0.0
		for i in range(e.polyline.size() - 1):
			total += _flat(e.polyline[i + 1] - e.polyline[i]).length()
		var half := LIGHT_LEN_M * 0.5
		var d := LIGHT_EVERY_M * 0.5
		while d + half <= total:
			var a := _under_ceiling(e, d - half)
			var b := _under_ceiling(e, d + half)
			var across := _flat(b - a).normalized().cross(Vector3.UP) * LIGHT_HALF_W
			var chunk := RoadGeometry.chunk_of(a.lerp(b, 0.5))
			if not out.has(chunk):
				out[chunk] = RoadMeshBuilder.ChunkTriangles.new()
			UnderpassBuilder._both(out[chunk], a - across, a + across, b - across, b + across, Color.WHITE)
			d += LIGHT_EVERY_M
	return out


## The point over the road's centre `dist` metres along tunnel edge `e` (measured flat),
## LIGHT_DROP_M under its ceiling.
static func _under_ceiling(e: RoadGraph.RoadEdge, dist: float) -> Vector3:
	var pl := e.polyline
	var along := 0.0
	for i in range(pl.size() - 1):
		var seg := _flat(pl[i + 1] - pl[i]).length()
		if dist <= along + seg or i == pl.size() - 2:
			var t := clampf((dist - along) / maxf(seg, 0.001), 0.0, 1.0)
			var at := pl[i].lerp(pl[i + 1], t)
			at.y = lerpf(ceiling(pl[i].y, e.top[i]), ceiling(pl[i + 1].y, e.top[i + 1]), t) - LIGHT_DROP_M
			return at
		along += seg
	return pl[pl.size() - 1]


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## Whether segment `i` of tunnel edge `e` has full headroom over both ends, so its ceiling is
## arched.
static func is_arched(e: RoadGraph.RoadEdge, i: int) -> bool:
	return e.top[i] - e.polyline[i].y >= HEADROOM_M - 0.001 and e.top[i + 1] - e.polyline[i + 1].y >= HEADROOM_M - 0.001


## The passage's inside outline across road point `p`, from the left wall's foot over the
## ceiling to the right wall's foot: walls `half` out to SPRING_M and an arch to the crown
## at `c` (arched), or walls straight up to the flat ceiling at `c`.
static func opening(p: Vector3, n: Vector3, half: float, c: float, arched: bool) -> PackedVector3Array:
	var foot := p.y - FLOOR_DROP_M
	var out := PackedVector3Array()
	out.append(Vector3(p.x + n.x * half, foot, p.z + n.z * half))
	if not arched:
		out.append(Vector3(p.x + n.x * half, c, p.z + n.z * half))
		out.append(Vector3(p.x - n.x * half, c, p.z - n.z * half))
	else:
		var spring := p.y + SPRING_M
		for k in range(ARCH_STEPS + 1):
			var a := PI * float(k) / float(ARCH_STEPS)
			var s := cos(a) * half
			out.append(Vector3(p.x + n.x * s, spring + (c - spring) * sin(a), p.z + n.z * s))
	out.append(Vector3(p.x - n.x * half, foot, p.z - n.z * half))
	return out


## Whether segment `i` of tunnel edge `e` is cut open (no flags: every segment, as the
## first exports of this change had).
static func is_cut(e: RoadGraph.RoadEdge, i: int) -> bool:
	return e.cut.size() != e.polyline.size() - 1 or e.cut[i]


## The ceiling underside over a road bed at `road_y` under cover `top`: HEADROOM_M up, or the
## cover itself where that is lower.
static func ceiling(road_y: float, top: float) -> float:
	return minf(top, road_y + HEADROOM_M)


## chunk -> [{"a", "b", "half"}]: strips the terrain mesh leaves out over the cut segments of
## tunnel roads, added to `out`.
static func holes_by_chunk(edges: Dictionary, out: Dictionary = {}) -> Dictionary:
	for e: RoadGraph.RoadEdge in _tunnels(edges):
		var half := e.width_m * 0.5 + HOLE_HALF_M
		for i in range(e.polyline.size() - 1):
			if not is_cut(e, i):
				continue
			var a := e.polyline[i]
			var b := e.polyline[i + 1]
			# Cut stretches overlap where they meet: strips ending at the same point still left a
			# sliver of ground under a millimetre wide between them, and it stopped a car dead.
			var along := Vector2(b.x - a.x, b.z - a.z).normalized() * HOLE_OVERLAP_M
			var before := along if i > 0 and is_cut(e, i - 1) else Vector2.ZERO
			var after := along if i + 2 < e.polyline.size() and is_cut(e, i + 1) else Vector2.ZERO
			_add_hole(out, Vector2(a.x, a.z) - before, Vector2(b.x, b.z) + after, half)
			# A bend inside the cut: the two strips leave the outside corner, so a strip along the
			# bend's bisector, as wide as the mitered passage, covers it.
			if i + 2 < e.polyline.size() and is_cut(e, i + 1):
				var d0 := Vector2(b.x - a.x, b.z - a.z).normalized()
				var c := e.polyline[i + 2]
				var d1 := Vector2(c.x - b.x, c.z - b.z).normalized()
				var bisector := d0 + d1
				if d0.dot(d1) < BEND_DOT and bisector.length() > 0.01:
					bisector = bisector.normalized()
					var reach := minf(half / maxf(bisector.dot(d0), 0.01), half * MAX_MITER)
					var v := Vector2(b.x, b.z)
					# The strip runs across the bisector's normal: `half` is its width along the road.
					_add_hole(out, v - bisector * half, v + bisector * half, reach)
	return out


## Adds a near-only hole strip a-b, `half` either side, clipped exactly, to every chunk it touches.
static func _add_hole(out: Dictionary, a: Vector2, b: Vector2, half: float) -> void:
	# Clipped to the strip exactly: a whole-cell hole took every 4 m cell whose centre was inside,
	# up to half a cell past the strip's ends, where nothing covers the gap (past a portal, past
	# the end of a cut stretch), and a player fell through.
	var hole := {"a": a, "b": b, "half": half, "near_only": true, "clip": true}
	var lo := RoadGeometry.chunk_of(Vector3(minf(a.x, b.x) - half, 0.0, minf(a.y, b.y) - half))
	var hi := RoadGeometry.chunk_of(Vector3(maxf(a.x, b.x) + half, 0.0, maxf(a.y, b.y) + half))
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var key := Vector2i(cx, cz)
			if not out.has(key):
				out[key] = []
			(out[key] as Array).append(hole)


## The edges built as passages: the tunnel profile with a top per point (sorted by id, so the
## same pack always gives the same meshes).
static func _tunnels(edges: Dictionary) -> Array[RoadGraph.RoadEdge]:
	var out: Array[RoadGraph.RoadEdge] = []
	var ids: Array = edges.keys()
	ids.sort()
	for id: String in ids:
		var e: RoadGraph.RoadEdge = edges[id]
		if e.profile == "tunnel" and e.polyline.size() >= 2 and e.top.size() == e.polyline.size():
			out.append(e)
	return out


## Where a cut ends: the wall ends from the inner to the outer face, and the wall across the
## passage from the opening's top (`outline`) up to the cover.
static func _headwall(out: RoadMeshBuilder.ChunkTriangles, f: Vector3, n: Vector3, inner: float, outer: float, top: float, outline: PackedVector3Array, color: Color) -> void:
	for side: float in [-1.0, 1.0]:
		var e0 := f + n * inner * side
		var e1 := f + n * outer * side
		UnderpassBuilder._both(out, e0, e1, Vector3(e0.x, top, e0.z), Vector3(e1.x, top, e1.z), color)
	_fill_over(out, outline, top, color)


## Fills from the top run of an opening outline (its ceiling) up to height `to_y`.
static func _fill_over(out: RoadMeshBuilder.ChunkTriangles, outline: PackedVector3Array, to_y: float, color: Color) -> void:
	for k in range(1, outline.size() - 2):
		var a := outline[k]
		var b := outline[k + 1]
		if a.y >= to_y - 0.001 and b.y >= to_y - 0.001:
			continue
		UnderpassBuilder._both(out, a, b, Vector3(a.x, to_y, a.z), Vector3(b.x, to_y, b.z), color)


## A portal's facade at road point `p` (`away` points out of the tunnel): a trim ring standing
## TRIM_PROUD out around the opening, and a wing wall each side flaring out from the outer
## face and stepping down from just over the trim (WING_CAP_M) to WING_END_H over the road.
static func _portal(out: RoadMeshBuilder.ChunkTriangles, p: Vector3, n: Vector3, away: Vector3, inner: float, outer: float, top: float, c: float, arched: bool) -> void:
	var ring_c := minf(c + TRIM_W, top)
	var hole := opening(p, n, inner, c, arched)
	var rim := opening(p, n, inner + TRIM_W, ring_c, arched)
	var proud := away * TRIM_PROUD
	for k in range(hole.size() - 1):
		# The ring's face, its soffit (round the opening) and its outer edge.
		UnderpassBuilder._both(out, hole[k] + proud, hole[k + 1] + proud, rim[k] + proud, rim[k + 1] + proud, TRIM_COLOR)
		UnderpassBuilder._both(out, hole[k], hole[k + 1], hole[k] + proud, hole[k + 1] + proud, TRIM_COLOR)
		UnderpassBuilder._both(out, rim[k], rim[k + 1], rim[k] + proud, rim[k + 1] + proud, TRIM_COLOR)
	var flare := deg_to_rad(WING_FLARE_DEG)
	var wing_top := minf(top, ring_c + WING_CAP_M)
	for side: float in [-1.0, 1.0]:
		var base := p + n * outer * side
		var reach := (away * cos(flare) + n * side * sin(flare)) * WING_M
		var end := base + reach
		var foot := p.y - WING_FOOT_M
		UnderpassBuilder._both(out, Vector3(base.x, foot, base.z), Vector3(end.x, foot, end.z), Vector3(base.x, wing_top, base.z), Vector3(end.x, p.y + WING_END_H, end.z), PORTAL_COLOR)
