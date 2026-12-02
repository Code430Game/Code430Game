extends GdUnitTestSuite
## Real-pack checks for initial parking placement, including lots that share a chunk boundary.

const PACK_ID := "code430.ottawa-centretown"
const HEIGHT_TOLERANCE_M := 0.15
const FOOTPRINT_CELL_M := 8.0  # longer than the diagonal of any configured Centretown parked model
const COLLISION_TOLERANCE_M := 0.01
const CUT_AREA_TOLERANCE_M2 := 0.00001
const OTTAWA_PACKS := [PACK_ID, "code430.ottawa-glebe", "code430.ottawa-hintonburg"]

var _pack: MapPack
var _parked: ParkedCars


## Loads the same pack and initializes parked cars before any chunks have built.
func before() -> void:
	_pack = MapPack.new()
	assert_bool(_pack.load(PackLocator.find_pack(PACK_ID))).is_true()
	var lots: Array[ParkingLotBuilder.Lot] = []
	for lot in _pack.parking_lots:
		if ParkingLotBuilder.DRAWN_KINDS.has(lot.kind):
			lots.append(lot)
	assert_int(lots.size()).is_greater(0)
	_parked = auto_free(ParkedCars.new())
	add_child(_parked)
	_parked.set_physics_process(false)
	_parked.occupancy_override = 1.0
	_parked.setup(lots)
	assert_int(_parked.cars.size()).is_greater(0)


## Compare each initial transform to the actual asphalt triangles, including ramp cuts.
@warning_ignore("unused_parameter")
func test_every_surface_car_starts_at_the_asphalt_height(timeout := 30000) -> void:
	var initial_poses: Dictionary[String, Vector3] = {}
	for car in _parked.cars:
		initial_poses[car.key] = car.transform().origin
	var surfaces := {}
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		var coord := Vector2i(entry["cx"], entry["cz"])
		if not _pack.parking_chunks.has(coord):
			continue
		var heights := _pack.terrain_heights(entry)
		var built := ParkingLotBuilder.build_chunk(_pack.parking_chunks[coord], coord, heights,
			RoadGeometry.CHUNK_SIZE_M, _pack.garage_entrances, _pack.terrain_holes.get(coord, []))
		var asphalt: RoadMeshBuilder.ChunkTriangles = built["surface"]
		surfaces[coord] = asphalt.vertices
	for key in initial_poses:
		var p := initial_poses[key]
		var coord := RoadGeometry.chunk_of(p)
		var vertices: PackedVector3Array = surfaces.get(coord, PackedVector3Array())
		var y := _asphalt_y(p, vertices)
		if absf(p.y - y) > HEIGHT_TOLERANCE_M or not is_finite(y):
			assert_float(p.y).override_failure_message(
				"%s at %s stands at %.3f m over asphalt at %.3f m" % [key, Vector2(p.x, p.z), p.y, y]
			).is_equal_approx(y, HEIGHT_TOLERANCE_M)
			return


