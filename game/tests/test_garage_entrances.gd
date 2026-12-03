extends GdUnitTestSuite
## Survey the ramps against the same triangles used to draw and collide with the world.

const PACKS: Array[String] = [
	"code430.ottawa-centretown", "code430.ottawa-glebe", "code430.ottawa-hintonburg",
]
const STEP_M := 1.0
const PORTAL_PROBE_M := 0.4
const CLEARANCE_M := 2.5
const MAX_BANK_M := 1.5
const LAST_STRETCH_M := 3.0
const ROAD_LIP_M := 0.05
const HALF_WIDTH := GarageBuilder.RAMP_WIDTH_M * 0.5
const OUTSIDE_WALL := HALF_WIDTH + GarageBuilder.WALL_M
const BANK_OFFSET := OUTSIDE_WALL + GarageBuilder.COPING_M + 2.0
const FACE_CELL_M := 8.0

# Each exception is tied to the OSM entrance and the specific footprint it still hits.
const LEGACY_BLOCKERS: Dictionary[int, String] = {
	2800146809: "w68588621.0",
	2801270233: "w55439779.0",
	6377211383: "w649306156.0",
	6685769694: "w229833075.0",
	6871581916: "w264390046.0",
	6960505495: "w262867474.0",
	14141327480: "w714799364.0",
	14141327491: "w264404032.0",
	14141327492: "w264404032.0",
	14209760351: "w264408165.0",
}
const ROUTED_BLOCKERS: Dictionary[int, String] = {
	6377211383: "w649306156.0",
	6685769694: "w229833075.0",
	6871581916: "w264390046.0",
}

class Faces:
	var cells: Dictionary = {}

	func add(vertices: PackedVector3Array, colours: PackedColorArray = [], colour: Color = Color.TRANSPARENT) -> void:
		for i in range(0, vertices.size(), 3):
			if not colours.is_empty() and colours[i] != colour:
				continue
			var a := vertices[i]
			var b := vertices[i + 1]
			var c := vertices[i + 2]
			var low := a.min(b).min(c)
			var high := a.max(b).max(c)
			var triangle := PackedVector3Array([a, b, c])
			for x in range(floori(low.x / FACE_CELL_M), floori(high.x / FACE_CELL_M) + 1):
				for z in range(floori(low.z / FACE_CELL_M), floori(high.z / FACE_CELL_M) + 1):
					var key := Vector2i(x, z)
					if not cells.has(key):
						cells[key] = []
					(cells[key] as Array).append(triangle)

	func above(p: Vector3) -> float:
		var key := Vector2i(floori(p.x / FACE_CELL_M), floori(p.z / FACE_CELL_M))
		var nearest := INF
		for triangle: PackedVector3Array in cells.get(key, []):
			var hit: Variant = Geometry3D.ray_intersects_triangle(p, Vector3.UP, triangle[0], triangle[1], triangle[2])
			if hit != null:
				nearest = minf(nearest, (hit as Vector3).y)
		return nearest

	func segment_hits(a: Vector3, b: Vector3) -> bool:
		var low := a.min(b)
		var high := a.max(b)
		for x in range(floori(low.x / FACE_CELL_M), floori(high.x / FACE_CELL_M) + 1):
			for z in range(floori(low.z / FACE_CELL_M), floori(high.z / FACE_CELL_M) + 1):
				for triangle: PackedVector3Array in cells.get(Vector2i(x, z), []):
					if Geometry3D.segment_intersects_triangle(a, b, triangle[0], triangle[1], triangle[2]) != null:
						return true
		return false


class Survey:
	var pack: MapPack
	var terrain := Faces.new()
	var pavement := Faces.new()
	var floors := Faces.new()
	var ceilings := Faces.new()
	var garage_walls := Faces.new()
	var buildings: Dictionary = {}
	var facade_walls := Faces.new()


