class_name TerrainBuilder
extends RefCounted
## Decodes per-chunk heightmap PNGs (see terrain.json in a map pack) and builds
## grid meshes at three LODs. Row 0 of the image is the north edge (min z).

const LOD_STEPS := [1, 2, 4]  # sample stride per LOD
const TERRAIN_COLOR := Color(0.30, 0.36, 0.26)


## One chunk's decoded heights.
class ChunkHeights:
	extends RefCounted
	var cx: int
	var cz: int
	var samples: int
	var resolution_m: float
	var heights := PackedFloat32Array()  # row-major, samples x samples

	func height_at(row: int, col: int) -> float:
		return heights[row * samples + col]

	## Bilinear height at a local position; clamps to the chunk.
	func sample(x: float, z: float) -> float:
		var fx := clampf((x - cx * (samples - 1) * resolution_m) / resolution_m, 0.0, samples - 1.001)
		var fz := clampf((z - cz * (samples - 1) * resolution_m) / resolution_m, 0.0, samples - 1.001)
		var c0 := int(fx)
		var r0 := int(fz)
		var tx := fx - c0
		var tz := fz - r0
		var top := lerpf(height_at(r0, c0), height_at(r0, c0 + 1), tx)
		var bottom := lerpf(height_at(r0 + 1, c0), height_at(r0 + 1, c0 + 1), tx)
		return lerpf(top, bottom, tz)

	## Height on the LOD0 collision plane in the given cell, including its edges.
	func cell_surface_height(cell: Vector2i, offset: Vector2) -> float:
		return TerrainBuilder._quad_surface_height(offset / resolution_m,
			height_at(cell.y, cell.x), height_at(cell.y, cell.x + 1),
			height_at(cell.y + 1, cell.x), height_at(cell.y + 1, cell.x + 1))


