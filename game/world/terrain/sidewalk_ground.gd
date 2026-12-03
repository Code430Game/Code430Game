class_name SidewalkGround
extends RefCounted
## Each sidewalk triangle defines a vertical prism. Split high terrain against
## that prism, lower the inside to the slab, and close the bank at its boundary.
## Later overlapping slabs can lower both the ground and the earlier bank faces.

const BED_CLEARANCE_M := 0.005
const EDGE_EPSILON_M := 0.0005
const MIN_FACE_CROSS_SQUARED := 1e-12


class Slab:
	extends RefCounted
	var points: PackedVector3Array
	var bounds: Rect2
	var min_y: float
	var bank_edges: int


## Collect slab footprints from this chunk and any ribbon that crosses into it.
static func collect(heights: TerrainBuilder.ChunkHeights, buckets: Dictionary, edge_masks: Dictionary) -> Array[Slab]:
	var out: Array[Slab] = []
	var coord := Vector2i(heights.cx, heights.cz)
	var size := (heights.samples - 1) * heights.resolution_m
	var bounds := Rect2(Vector2(coord) * size, Vector2.ONE * size)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := coord + Vector2i(dx, dz)
			var source: RoadMeshBuilder.ChunkTriangles = buckets.get(key)
			if source == null:
				continue
			var masks: Dictionary = edge_masks.get(key, {})
			for i in range(0, source.vertices.size(), 3):
				var mask: int = masks.get(i, SidewalkBuilder.FIRST_SIDE if i % 6 == 0 else SidewalkBuilder.SECOND_SIDE)
				if mask == 0:
					continue
				var a := source.vertices[i]
				var b := source.vertices[i + 1]
				var c := source.vertices[i + 2]
				var area := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(b.x, b.z)).expand(Vector2(c.x, c.z))
				if not bounds.intersects(area):
					continue
				var cross := Vector2(b.x - a.x, b.z - a.z).cross(Vector2(c.x - a.x, c.z - a.z))
				if absf(cross) <= EDGE_EPSILON_M * EDGE_EPSILON_M:
					continue
				var slab := Slab.new()
				slab.points = PackedVector3Array([a, b, c] if cross > 0.0 else [a, c, b])
				slab.bank_edges = mask if cross > 0.0 else ((mask & 1) << 2) | (mask & 2) | ((mask & 4) >> 2)
				slab.bounds = area
				slab.min_y = minf(a.y, minf(b.y, c.y)) - BED_CLEARANCE_M
				out.append(slab)
	return out


## Index slab footprints by terrain cell, dropping cells wholly below a slab.
static func by_cell(ch: TerrainBuilder.ChunkHeights, step: int, slabs: Array[Slab], lift: float = 0.0) -> Dictionary:
	var out := {}
	var cell_m := ch.resolution_m * step
	var last := (ch.samples - 1) / step - 1
	var origin := Vector2(ch.cx, ch.cz) * (ch.samples - 1) * ch.resolution_m
	for slab in slabs:
		var low := Vector2i(((slab.bounds.position - origin) / cell_m).floor()).max(Vector2i.ZERO)
		var high := Vector2i(((slab.bounds.end - origin) / cell_m).floor()).min(Vector2i(last, last))
		for row in range(low.y, high.y + 1):
			for col in range(low.x, high.x + 1):
				var r := row * step
				var c := col * step
				if maxf(maxf(ch.height_at(r, c), ch.height_at(r, c + step)),
						maxf(ch.height_at(r + step, c), ch.height_at(r + step, c + step))) + lift <= slab.min_y:
					continue
				var key := Vector2i(col, row)
				if not out.has(key):
					out[key] = []
				out[key].append(slab)
	return out


