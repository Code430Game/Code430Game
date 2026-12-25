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

const HEADROOM_M := 4.8  # road to ceiling underside (osm_import.underpasses.ROAD_HEADROOM_M)
const FLOOR_DROP_M := 0.05  # the floor across the passage sits this far under the road ribbon
const WALL_IN_M := UnderpassBuilder.WALL_IN_M  # osm_import.underpasses.ROAD_WALL_IN_M
const HOLE_HALF_M := UnderpassBuilder.HOLE_HALF_M
const ROOF_HALF_M := UnderpassBuilder.ROOF_HALF_M
const BEND_DOT := 0.9998  # cos of about 1 degree: a sharper joint inside a cut gets a bend hole
const MAX_MITER := 2.0  # the bend hole reaches at most this many half-widths out (a miter cap)


## chunk -> RoadMeshBuilder.ChunkTriangles for every tunnel road edge, added to `buckets`.
static func build(edges: Dictionary, buckets: Dictionary = {}) -> Dictionary:
	for e: RoadGraph.RoadEdge in _tunnels(edges):
		var pl := e.polyline
		var normals := RoadGeometry.miter_normals(pl)
		var hw := e.width_m * 0.5
		var inner := hw + WALL_IN_M
		var outer := hw + HOLE_HALF_M
		var roof := hw + ROOF_HALF_M
		for i in range(pl.size() - 1):
			var chunk := RoadGeometry.chunk_of_segment(pl[i], pl[i + 1])
			if not buckets.has(chunk):
				buckets[chunk] = RoadMeshBuilder.ChunkTriangles.new()
			var out: RoadMeshBuilder.ChunkTriangles = buckets[chunk]
			var cut := is_cut(e, i)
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
				# Buried: the inner face stops at the ceiling. Cut: it and the outer face stand to the cover.
				UnderpassBuilder._both(out, w0, w1, Vector3(w0.x, top0 if cut else c0, w0.z), Vector3(w1.x, top1 if cut else c1, w1.z), UnderpassBuilder.WALL_COLOR)
				if cut:
					var o0 := f0 + n0 * outer * side
					var o1 := f1 + n1 * outer * side
					UnderpassBuilder._both(out, o0, o1, Vector3(o0.x, top0, o0.z), Vector3(o1.x, top1, o1.z), UnderpassBuilder.WALL_COLOR)
			var u0l := Vector3(p0.x + n0.x * inner, c0, p0.z + n0.z * inner)
			var u0r := Vector3(p0.x - n0.x * inner, c0, p0.z - n0.z * inner)
			var u1l := Vector3(p1.x + n1.x * inner, c1, p1.z + n1.z * inner)
			var u1r := Vector3(p1.x - n1.x * inner, c1, p1.z - n1.z * inner)
			UnderpassBuilder._both(out, u0r, u0l, u1r, u1l, UnderpassBuilder.CEILING_COLOR)
			if cut:
				var r0l := Vector3(p0.x + n0.x * roof, top0, p0.z + n0.z * roof)
				var r0r := Vector3(p0.x - n0.x * roof, top0, p0.z - n0.z * roof)
				var r1l := Vector3(p1.x + n1.x * roof, top1, p1.z + n1.z * roof)
				var r1r := Vector3(p1.x - n1.x * roof, top1, p1.z - n1.z * roof)
				out.add_quad(r0r, r0l, r1r, r1l, UnderpassBuilder.ROOF_TOP_COLOR)
				# A headwall where the cut ends: at a portal, or where the passage goes under the ground.
				if i == 0 or not is_cut(e, i - 1):
					_headwall(out, f0, n0, inner, outer, c0, top0)
				if i == pl.size() - 2 or not is_cut(e, i + 1):
					_headwall(out, f1, n1, inner, outer, c1, top1)
	return buckets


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
			_add_hole(out, Vector2(a.x, a.z), Vector2(b.x, b.z), half)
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


## Adds a near-only hole strip a-b, `half` either side, to every chunk it touches.
static func _add_hole(out: Dictionary, a: Vector2, b: Vector2, half: float) -> void:
	var hole := {"a": a, "b": b, "half": half, "near_only": true}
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
## passage from the ceiling up to the cover.
static func _headwall(out: RoadMeshBuilder.ChunkTriangles, f: Vector3, n: Vector3, inner: float, outer: float, c: float, top: float) -> void:
	for side: float in [-1.0, 1.0]:
		var e0 := f + n * inner * side
		var e1 := f + n * outer * side
		UnderpassBuilder._both(out, e0, e1, Vector3(e0.x, top, e0.z), Vector3(e1.x, top, e1.z), UnderpassBuilder.WALL_COLOR)
	if top > c:
		var l := f + n * inner
		var r := f - n * inner
		UnderpassBuilder._both(out, Vector3(l.x, c, l.z), Vector3(r.x, c, r.z), Vector3(l.x, top, l.z), Vector3(r.x, top, r.z), UnderpassBuilder.WALL_COLOR)
