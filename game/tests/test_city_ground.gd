extends GdUnitTestSuite
## Paved city ground (add-paved-city-ground): which ground is pavement, and how meshes carry it.

const RES := 4.0
const SAMPLES := 65


func _flat(cx: int, cz: int) -> TerrainBuilder.ChunkHeights:
	var ch := TerrainBuilder.ChunkHeights.new()
	ch.cx = cx
	ch.cz = cz
	ch.samples = SAMPLES
	ch.resolution_m = RES
	ch.heights.resize(SAMPLES * SAMPLES)
	return ch


func _box(x0: float, z0: float, x1: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])


func _building(ring: PackedVector2Array, kind: String) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.id = "b%s" % ring[0]
	b.kind = kind
	b.rings = [ring]
	return b


func _area(ring: PackedVector2Array) -> Dictionary:
	return {"kind": "park", "vertices": ring, "triangles": PackedInt32Array([0, 1, 2, 0, 2, 3])}


## Blocks of 24 m buildings 8 m apart over x, z from -60 to `to`, leaving out those inside `gap`.
func _blocks(kind: String, to: float = 320.0, gap := Rect2()) -> Array[BuildingBuilder.Building]:
	var out: Array[BuildingBuilder.Building] = []
	var x := -60.0
	while x < to:
		var z := -60.0
		while z < to:
			if not gap.intersects(Rect2(x, z, 24, 24)):
				out.append(_building(_box(x, z, x + 24, z + 24), kind))
			z += 32.0
		x += 32.0
	return out


func _city(buildings: Array[BuildingBuilder.Building], green: Array = [], yards: Dictionary = {}) -> CityGround:
	var g := CityGround.new()
	var none: Array[ParkingLotBuilder.Lot] = []
	var dry: Array[WaterBuilder.WaterPolygon] = []
	g.setup(buildings, RoadGraph.new(), none, green, dry, yards)
	return g


func _at(g: CityGround, x: float, z: float) -> float:
	var ch := _flat(floori(x / 256.0), floori(z / 256.0))
	var paved := g.for_chunk(ch)
	return 0.0 if paved.is_empty() else CityGround.sample(ch, paved, x, z)


func test_the_gap_between_shops_is_paved_and_a_gap_between_houses_is_not() -> void:
	assert_float(_at(_city(_blocks("retail")), 128.0, 128.0)).is_equal(1.0)
	assert_float(_at(_city(_blocks("house")), 128.0, 128.0)).is_equal(0.0)


func test_a_lone_shop_in_a_field_stands_on_grass() -> void:
	var one: Array[BuildingBuilder.Building] = [_building(_box(100, 100, 124, 124), "retail")]
	assert_float(_at(_city(one), 130.0, 112.0)).is_equal(0.0)


func test_a_park_downtown_is_green_to_its_edge() -> void:
	var park := Rect2(90, 90, 70, 70)
	var g := _city(_blocks("retail", 320.0, park), [_area(_box(90, 90, 160, 160))])
	for spot: Vector2 in [Vector2(125, 125), Vector2(90.5, 125), Vector2(159.5, 125), Vector2(125, 90.5), Vector2(125, 159.5)]:
		assert_float(_at(g, spot.x, spot.y)).override_failure_message("paved at %s" % spot).is_equal(0.0)


func test_a_yard_downtown_stays_a_yard() -> void:
	var yard := YardBuilder.Yard.new()
	var area := YardBuilder.Area.new()
	area.outer = _box(120, 120, 140, 140)
	yard.areas = [area]
	var g := _city(_blocks("retail"), [], {Vector2i(0, 0): {"yards": [yard], "fences": []}})
	assert_float(_at(g, 130.0, 130.0)).is_equal(0.0)
	assert_float(_at(g, 60.0, 60.0)).is_equal(1.0)


func test_ground_beside_houses_next_to_shops_goes_with_the_nearer() -> void:
	var mixed: Array[BuildingBuilder.Building] = []
	for b in _blocks("retail"):
		if b.rings[0][0].x > 130.0:
			b.kind = "house"
		mixed.append(b)
	var g := _city(mixed)
	assert_float(_at(g, 64.0, 64.0)).is_equal(1.0)
	assert_float(_at(g, 220.0, 64.0)).is_equal(0.0)


func test_neighbouring_chunks_agree_along_their_edge() -> void:
	var g := _city(_blocks("retail", 400.0))
	var west := _flat(0, 0)
	var east := _flat(1, 0)
	var a := g.for_chunk(west)
	var b := g.for_chunk(east)
	assert_int(a.size()).is_equal(SAMPLES * SAMPLES)
	for r in range(SAMPLES):
		assert_float(a[r * SAMPLES + SAMPLES - 1]).is_equal(b[r * SAMPLES])


func test_meshes_carry_it_and_plain_ground_carries_nothing() -> void:
	var ch := _flat(0, 0)
	var paved := _city(_blocks("retail")).for_chunk(ch)
	for lod in range(3):
		var colors: PackedColorArray = TerrainBuilder.build_mesh(ch, lod, [], [], paved).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		assert_bool(Array(colors).any(func(c: Color) -> bool: return c.g < 0.1)).is_true()
		assert_bool(Array(colors).all(func(c: Color) -> bool: return c.r > 0.9)).is_true()  # no banks
		assert_that(TerrainBuilder.build_mesh(ch, lod).surface_get_arrays(0)[Mesh.ARRAY_COLOR]).is_null()


func test_on_real_ottawa_the_core_is_paved_and_its_parks_are_not() -> void:
	var pack := SharedPacks.get_pack("code430.ottawa-centretown")
	assert_object(pack).is_not_null()
	var paved_chunks := 0
	var worst_ms := 0.0
	var total_ms := 0.0
	var in_green := 0
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var ch := pack.terrain_heights(entry)
		var t0 := Time.get_ticks_usec()
		var paved := pack.city_ground.for_chunk(ch)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		worst_ms = maxf(worst_ms, ms)
		total_ms += ms
		if paved.is_empty():
			continue
		paved_chunks += 1
		for a: Dictionary in pack.green_areas:
			var v: PackedVector2Array = a["vertices"]
			var t: PackedInt32Array = a["triangles"]
			for k in range(0, t.size() - 2, 3):
				var mid := (v[t[k]] + v[t[k + 1]] + v[t[k + 2]]) / 3.0
				if floori(mid.x / 256.0) == ch.cx and floori(mid.y / 256.0) == ch.cz and CityGround.sample(ch, paved, mid.x, mid.y) > 0.35:
					in_green += 1
	print("city ground: %d of %d chunks have some; %.0f ms in all, %.0f ms at worst" % [paved_chunks, pack.terrain_index["chunks"].size(), total_ms, worst_ms])
	assert_int(paved_chunks).is_greater(40)
	assert_int(in_green).override_failure_message("%d park triangles are paved at their middle" % in_green).is_equal(0)
