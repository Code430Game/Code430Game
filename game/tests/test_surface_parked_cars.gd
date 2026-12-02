extends GdUnitTestSuite
## Real-pack checks for initial parking placement, including lots that share a chunk boundary.

const PACK_ID := "code430.ottawa-centretown"
const HEIGHT_TOLERANCE_M := 0.15
const FOOTPRINT_CELL_M := 8.0  # longer than the diagonal of any configured Centretown parked model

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
		var built := ParkingLotBuilder.build_chunk(_pack.parking_chunks[coord], coord, heights, RoadGeometry.CHUNK_SIZE_M)
		var asphalt := GarageBuilder.clear_pavement(built["surface"], _pack.terrain_holes.get(coord, []))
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