## #179: the surface lot surrounds an open cut leading to the private garage door.
func test_lot_above_g72_leaves_the_ramp_open() -> void:
	var lot: ParkingLotBuilder.Lot
	for candidate in _pack.parking_lots:
		if candidate.id == "w258419582.0":
			lot = candidate
	assert_object(lot).is_not_null()
	if lot == null:
		return
	var ramp: GarageBuilder.Ramp
	for garage in _pack.garages:
		if garage.id == "g72":
			assert_str(garage.tier).is_equal("door")
			ramp = garage.ramps[0]
	assert_object(ramp).is_not_null()
	if ramp == null:
		return
	assert_bool(ramp.buried).is_false()
	var incident := Vector3(384.4, 70.812, 399.8)
	var coord := RoadGeometry.chunk_of(incident)
	var holes: Array = _pack.terrain_holes.get(coord, [])
	var cut := PackedVector2Array()
	for hole: Dictionary in holes:
		if hole.get("ramp") == ramp:
			cut = TerrainBuilder.strip_rect(hole)
	var point := Vector2(incident.x, incident.z)
	assert_bool(ParkingLotBuilder.contains(lot, point)).is_true()
	assert_bool(Geometry2D.is_point_in_polygon(point, cut)).is_true()
	var checked_chunk := false
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		if Vector2i(entry["cx"], entry["cz"]) != coord:
			continue
		checked_chunk = true
		var built := ParkingLotBuilder.build_chunk([lot], coord, _pack.terrain_heights(entry),
			RoadGeometry.CHUNK_SIZE_M, _pack.garage_entrances, holes)
		assert_bool((built["surface"] as RoadMeshBuilder.ChunkTriangles).is_empty()).is_false()
		for key: String in ["surface", "markings", "props"]:
			var mesh: RoadMeshBuilder.ChunkTriangles = built[key]
			assert_bool(_overlaps_cut(mesh.vertices, cut)).override_failure_message(key).is_false()
	assert_bool(checked_chunk).is_true()
	assert_int(lot.stalls.size()).is_greater(0)
	for stall in lot.stalls:
		assert_bool(Geometry2D.intersect_polygons(ParkingLotBuilder.stall_corners(stall), cut).is_empty()).is_true()
	var parked_here := 0
	for car in _parked.cars:
		if car.lot != lot:
			continue
		parked_here += 1
		var footprint_size: Vector2 = _parked._vehicle_footprints[car.vehicle_id]
		var size := Vector3(footprint_size.x, 0.0, footprint_size.y)
		var footprint := _footprint(car.transform(), AABB(-size * 0.5, size))
		assert_bool(Geometry2D.intersect_polygons(footprint, cut).is_empty()).is_true()
	assert_int(parked_here).is_equal(lot.stalls.size())


## Audit the rendered chunk meshes and their actual colliders throughout all three districts.
@warning_ignore("unused_parameter")
func test_ottawa_lot_triangles_clear_ramp_cuts_and_have_collision(timeout := 120000) -> void:
	for id: String in OTTAWA_PACKS:
		var pack := _pack
		if id != PACK_ID:
			pack = MapPack.new()
			assert_bool(pack.load(PackLocator.find_pack(id))).override_failure_message(id).is_true()
		var surfaces := 0
		var cuts := 0
		var roads := RoadMeshBuilder.Result.new()
		for entry: Dictionary in pack.terrain_index["chunks"]:
			var coord := Vector2i(entry["cx"], entry["cz"])
			if not pack.parking_chunks.has(coord):
				continue
			var parts := pack.build_chunk_meshes(coord, pack.terrain_heights(entry), roads, MapPack.Tier.NEAR)
			var chunk: Node3D = parts["node"]
			var asphalt := chunk.get_node_or_null("parking_lod0") as MeshInstance3D
			if asphalt == null:
				chunk.free()
				continue
			surfaces += 1
			var vertices := asphalt.mesh.get_faces()
			for hole: Dictionary in pack.terrain_holes.get(coord, []):
				if not hole.get("clip", false):
					continue
				cuts += 1
				if _overlaps_cut(vertices, TerrainBuilder.strip_rect(hole)):
					chunk.free()
					assert_bool(false).override_failure_message("%s %s asphalt overlaps ramp cut %s" % [id, coord, hole["a"]]).is_true()
					return
			MapPack.attach_collision(parts)
			add_child(chunk)
			await get_tree().physics_frame
			var unsupported := _unsupported_point(vertices, chunk.get_world_3d().direct_space_state)
			chunk.free()
			if unsupported.is_finite():
				assert_bool(false).override_failure_message("%s %s asphalt has no collision near %s" % [id, coord, unsupported]).is_true()
				return
		assert_int(surfaces).override_failure_message(id).is_greater(0)
		assert_int(cuts).override_failure_message(id).is_greater(0)


static func _overlaps_cut(vertices: PackedVector3Array, cut: PackedVector2Array) -> bool:
	var bounds := GarageBuilder._bounds(cut)
	for i in range(0, vertices.size(), 3):
		var a := Vector2(vertices[i].x, vertices[i].z)
		var b := Vector2(vertices[i + 1].x, vertices[i + 1].z)
		var c := Vector2(vertices[i + 2].x, vertices[i + 2].z)
		var box := Rect2(a, Vector2.ZERO).expand(b).expand(c)
		if not box.intersects(bounds) or absf((b - a).cross(c - a)) <= CUT_AREA_TOLERANCE_M2:
			continue
		var triangle := PackedVector2Array([a, b, c])
		for overlap in Geometry2D.intersect_polygons(triangle, cut):
			var area := 0.0
			for j in range(1, overlap.size() - 1):
				area += (overlap[j] - overlap[0]).cross(overlap[j + 1] - overlap[0]) * 0.5
			if absf(area) > CUT_AREA_TOLERANCE_M2:
				return true
	return false