## Reads terrain.json from a pack folder. Returns {} on failure.
static func load_index(pack_dir: String) -> Dictionary:
	var path := pack_dir.path_join("terrain.json")
	if not FileAccess.file_exists(path):
		push_error("TerrainBuilder: missing %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


## Decodes one chunk entry from the index.
static func load_chunk(pack_dir: String, index: Dictionary, entry: Dictionary) -> ChunkHeights:
	var img := Image.new()
	# A chunk of a neighbouring district played with this one names its own folder.
	var bytes := FileAccess.get_file_as_bytes(str(entry.get("dir", pack_dir)).path_join(entry["file"]))
	if img.load_png_from_buffer(bytes) != OK:
		push_error("TerrainBuilder: bad PNG %s" % entry["file"])
		return null
	var ch := ChunkHeights.new()
	ch.cx = int(entry["cx"])
	ch.cz = int(entry["cz"])
	ch.samples = int(index["samples_per_chunk"])
	ch.resolution_m = float(index["resolution_m"])
	var min_y := float(entry["min_y"])
	var max_y := float(entry["max_y"])
	ch.heights.resize(ch.samples * ch.samples)
	for r in range(ch.samples):
		for c in range(ch.samples):
			var px := img.get_pixel(c, r)
			var q := float(px.r8 * 256 + px.g8)
			ch.heights[r * ch.samples + c] = q / 65535.0 * (max_y - min_y) + min_y
	return ch


## Lower only high ground, keeping shared height samples identical across chunk edges.
static func apply_aprons(ch: ChunkHeights, aprons: Array) -> void:
	if aprons.is_empty():
		return
	var raw := ch.heights.duplicate()
	var origin := Vector2(ch.cx, ch.cz) * (ch.samples - 1) * ch.resolution_m
	var last := Vector2i.ONE * (ch.samples - 1)
	for apron: Dictionary in aprons:
		var start: Vector3 = apron["start"]
		var a := Vector2(start.x, start.z)
		var along: Vector2 = apron["along"]
		var b := a + along * float(apron["length"])
		var half: float = apron["half"]
		var flat: float = apron["flat"]
		var blend: float = apron["blend"]
		var reach := half + flat + blend
		var bounds := Rect2(a, Vector2.ZERO).expand(b).grow(reach)
		var low := Vector2i(((bounds.position - origin) / ch.resolution_m).floor()).max(Vector2i.ZERO)
		var high := Vector2i(((bounds.end - origin) / ch.resolution_m).ceil()).min(last)
		for row in range(low.y, high.y + 1):
			for col in range(low.x, high.x + 1):
				var offset := origin + Vector2(col, row) * ch.resolution_m - a
				var u := offset.dot(along)
				var beyond := u - clampf(u, 0.0, float(apron["length"]))
				var across := maxf(absf(along.cross(offset)) - half, 0.0)
				var distance := Vector2(beyond, across).length()
				var weight := 1.0 - smoothstep(flat, flat + blend, distance)
				var i := row * ch.samples + col
				ch.heights[i] = minf(ch.heights[i], lerpf(raw[i], minf(raw[i], start.y), weight))


## Builds the grid mesh for a chunk at the given LOD (0, 1, 2). `holes` are strips to leave
## out (tunnel passages): [{"a": Vector2, "b": Vector2, "half": float}] in xz; a quad is
## skipped when its centre lies in the rectangle `half` either side of the segment a-b
## (not beyond its ends: the approach cuttings keep their ground). A hole with `"clip": true`
## (garage ramps) is cut exactly instead: a quad it touches keeps the part outside the strip,
## so the cut stops at the strip's edge, under the ramp's coping, at every LOD.
## A hole with `"near_only": true` (road tunnel cuts) is left out at LOD0 only: the passage
## that covers it is drawn up close, and the far LODs keep the ground (the cut's floor).
## `slabs` lower ground under surface walks to their built height. `paved` is how paved each
## ground height is (CityGround.for_chunk), carried in the vertex colour for the shader: red 0 on
## the banks beside walks, green 0 on city ground.
static func build_mesh(ch: ChunkHeights, lod: int, holes: Array = [], slabs: Array[SidewalkGround.Slab] = [], paved := PackedFloat32Array()) -> ArrayMesh:
	var step: int = LOD_STEPS[lod]
	if lod > 0:
		holes = holes.filter(func(h: Dictionary) -> bool: return not h.get("near_only", false))
	var n := (ch.samples - 1) / step + 1
	var x0 := ch.cx * (ch.samples - 1) * ch.resolution_m
	var z0 := ch.cz * (ch.samples - 1) * ch.resolution_m
	var cell_m := step * ch.resolution_m
	var chunk_m := (ch.samples - 1) * ch.resolution_m
	var plain := whole_cell_holes(holes)
	var clips := terrain_cut_rects(holes)
	var walk_cells := SidewalkGround.by_cell(ch, step, slabs)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(n * n)
	uvs.resize(n * n)
	for r in range(n):
		for c in range(n):
			var row := r * step
			var col := c * step
			verts[r * n + c] = Vector3(x0 + col * ch.resolution_m, ch.height_at(row, col), z0 + row * ch.resolution_m)
			uvs[r * n + c] = Vector2(float(c) / (n - 1), float(r) / (n - 1))
	var indices := PackedInt32Array()
	indices.resize((n - 1) * (n - 1) * 6)
	var k := 0
	var extra: Array = []
	var bank := PackedVector3Array()
	for r in range(n - 1):
		for c in range(n - 1):
			var i0 := r * n + c
			var i1 := i0 + 1
			var i2 := i0 + n
			var i3 := i2 + 1
			if not plain.is_empty() and in_hole_strip((verts[i0] + verts[i3]) * 0.5, plain):
				continue
			var walks: Array = walk_cells.get(Vector2i(c, r), [])
			if not clips.is_empty() or not walks.is_empty():
				var cell := Rect2(verts[i0].x, verts[i0].z, cell_m, cell_m)
				var cutters := cell_cutters(cell, clips)
				if not walks.is_empty():
					var cut := _grade_cell(cell, cutters, walks, [verts[i0], verts[i1], verts[i2], verts[i3]], extra, n * n, bank)
					indices.resize(indices.size() + cut.size())
					for idx in cut:
						indices[k] = idx
						k += 1
					continue
				if not cutters.is_empty():
					var cut := _cut_cell(cell, cutters, [verts[i0], verts[i1], verts[i2], verts[i3]], [i0, i1, i2, i3], extra, n * n)
					indices.resize(indices.size() + cut.size())
					for idx in cut:
						indices[k] = idx
						k += 1
					continue
			# Godot front faces are clockwise seen from outside (here: from above, +y).
			indices[k] = i0
			indices[k + 1] = i1
			indices[k + 2] = i2
			indices[k + 3] = i1
			indices[k + 4] = i3
			indices[k + 5] = i2
			k += 6
	indices.resize(k)
	for p: Vector3 in extra:  # vertices on the cut edges
		verts.append(p)
		uvs.append(Vector2(p.x - x0, p.z - z0) / chunk_m)
	var colors := PackedColorArray()
	if not bank.is_empty() or not paved.is_empty():
		colors.resize(verts.size())
		colors.fill(Color.WHITE)
		if not paved.is_empty():
			for i in range(verts.size()):
				colors[i].g = 1.0 - CityGround.sample(ch, paved, verts[i].x, verts[i].z)
		for p in bank:
			indices.append(verts.size())
			verts.append(p)
			uvs.append(Vector2(p.x - x0, p.z - z0) / chunk_m)
			colors.append(Color.BLACK)
	var normals := _normals(verts, indices)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The rectangle a hole strip covers in xz: `half` either side of a-b, from a to b.
static func strip_rect(h: Dictionary) -> PackedVector2Array:
	var a: Vector2 = h["a"]
	var b: Vector2 = h["b"]
	if a.distance_squared_to(b) == 0.0:
		return PackedVector2Array()
	var d := (b - a).normalized()
	var side := Vector2(-d.y, d.x) * float(h["half"])
	return PackedVector2Array([a - side, b - side, b + side, a + side])


## The interval of an edge inside a ramp strip, as fractions of the edge.
static func strip_edge_span(a: Vector2, b: Vector2, start: Vector2, along: Vector2, half: float, from_m: float, to_m: float) -> Vector2:
	var side := Vector2(-along.y, along.x)
	var low := 0.0
	var high := 1.0
	var edge := b - a
	for axis: Vector2 in [along, side]:
		var left := from_m if axis == along else -half
		var right := to_m if axis == along else half
		var offset := (a - start).dot(axis)
		var span := edge.dot(axis)
		if is_zero_approx(span):
			if offset < left or offset > right:
				return Vector2(1, 0)
			continue
		var u := (left - offset) / span
		var v := (right - offset) / span
		low = maxf(low, minf(u, v))
		high = minf(high, maxf(u, v))
	return Vector2(low, high)


static func _bounds(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


## The exact cut rectangles and their bounds, shared by terrain and terrain decals.
static func terrain_cut_rects(holes: Array) -> Array[Dictionary]:
	var clips: Array[Dictionary] = []
	for hole: Dictionary in holes:
		if hole.get("clip", false):
			var rect := strip_rect(hole)
			if not rect.is_empty():
				clips.append({"rect": rect, "box": _bounds(rect)})
	return clips


## Terrain holes that omit whole cells based on their centres.
static func whole_cell_holes(holes: Array) -> Array:
	return holes.filter(func(hole: Dictionary) -> bool: return not hole.get("clip", false))


## Restrict the cut rectangles to ones that touch the cell.
static func cell_cutters(cell: Rect2, clips: Array[Dictionary]) -> Array[PackedVector2Array]:
	var cutters: Array[PackedVector2Array] = []
	for clip in clips:
		if (clip["box"] as Rect2).intersects(cell):
			cutters.append(clip["rect"])
	return cutters


## The triangles of a terrain cell in xz, split on the grid diagonal and cut into convex fans.
static func cell_triangles(cell: Rect2, cutters: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var p0 := cell.position
	var p1 := p0 + Vector2(cell.size.x, 0.0)
	var p2 := p0 + Vector2(0.0, cell.size.y)
	var p3 := p0 + cell.size
	var halves: Array[PackedVector2Array] = [PackedVector2Array([p0, p1, p2]), PackedVector2Array([p1, p3, p2])]
	if cutters.is_empty():
		return halves
	var out: Array[PackedVector2Array] = []
	for half in halves:
		var pieces: Array[PackedVector2Array] = [half]
		for rect: PackedVector2Array in cutters:
			var next: Array[PackedVector2Array] = []
			for piece in pieces:
				next.append_array(subtract_convex(piece, rect))
			pieces = next
		for piece in pieces:
			for t in range(1, piece.size() - 1):
				var a := piece[0]
				var b := piece[t]
				var c := piece[t + 1]
				var cross := (b - a).cross(c - a)
				if absf(cross) < 1e-6:
					continue
				if cross > 0.0:
					out.append(PackedVector2Array([a, b, c]))
				else:
					out.append(PackedVector2Array([a, c, b]))
	return out


static func _cut_cell(cell: Rect2, cutters: Array[PackedVector2Array], corners: Array, corner_idx: Array, extra: Array, base: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	# Share cut vertices within a cell for normals and to avoid duplicating their positions.
	var ids: Dictionary[Vector2, int] = {}
	for tri in cell_triangles(cell, cutters):
		for q in tri:
			if not ids.has(q):
				ids[q] = _vertex_for(q, cell, corners[0], corners[1], corners[2], corners[3], corner_idx, extra, base)
			out.append(ids[q])
	return out


static func _grade_cell(cell: Rect2, cutters: Array[PackedVector2Array], slabs: Array, corners: Array, extra: Array, base: int, bank: PackedVector3Array) -> PackedInt32Array:
	var faces: Array[PackedVector3Array] = []
	for tri in cell_triangles(cell, cutters):
		var face := PackedVector3Array()
		for q in tri:
			var local := q - cell.position
			var y := _quad_surface_height(local / cell.size, corners[0].y, corners[1].y, corners[2].y, corners[3].y)
			face.append(Vector3(local.x, y, local.y))
		faces.append(face)
	var graded := SidewalkGround.grade(faces, slabs, cell.position)
	var out := PackedInt32Array()
	var surface := PackedVector3Array()
	var offset := Vector3(cell.position.x, 0.0, cell.position.y)
	for face: PackedVector3Array in graded["ground"]:
		_append_fan(surface, face, offset)
	for face: PackedVector3Array in graded["walls"]:
		_append_fan(bank, face, offset)
	for p in surface:
		out.append(base + extra.size())
		extra.append(p)
	return out


static func _append_fan(out: PackedVector3Array, polygon: PackedVector3Array, offset: Vector3) -> void:
	var a := polygon[0]
	for i in range(1, polygon.size() - 1):
		var b := polygon[i]
		var c := polygon[i + 1]
		if (b - a).cross(c - a).length_squared() <= SidewalkGround.MIN_FACE_CROSS_SQUARED:
			continue
		out.append(a + offset)
		out.append(b + offset)
		out.append(c + offset)


static func _vertex_for(q: Vector2, cell: Rect2, c0: Vector3, c1: Vector3, c2: Vector3, c3: Vector3, corner_idx: Array, extra: Array, base: int) -> int:
	var u := (q.x - cell.position.x) / cell.size.x
	var v := (q.y - cell.position.y) / cell.size.y
	if u == 0.0 and v == 0.0:
		return corner_idx[0]
	if u == 1.0 and v == 0.0:
		return corner_idx[1]
	if u == 0.0 and v == 1.0:
		return corner_idx[2]
	if u == 1.0 and v == 1.0:
		return corner_idx[3]
	extra.append(Vector3(q.x, _quad_surface_height(Vector2(u, v), c0.y, c1.y, c2.y, c3.y), q.y))
	return base + extra.size() - 1


static func _quad_surface_height(uv: Vector2, nw: float, ne: float, sw: float, se: float) -> float:
	# The two terrain triangles meet at the NE-SW diagonal, u + v = 1.
	if uv.x + uv.y <= 1.0:
		return nw + (ne - nw) * uv.x + (sw - nw) * uv.y
	return se + (sw - se) * (1.0 - uv.x) + (ne - se) * (1.0 - uv.y)


## Cut one convex polygon from another, keeping a convex piece past each edge of the cut.
static func subtract_convex(poly: PackedVector2Array, cut: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var centre := Vector2.ZERO
	for p in cut:
		centre += p
	centre /= cut.size()
	var rest := poly
	for i in range(cut.size()):
		var a := cut[i]
		var e := cut[(i + 1) % cut.size()] - a
		var nrm := Vector2(-e.y, e.x)
		if nrm.dot(centre - a) > 0.0:
			nrm = -nrm  # outward
		var piece := _clip_half(rest, a, nrm)
		if piece.size() >= 3 and absf(_area(piece)) > 1e-4:
			out.append(piece)
		rest = _clip_half(rest, a, -nrm)
		if rest.size() < 3:
			break
	return out


## The part of convex `poly` where (p - a) . nrm >= 0 (Sutherland-Hodgman, one edge).
static func _clip_half(poly: PackedVector2Array, a: Vector2, nrm: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in range(n):
		var p := poly[i]
		var q := poly[(i + 1) % n]
		var dp := (p - a).dot(nrm)
		var dq := (q - a).dot(nrm)
		if dp >= 0.0:
			out.append(p)
		if (dp >= 0.0) != (dq >= 0.0):
			out.append(p.lerp(q, dp / (dp - dq)))
	return out


static func _area(poly: PackedVector2Array) -> float:
	# Use local edges so the area of a small cut fragment survives large map coordinates.
	var s := 0.0
	for i in range(1, poly.size() - 1):
		s += (poly[i] - poly[0]).cross(poly[i + 1] - poly[0])
	return s * 0.5


## True when the point lies in any of the supplied hole strips.
static func in_hole_strip(p: Vector3, holes: Array) -> bool:
	var q := Vector2(p.x, p.z)
	for h: Dictionary in holes:
		var a: Vector2 = h["a"]
		var b: Vector2 = h["b"]
		var ab := b - a
		var l2 := ab.length_squared()
		if l2 == 0.0:
			continue
		var t := (q - a).dot(ab) / l2
		if t < 0.0 or t > 1.0:
			continue
		if q.distance_to(a + ab * t) <= float(h["half"]):
			return true
	return false


static func _normals(verts: PackedVector3Array, indices: PackedInt32Array) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.ZERO)
	for t in range(0, indices.size(), 3):
		var a := verts[indices[t]]
		var b := verts[indices[t + 1]]
		var c := verts[indices[t + 2]]
		var n := (c - a).cross(b - a)  # clockwise front face -> outward normal
		normals[indices[t]] += n
		normals[indices[t + 1]] += n
		normals[indices[t + 2]] += n
	for i in range(normals.size()):
		normals[i] = normals[i].normalized() if normals[i].length_squared() > 0.0 else Vector3.UP
	return normals