## An oblique wall crossing follows the sloping ramp floor across the opening.
func test_perimeter_wall_closes_below_ramp() -> void:
	var garage := GarageBuilder.Garage.new()
	garage.tier = "garage"
	garage.floor_y = 10.0
	garage.ceiling_y = 12.9
	garage.outer = PackedVector2Array([Vector2(14, -8), Vector2(28, -8), Vector2(28, 8), Vector2(6, 8)])
	var ramp := GarageBuilder.Ramp.new()
	ramp.start = Vector3(0, 14, 0)
	ramp.end = Vector3(20, garage.floor_y, 0)
	ramp.dir = Vector2.RIGHT
	garage.ramps = [ramp]
	var built := GarageBuilder.build([garage])
	var walls := Faces.new()
	for mesh: RoadMeshBuilder.ChunkTriangles in built["structure"].values():
		walls.add(mesh.vertices, mesh.colors, GarageBuilder.WALL_COLOR)
	for z: float in [-2.5, 0.0, 2.5]:
		var crossing_x := 10.0 - z * 0.5
		var ramp_y := ramp.start.lerp(ramp.end, crossing_x / ramp.length()).y
		var crossing := Vector3(crossing_x, ramp_y, z)
		var reach := Vector3.RIGHT * 0.5
		var below := crossing - Vector3.UP * 0.2
		var above := crossing + Vector3.UP * 0.2
		assert_bool(walls.segment_hits(below + reach, below - reach)).is_true()
		assert_bool(walls.segment_hits(above - reach, above + reach)).is_false()


## The sightline in #203 ends at garage geometry before reaching the street.
func test_glebe_garage_blocks_the_reported_sightline() -> void:
	var pack := SharedPacks.get_pack("code430.ottawa-glebe")
	assert_object(pack).is_not_null()
	var walls := Faces.new()
	for mesh: RoadMeshBuilder.ChunkTriangles in pack.garage_chunks.values():
		walls.add(mesh.vertices, mesh.colors, GarageBuilder.WALL_COLOR)
	assert_bool(walls.segment_hits(Vector3(764.4, 64.25, 2368.7), Vector3(747.64, 66.0, 2357.02))).is_true()


## Check every Ottawa ramp at 1 m intervals, including its portal and landing.
func test_ottawa_entrances() -> void:
	var checked := {"a": 0, "b": 0, "c": 0, "d": 0}
	var failed := {"a": 0, "b": 0, "c": 0, "d": 0}
	var failures := PackedStringArray()
	for id in PACKS:
		var pack := SharedPacks.get_pack(id)
		assert_object(pack).override_failure_message(id).is_not_null()
		assert_int(pack.garages.size()).override_failure_message(id).is_greater(0)
		var survey := _survey(pack)
		for g in pack.garages:
			for i in range(g.ramps.size()):
				var ramp := g.ramps[i]
				var length := ramp.length()
				assert_float(length).override_failure_message("%s %s ramp %d has no length" % [id, g.id, i]).is_greater(0.0)
				if length <= 0.0:
					continue
				var checks := {"b": _portal_and_cut(survey, ramp, length)}
				if not ramp.buried:
					checks["a"] = _building_clearance(survey, ramp, length)
					checks["c"] = _side_slopes(survey, ramp, length)
				if g.tier == "garage":
					checks["d"] = _foot_seal(survey, g, ramp, length)
				var expected: Dictionary[int, String] = ROUTED_BLOCKERS if ramp.facade_explicit else LEGACY_BLOCKERS
				if checks.has("a") and (checks["a"] as Array).is_empty() and expected.has(ramp.osm_id):
					failures.append("remove resolved building conflict for entrance %d" % ramp.osm_id)
				for check: String in checks:
					checked[check] += 1
					var issue: Array = checks[check]
					if issue.is_empty():
						continue
					failed[check] += 1
					var p: Vector3 = issue[0]
					var key := "%s %s ramp %d %s" % [id.trim_prefix("code430.ottawa-"), g.id, i, check]
					var line := "%s at x %.2f, y %.2f, z %.2f (%s)" % [key, p.x, p.y, p.z, issue[1]]
					var known := _expected_reason(ramp, issue, expected.get(ramp.osm_id, "")) if check == "a" else ""
					var reference := " [OSM %d]" % ramp.osm_id
					if known.is_empty():
						print("GARAGE FAIL ", line, reference, _deck_views(survey, key))
						failures.append(line)
					else:
						print("GARAGE EXPECTED ", line, reference, " — ", known)
	for check: String in checked:
		print("GARAGE COUNT %s: %d passed / %d failed / %d checked" % [check, checked[check] - failed[check], failed[check], checked[check]])
	assert_int(failures.size()).override_failure_message("\n".join(failures)).is_equal(0)