static func _unsupported_point(vertices: PackedVector3Array, space: PhysicsDirectSpaceState3D) -> Vector3:
	var query := PhysicsRayQueryParameters3D.new()
	for i in range(0, vertices.size(), 3):
		var centre := (vertices[i] + vertices[i + 1] + vertices[i + 2]) / 3.0
		for p: Vector3 in [centre, centre.lerp(vertices[i], 0.8),
				centre.lerp(vertices[i + 1], 0.8), centre.lerp(vertices[i + 2], 0.8)]:
			query.from = p + Vector3.UP * COLLISION_TOLERANCE_M
			query.to = p - Vector3.UP * (ParkingLotBuilder.LIFT_M + COLLISION_TOLERANCE_M)
			if space.intersect_ray(query).is_empty():
				return p
	return Vector3.INF


## Fill every hour bucket and check oriented render and collision footprints across all lots.
@warning_ignore("unused_parameter")
func test_no_surface_cars_overlap_at_full_occupancy(timeout := 30000) -> void:
	var bounds: Dictionary[String, AABB] = {}
	for id: String in _parked.config["vehicle_weights"]:
		var entry := VehicleCatalogue.entry(id)
		var size := VehicleMesh.box_size(entry)
		var box := AABB(-size * 0.5, size)
		for lod: int in [VehicleMesh.Lod.LOD0, VehicleMesh.Lod.LOD1]:
			var mesh := VehicleMesh.build(entry, lod, true, VehicleCatalogue.livery(id))
			box = box.merge(mesh.get_aabb())
		assert_float(Vector2(box.size.x, box.size.z).length()).is_less(FOOTPRINT_CELL_M)
		bounds[id] = box
	var stall_count := 0
	for lot: ParkingLotBuilder.Lot in _parked.lots:
		stall_count += lot.stalls.size()
	var bucket_hours := int(_parked.config["hour_bucket"])
	for hour in range(0, 24, bucket_hours):
		_parked.hour = float(hour)
		_parked.fill()
		assert_int(_parked.cars.size()).is_equal(stall_count)
		var cells := {}
		for car in _parked.cars:
			var footprint := _footprint(car.transform(), bounds[car.vehicle_id])
			var cell := Vector2i((car.stall.centre / FOOTPRINT_CELL_M).floor())
			for z in range(cell.y - 1, cell.y + 2):
				for x in range(cell.x - 1, cell.x + 2):
					for other: Array in cells.get(Vector2i(x, z), []):
						if not Geometry2D.intersect_polygons(footprint, other[1]).is_empty():
							assert_bool(false).override_failure_message(
								"At %02d:00 %s %s intersects %s %s" % [hour, car.key, footprint, other[0], other[1]]
							).is_true()
							return
			if not cells.has(cell):
				cells[cell] = []
			(cells[cell] as Array).append([car.key, footprint])


static func _asphalt_y(p: Vector3, vertices: PackedVector3Array) -> float:
	var top := -INF
	for i in range(0, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		if p.x < minf(a.x, minf(b.x, c.x)) or p.x > maxf(a.x, maxf(b.x, c.x)):
			continue
		if p.z < minf(a.z, minf(b.z, c.z)) or p.z > maxf(a.z, maxf(b.z, c.z)):
			continue
		var start := Vector3(p.x, maxf(a.y, maxf(b.y, c.y)) + 1.0, p.z)
		var hit: Variant = Geometry3D.ray_intersects_triangle(start, Vector3.DOWN, a, b, c)
		if hit != null:
			top = maxf(top, (hit as Vector3).y)
	return top


static func _footprint(pose: Transform3D, box: AABB) -> PackedVector2Array:
	var corners := PackedVector2Array()
	for p: Vector2 in [Vector2(box.position.x, box.position.z), Vector2(box.end.x, box.position.z),
			Vector2(box.end.x, box.end.z), Vector2(box.position.x, box.end.z)]:
		var at := pose * Vector3(p.x, 0.0, p.y)
		corners.append(Vector2(at.x, at.z))
	return corners