## Grade the terrain triangles in one cell, using cell-local coordinates for clipping.
static func grade(faces: Array[PackedVector3Array], slabs: Array, origin: Vector2) -> Dictionary:
	var ground := faces
	var walls: Array[PackedVector3Array] = []
	for slab: Slab in slabs:
		var planes := _planes(slab, origin)
		var floor_plane := planes[0]
		var next: Array[PackedVector3Array] = []
		var bank: Array[PackedVector3Array] = []
		for face in ground:
			var trimmed := _split(face, planes, next)
			if trimmed.size() >= 3:
				var bed := PackedVector3Array()
				for p in trimmed:
					bed.append(_floor_point(p, floor_plane))
				next.append(bed)
				_bank_faces(trimmed, bed, planes, slab.bank_edges, bank)
		for face in walls:
			_split(face, planes, bank)
		ground = next
		walls = bank
	return {"ground": ground, "walls": walls}


## Keep the parts of a terrain decal outside the volume above the sidewalk.
static func trim_surface(face: PackedVector3Array, slabs: Array, origin: Vector2) -> Array[PackedVector2Array]:
	var kept: Array[PackedVector3Array] = [face]
	for slab: Slab in slabs:
		var planes := _planes(slab, origin)
		var next: Array[PackedVector3Array] = []
		for piece in kept:
			_split(piece, planes, next)
		kept = next
	var out: Array[PackedVector2Array] = []
	for piece in kept:
		var plan := PackedVector2Array()
		for p in piece:
			plan.append(Vector2(p.x, p.z) + origin)
		out.append(plan)
	return out


static func _planes(slab: Slab, origin: Vector2) -> Array[Plane]:
	var offset := Vector3(origin.x, BED_CLEARANCE_M, origin.y)
	var footprint := PackedVector3Array()
	for p in slab.points:
		footprint.append(p - offset)
	var planes: Array[Plane] = [Plane(footprint[0], footprint[1], footprint[2])]
	for i in range(footprint.size()):
		var a := footprint[i]
		var edge := footprint[(i + 1) % footprint.size()] - a
		planes.append(Plane(Vector3(-edge.z, 0.0, edge.x).normalized(), a))
	return planes


static func _floor_point(p: Vector3, plane: Plane) -> Vector3:
	var y := (plane.d - p.x * plane.normal.x - p.z * plane.normal.z) / plane.normal.y
	return Vector3(p.x, y, p.z)


static func _bank_faces(top: PackedVector3Array, bottom: PackedVector3Array, planes: Array[Plane], edges: int, out: Array[PackedVector3Array]) -> void:
	for i in range(top.size()):
		var j := (i + 1) % top.size()
		for k in range(1, planes.size()):
			if not (edges & (1 << (k - 1))):
				continue
			var side := planes[k]
			if absf(side.distance_to(top[i])) <= EDGE_EPSILON_M and absf(side.distance_to(top[j])) <= EDGE_EPSILON_M:
				out.append(PackedVector3Array([bottom[i], top[i], top[j], bottom[j]]))
				break


# Return the piece within all the planes, and append everything outside to kept.
static func _split(face: PackedVector3Array, planes: Array[Plane], kept: Array[PackedVector3Array]) -> PackedVector3Array:
	for plane in planes:
		var inside := false
		for p in face:
			if plane.distance_to(p) > 0.0:
				inside = true
				break
		if not inside:
			kept.append(face)
			return PackedVector3Array()
	var source := face
	var pieces: Array[PackedVector3Array] = []
	for plane in planes:
		var inside := PackedVector3Array()
		var outside := PackedVector3Array()
		var previous := face[-1]
		var previous_d := plane.distance_to(previous)
		for p in face:
			var d := plane.distance_to(p)
			if (d > 0.0) != (previous_d > 0.0):
				var intersection := previous.lerp(p, previous_d / (previous_d - d))
				inside.append(intersection)
				outside.append(intersection)
			if d > 0.0:
				inside.append(p)
			else:
				outside.append(p)
			previous = p
			previous_d = d
		if inside.size() < 3:
			kept.append(source)
			return PackedVector3Array()
		if outside.size() >= 3:
			pieces.append(outside)
		face = inside
	if not _has_area(face):
		kept.append(source)
		return PackedVector3Array()
	kept.append_array(pieces)
	return face


static func _has_area(face: PackedVector3Array) -> bool:
	for i in range(1, face.size() - 1):
		if (face[i] - face[0]).cross(face[i + 1] - face[0]).length_squared() > MIN_FACE_CROSS_SQUARED:
			return true
	return false