static func _survey(pack: MapPack) -> Survey:
	var result := Survey.new()
	result.pack = pack
	var near := {}
	for g in pack.garages:
		for r in g.ramps:
			var pad := Vector3(BANK_OFFSET, 0.0, BANK_OFFSET)
			var low := RoadGeometry.chunk_of(r.start.min(r.end) - pad)
			var high := RoadGeometry.chunk_of(r.start.max(r.end) + pad)
			for x in range(low.x, high.x + 1):
				for z in range(low.y, high.y + 1):
					near[Vector2i(x, z)] = true
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		if not near.has(coord):
			continue
		var heights := pack.terrain_heights(entry)
		var holes: Array = pack.terrain_holes.get(coord, [])
		var parts := TerrainBuilder.build_mesh(heights, 0, holes)
		result.terrain.add(parts.get_faces())
		var lots := ParkingLotBuilder.build_chunk(pack.parking_chunks.get(coord, []), coord, heights, RoadGeometry.CHUNK_SIZE_M, pack.garage_entrances, holes)
		result.pavement.add((lots["surface"] as RoadMeshBuilder.ChunkTriangles).vertices)
	var roads := RoadMeshBuilder.build(pack.graph, pack.junctions)
	for coord: Vector2i in near:
		for buckets: Dictionary in [roads.roads, roads.junctions, pack.sidewalk_chunks]:
			if buckets.has(coord):
				result.pavement.add(GarageBuilder.clear_pavement(buckets[coord], pack.terrain_holes.get(coord, [])).vertices)
	for coord: Vector2i in near:
		if pack.building_chunks["lod0"].has(coord):
			result.facade_walls.add((pack.building_chunks["lod0"][coord] as RoadMeshBuilder.ChunkTriangles).vertices)
	for mesh: RoadMeshBuilder.ChunkTriangles in pack.garage_chunks.values():
		result.floors.add(mesh.vertices, mesh.colors, GarageBuilder.FLOOR_COLOR)
		result.ceilings.add(mesh.vertices, mesh.colors, GarageBuilder.CEILING_COLOR)
		result.garage_walls.add(mesh.vertices, mesh.colors, GarageBuilder.WALL_COLOR)
	for b in pack.buildings:
		if not b.rings.is_empty() and b.kind not in BuildingBuilder.CANOPY_KINDS:
			result.buildings[b] = GarageBuilder._bounds(b.rings[0])
	return result


static func _building_clearance(survey: Survey, r: GarageBuilder.Ramp, length: float) -> Array:
	var drop := r.start.y - r.end.y
	var span := minf(length, length * CLEARANCE_M / drop) if drop > 0.0 else length
	var strip := TerrainBuilder.strip_rect({"a": _xz(r.start), "b": _xz(r.start.lerp(r.end, span / length)), "half": OUTSIDE_WALL})
	var bounds := GarageBuilder._bounds(strip)
	for building: BuildingBuilder.Building in survey.buildings:
		if not bounds.intersects(survey.buildings[building]):
			continue
		if building.id == r.facade:
			var along := Vector3(r.dir.x, 0.0, r.dir.y)
			var end := r.start.lerp(r.end, span / length)
			for across: float in [0.0, -HALF_WIDTH + 0.05, HALF_WIDTH - 0.05]:
				for height: float in [0.5, 1.5, 2.45]:
					var offset := _side(r) * across + Vector3.UP * height
					if survey.facade_walls.segment_hits(r.start + offset - along * GarageBuilder.FACADE_REACH_M, end + offset):
						return [r.start + offset, "wall remains in the marked facade " + building.id]
			continue
		for m in range(ceili(span)):
			var a := r.start.lerp(r.end, m / length)
			var b := r.start.lerp(r.end, minf(m + STEP_M, span) / length)
			var sample := TerrainBuilder.strip_rect({"a": _xz(a), "b": _xz(b), "half": OUTSIDE_WALL})
			for overlap in Geometry2D.intersect_polygons(building.rings[0], sample):
				var point := GarageBuilder._bounds(overlap).get_center()
				if _inside_courtyard(building, overlap):
					continue
				var distance := INF
				for ring in building.rings:
					for i in range(ring.size()):
						var node := _xz(r.start)
						var wall := Geometry2D.get_closest_point_to_segment(node, ring[i], ring[(i + 1) % ring.size()])
						distance = minf(distance, node.distance_to(wall))
				return [Vector3(point.x, (a.y + b.y) * 0.5, point.y), "building " + building.id, building.id, distance]
	return []


static func _expected_reason(r: GarageBuilder.Ramp, issue: Array, building: String) -> String:
	if issue.size() != 4 or issue[2] != building or float(issue[3]) <= GarageBuilder.FACADE_REACH_M:
		return ""
	var reason := "legacy straight ramp" if not r.facade_explicit else "all permitted routes hit a building"
	if not r.facade.is_empty():
		reason = "a second building still blocks the ramp after opening " + r.facade
	return "%s, blocking facade %.2f m from the node" % [reason, issue[3]]


static func _inside_courtyard(building: BuildingBuilder.Building, overlap: PackedVector2Array) -> bool:
	for i in range(1, building.rings.size()):
		if Geometry2D.clip_polygons(overlap, building.rings[i]).is_empty():
			return true
	return false


static func _portal_and_cut(survey: Survey, r: GarageBuilder.Ramp, length: float) -> Array:
	var drop := r.start.y - r.end.y
	if drop / length < 0.149:
		return [r.start, "first 2 m fall only %.2f m" % (2.0 * drop / length)]
	var side := _side(r)
	var distances := PackedFloat32Array([PORTAL_PROBE_M])
	for m in range(ceili(length)):
		if m > 0 and m * STEP_M < length - ROAD_LIP_M:
			distances.append(m * STEP_M)
	distances.append(length - ROAD_LIP_M)
	for m in distances:
		var centre := r.start.lerp(r.end, m / length)
		for across: float in [0.0, -HALF_WIDTH + 0.05, HALF_WIDTH - 0.05]:
			var p := centre + side * across
			var ray := p + Vector3.UP * ROAD_LIP_M
			var ground := survey.terrain.above(ray)
			var pavement := survey.pavement.above(ray)
			if r.buried and ground < p.y + CLEARANCE_M:
				return [p, "terrain intrudes into the underground ramp"]
			if not r.buried and (ground < INF or pavement < p.y + CLEARANCE_M):
				var surface := "terrain" if ground < INF else "pavement"
				return [p, "%s %.2f m above the ramp" % [surface, (ground if ground < INF else pavement) - p.y]]
			if m <= 2.0 and survey.floors.above(p - Vector3.UP * ROAD_LIP_M) > p.y + ROAD_LIP_M:
				return [p, "the first 2 m are missing the descending floor"]
	return []


static func _side_slopes(survey: Survey, r: GarageBuilder.Ramp, length: float) -> Array:
	var worst := MAX_BANK_M
	var issue: Array = []
	var side := _side(r)
	for m in range(ceili(length)):
		var centre := r.start.lerp(r.end, m * STEP_M / length)
		for sign_: float in [-1.0, 1.0]:
			var wall := survey.garage_walls.above(centre + side * (sign_ * (HALF_WIDTH + GarageBuilder.WALL_M * 0.5)))
			var bank := centre + side * (sign_ * BANK_OFFSET)
			var y := survey.terrain.above(bank - Vector3.UP * 30.0)
			if wall < INF and y < INF and y - wall > worst:
				worst = y - wall
				issue = [Vector3(bank.x, y, bank.z), "bank %.2f m above the wall" % worst]
	return issue


static func _foot_seal(survey: Survey, g: GarageBuilder.Garage, r: GarageBuilder.Ramp, length: float) -> Array:
	var side := _side(r)
	var along := Vector3(r.dir.x, 0.0, r.dir.y)
	var first := maxf(0.0, length - LAST_STRETCH_M)
	for m in range(ceili(length)):
		var p := r.start.lerp(r.end, (m + 0.5) * STEP_M / length)
		if Geometry2D.is_point_in_polygon(_xz(p), g.outer):
			first = minf(first, m + 0.5)
			break
	for across: float in [0.0, -HALF_WIDTH + 0.05, HALF_WIDTH - 0.05]:
		var offset := side * across
		var m := first
		while m < length:
			var p := r.start.lerp(r.end, m / length) + offset
			var head := p + Vector3.UP * 2.0
			if minf(survey.ceilings.above(head), survey.terrain.above(head)) == INF:
				return [p, "no ceiling or terrain above the ramp"]
			m += STEP_M
		var a := r.start.lerp(r.end, first / length) + offset + Vector3.UP
		var b := r.end + offset + Vector3.UP + along * 0.05
		if survey.garage_walls.segment_hits(a, b):
			return [a, "garage wall blocks the corridor at the foot"]
	return []


## The Deck coordinates are viewpoints. The survey reports the actual obstructed points.
static func _deck_views(survey: Survey, key: String) -> String:
	var views: Array[Vector2] = []
	match key:
		"glebe g2 ramp 0 a": views = [Vector2(750, 2357), Vector2(757, 2366)]
		"glebe g2 ramp 0 d": views = [Vector2(764, 2369)]
		"centretown g87 ramp 0 a": views = [Vector2(124, 105)]
		"centretown g19 ramp 0 c": views = [Vector2(64, -398)]
	var notes := PackedStringArray()
	for p in views:
		notes.append("x %.2f, y %.2f, z %.2f" % [p.x, survey.pack.ground_height(p.x, p.y), p.y])
	return " | Deck view (terrain height): " + " / ".join(notes) if not notes.is_empty() else ""


static func _side(r: GarageBuilder.Ramp) -> Vector3:
	return Vector3(-r.dir.y, 0.0, r.dir.x)


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


## Clipping a sidewalk across the ramp preserves the UVs and slab pattern outside the cut.
func test_sidewalk_cut_keeps_its_material_coordinates() -> void:
	var ramp := GarageBuilder.Ramp.new()
	ramp.start = Vector3(0, 10, 0)
	ramp.end = Vector3(10, 8, 0)
	ramp.dir = Vector2.RIGHT
	var a := Vector3(0.5, 10, 0)
	var b := Vector3(0.5, 10, 5)
	var c := Vector3(9, 10, 5)
	var slab := Vector2(2.0, 1.5)
	var sidewalk := RoadMeshBuilder.ChunkTriangles.new()
	sidewalk.add_triangle_uv(a, b, c, Color.WHITE, _xz(a), _xz(b), _xz(c), slab)
	var cut := GarageBuilder.clear_pavement(sidewalk, [{"ramp": ramp}])
	assert_int(cut.vertices.size()).is_equal(6)
	for i in range(cut.vertices.size()):
		assert_float(cut.vertices[i].z).is_greater_equal(OUTSIDE_WALL - 0.001)
		assert_bool(cut.uvs[i].is_equal_approx(_xz(cut.vertices[i]))).is_true()
		assert_that(cut.uv2s[i]).is_equal(slab)


## Both building LODs keep the wall above and beside the opening.
func test_facade_cuts_the_wall_and_keeps_the_header() -> void:
	var b := BuildingBuilder.Building.new()
	b.id = "facade"
	b.kind = "commercial"
	b.ground_y = 70.0
	b.height_m = 12.0
	b.rings = [PackedVector2Array([Vector2(12, 10), Vector2(24, 10), Vector2(24, 24), Vector2(12, 24)])]
	b.roof_vertices = b.rings[0]
	b.roof_triangles = Geometry2D.triangulate_polygon(b.roof_vertices)
	var r := GarageBuilder.Ramp.new()
	r.start = Vector3(10, 70, 17)
	r.end = Vector3(30, 66, 17)
	r.dir = Vector2.RIGHT
	var g := GarageBuilder.Garage.new()
	g.ramps = [r]
	var built := BuildingBuilder.build([b], GarageBuilder.facade_openings([g], [b]))
	assert_str(r.facade).is_equal("facade")
	for lod: String in ["lod0", "lod1"]:
		var mesh: RoadMeshBuilder.ChunkTriangles = built[lod][Vector2i.ZERO]
		var faces := Faces.new()
		faces.add(mesh.to_mesh().get_faces())
		assert_bool(faces.segment_hits(Vector3(10, 71, 17), Vector3(14, 71, 17))).is_false()
		assert_bool(faces.segment_hits(Vector3(10, 75, 17), Vector3(14, 75, 17))).is_true()
		assert_bool(faces.segment_hits(Vector3(10, 71, 21), Vector3(14, 71, 21))).is_true()
