extends GdUnitTestSuite
## Building extrusion: outward walls, upward roofs, chunk assignment, and the Ottawa pack file.

const PACK_ID := "code430.ottawa-centretown"
const PROVING_GROUND_ID := "code430.proving-ground"


func _box(id: String, cx: float, cz: float, half: float, height: float, ground: float, ccw: bool = true) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.id = id
	b.kind = "house"
	b.roof_shape = "flat"  # the geometry tests count a flat roof; pitched roofs have their own test
	b.height_m = height
	b.ground_y = ground
	var ring := PackedVector2Array([Vector2(cx - half, cz - half), Vector2(cx + half, cz - half), Vector2(cx + half, cz + half), Vector2(cx - half, cz + half)])
	if not ccw:
		ring.reverse()
	b.rings.append(ring)
	b.roof_vertices = ring
	b.roof_triangles = PackedInt32Array([0, 1, 2, 0, 2, 3])
	return b


func _front_normal(a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	return (c - a).cross(b - a).normalized()


func test_walls_face_outward_and_roof_faces_up() -> void:
	var b := _box("w1.0", 100.0, 100.0, 10.0, 8.0, 50.0)
	var result := BuildingBuilder.build([b])
	var tris: RoadMeshBuilder.ChunkTriangles = result["lod0"][Vector2i(0, 0)]
	assert_int(tris.vertices.size() / 3).is_equal(8 + 2)  # 4 walls x 2 + roof x 2
	var centre := Vector3(100.0, 50.0, 100.0)
	for t in range(0, tris.vertices.size(), 3):
		var a := tris.vertices[t]
		var bb := tris.vertices[t + 1]
		var c := tris.vertices[t + 2]
		var n := _front_normal(a, bb, c)
		var mid := (a + bb + c) / 3.0
		if absf(n.y) > 0.9:
			assert_float(n.y).is_greater(0.9)  # roof up
			assert_float(mid.y).is_equal_approx(58.0, 1e-4)
		else:
			var away := Vector3(mid.x - centre.x, 0.0, mid.z - centre.z).normalized()
			assert_float(n.dot(away)).override_failure_message("wall at %s faces inward" % mid).is_greater(0.9)
			assert_float(minf(a.y, minf(bb.y, c.y))).is_equal_approx(50.0 - BuildingBuilder.WALL_EMBED_M, 1e-4)


func test_lod1_only_for_tall_or_large() -> void:
	var small := _box("w1.0", 10.0, 10.0, 5.0, 6.0, 0.0)
	var tall := _box("w2.0", 40.0, 40.0, 5.0, 20.0, 0.0)
	var large := _box("w3.0", 300.0, 40.0, 12.0, 6.0, 0.0)  # 576 m2 in chunk (1, 0)
	var result := BuildingBuilder.build([small, tall, large])
	assert_int(result["lod0"][Vector2i(0, 0)].vertices.size() / 3).is_equal(20)
	assert_int(result["lod1"][Vector2i(0, 0)].vertices.size() / 3).is_equal(10)
	assert_bool(result["lod1"].has(Vector2i(1, 0))).is_true()


func test_loads_entrance_and_reserved_wall_spans() -> void:
	var buildings := BuildingBuilder.load_buildings(PackLocator.find_pack(PROVING_GROUND_ID))
	for building in buildings:
		if building.id != "w22517.0":
			continue
		assert_object(building.entrance).is_not_null()
		assert_str(building.entrance.source).is_equal("storefront")
		assert_int(building.entrance.edge).is_equal(3)
		assert_vector(building.entrance.point).is_equal_approx(Vector2(717.455, 389.74), Vector2.ONE * 0.01)
		assert_vector(building.entrance.outward).is_equal_approx(Vector2.DOWN, Vector2.ONE * 0.001)
		assert_int(building.reserved.size()).is_equal(3)
		var door := building.reserved[1]
		assert_int(door.edge).is_equal(building.entrance.edge)
		assert_str(door.kind).is_equal("entrance")
		assert_float(door.to_m - door.from_m).is_equal_approx(1.2, 0.001)
		return
	assert_bool(false).override_failure_message("Park Road shop was not loaded").is_true()


func test_legacy_pack_defaults_to_no_entrance_or_reserved_spans() -> void:
	var buildings := BuildingBuilder.load_buildings("res://tests/fixtures/districts/west")
	assert_int(buildings.size()).is_greater(0)
	assert_object(buildings[0].entrance).is_null()
	assert_bool(buildings[0].reserved.is_empty()).is_true()


func test_facade_is_loaded_from_the_pack() -> void:
	var buildings := BuildingBuilder.load_buildings(PackLocator.find_pack(PROVING_GROUND_ID))
	for b: BuildingBuilder.Building in buildings:
		if b.id != "w22517.0":
			continue
		assert_str(b.facade.style).is_equal("brick_row")
		assert_str(b.facade.source).is_equal("use")
		assert_that(b.facade.colour).is_equal(Color.TRANSPARENT)
		assert_int(b.facade.variant).is_equal(2555721626)
		return
	fail("Park Road shop was not loaded")


func test_legacy_pack_facades_use_house_hints_storefronts_and_height() -> void:
	var expected := {
		"r21046839.0": "house",
		"r10142396.0": "brick_row",
		"w128127767.0": "office_glass",
	}
	# Centretown ships facades since 0.10.0: strip them from three of its buildings to get a legacy pack.
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			PackLocator.find_pack(PACK_ID).path_join("buildings.v0.json")))
	var legacy: Array = []
	for record: Dictionary in source["buildings"]:
		if expected.has(record["id"]):
			record.erase("facade")
			legacy.append(record)
	var dir := "user://test_legacy_facades"
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(dir.path_join("buildings.v0.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"buildings": legacy}))
	file.close()
	var buildings := BuildingBuilder.load_buildings(dir)
	DirAccess.remove_absolute(dir.path_join("buildings.v0.json"))
	DirAccess.remove_absolute(dir)
	for b: BuildingBuilder.Building in buildings:
		if not expected.has(b.id):
			continue
		assert_str(b.facade.style).is_equal(expected[b.id])
		assert_str(b.facade.source).is_equal("default")
		if b.id == "w128127767.0":
			assert_that(b.facade.colour).is_equal(Color.html("#d2b48c"))
		expected.erase(b.id)
	assert_bool(expected.is_empty()).is_true()


func test_two_facade_styles_share_the_same_chunk_draws() -> void:
	var a := _box("w1.0", 30.0, 30.0, 5.0, 18.0, 0.0)
	var b := _box("w2.0", 50.0, 30.0, 5.0, 18.0, 0.0)
	for building: BuildingBuilder.Building in [a, b]:
		building.kind = "yes"
		building.facade = BuildingBuilder.Facade.new()
		building.facade.style = "brick_row"
	b.facade.colour = Color.html("#557799")

	var pack := MapPack.new()
	pack.building_material = BuildingBuilder.material()
	var heights := TerrainBuilder.ChunkHeights.new()
	heights.samples = 5
	heights.resolution_m = 64.0
	heights.heights.resize(25)
	var roads := RoadMeshBuilder.Result.new()
	pack.building_chunks = BuildingBuilder.build([a, b])
	var single: Node3D = auto_free(pack.build_chunk(Vector2i.ZERO, heights, roads, false))
	b.facade.style = "office_glass"
	pack.building_chunks = BuildingBuilder.build([a, b])
	var mixed: Node3D = auto_free(pack.build_chunk(Vector2i.ZERO, heights, roads, false))

	assert_int(mixed.get_child_count()).is_equal(single.get_child_count())
	for name: String in ["buildings_lod0", "buildings_lod1"]:
		var one := single.get_node(name) as MeshInstance3D
		var two := mixed.get_node(name) as MeshInstance3D
		assert_int(one.mesh.get_surface_count()).is_equal(1)
		assert_int(two.mesh.get_surface_count()).is_equal(1)
		assert_bool(two.material_override == one.material_override).is_true()
		assert_int(two.mesh.surface_get_array_len(0)).is_equal(one.mesh.surface_get_array_len(0))
		var arrays: Array = two.mesh.surface_get_arrays(0)
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var styles: Array[int] = []
		for i in range(uv2.size()):
			var style := roundi(uv2[i].x)
			if style < 0 or styles.has(style):
				continue
			styles.append(style)
			if style == BuildingBuilder.FACADE_STYLES["office_glass"]:
				assert_float(uv2[i].y).is_equal(BuildingBuilder.FACADE_TINT_FLAG)
				assert_that(colours[i]).is_equal(b.facade.colour)
		assert_array(styles).contains_exactly([BuildingBuilder.FACADE_STYLES["brick_row"], BuildingBuilder.FACADE_STYLES["office_glass"]])


func test_ottawa_pack_loads_buildings() -> void:
	var pack := SharedPacks.get_pack(PACK_ID)
	assert_object(pack).is_not_null()
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pack.pack_dir.path_join("buildings.v0.json")))
	assert_int(pack.buildings.size()).is_equal(parsed["buildings"].size())
	assert_int(pack.buildings.size()).is_greater(5000)
	var names := []
	for b in pack.buildings:
		if b.name != "":
			names.append(b.name)
	assert_array(names).contains(["West Memorial Building"])
	assert_int(pack.building_chunks["lod0"].size()).is_greater(100)


func _tris_with(tris: RoadMeshBuilder.ChunkTriangles, uv2_x: float) -> int:
	var n := 0
	for i in range(0, tris.vertices.size(), 3):
		if absf(tris.uv2s[i].x - uv2_x) < 0.01:
			n += 1
	return n


func test_untagged_house_gets_a_pitched_roof_above_the_eave() -> void:
	var b := _box("w5.0", 20.0, 20.0, 5.0, 7.0, 0.0)
	b.roof_shape = ""
	var tris: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build([b])["lod0"][Vector2i(0, 0)]
	var box := BuildingBuilder.oriented_box(b.rings[0])
	assert_float(box["fill"]).is_equal_approx(1.0, 1e-3)
	assert_str(BuildingBuilder.roof_style_for(b, box)).is_not_equal("flat")
	var top := 0.0
	for v in tris.vertices:
		top = maxf(top, v.y)
	assert_float(top).is_greater(7.0 + 1.0)  # a ridge above the eave
	assert_int(_tris_with(tris, -1.0)).is_greater(2)  # more than the flat cap


func test_apartments_get_balconies_and_shops_get_shopfront_walls() -> void:
	var flats := _box("w6.0", 20.0, 20.0, 8.0, 20.0, 0.0)  # 16 m walls
	flats.kind = "apartments"
	var shop := _box("w7.0", 60.0, 60.0, 5.0, 7.0, 0.0)  # 10 m walls
	shop.kind = "retail"
	shop.shopfront = true
	var result := BuildingBuilder.build([flats, shop])
	var tris: RoadMeshBuilder.ChunkTriangles = result["lod0"][Vector2i(0, 0)]
	assert_int(_tris_with(tris, BuildingBuilder.TRIM_UV2)).is_greater(40)  # balcony slabs and a parapet
	var shopfront_walls := 0
	for i in range(0, tris.vertices.size(), 3):
		if tris.uv2s[i].x >= float(BuildingBuilder.SHOPFRONT_FLAG):
			shopfront_walls += 1
	assert_int(shopfront_walls).is_equal(8)  # the shop's four walls, two triangles each


func test_kit_dressed_apartments_have_no_balconies_near_or_far() -> void:
	var flats := _box("w6.0", 20.0, 20.0, 8.0, 20.0, 0.0)  # 16 m walls
	flats.kind = "apartments"
	var plain := BuildingBuilder.build([flats])
	var trims_plain := _tris_with(plain["lod0"][Vector2i(0, 0)], BuildingBuilder.TRIM_UV2)
	var kit := BuildingBuilder.build([flats], {}, null, FacadeTiler.new([flats]))
	var far: RoadMeshBuilder.ChunkTriangles = kit["lod0"][Vector2i(0, 0)]
	var near: RoadMeshBuilder.ChunkTriangles = kit["facade_base"][Vector2i(0, 0)]
	# The parapet stays; the 12-triangle balcony slabs (two per wall per storey) go.
	assert_int(_tris_with(far, BuildingBuilder.TRIM_UV2)).is_less(trims_plain - 100)
	assert_int(_tris_with(near, BuildingBuilder.TRIM_UV2)).is_equal(_tris_with(far, BuildingBuilder.TRIM_UV2))


func test_kit_wall_tiles_share_near_and_far_mesh_attributes() -> void:
	var b := _box("kit-brick", 5.0, 5.0, 4.5, 12.0, 0.0)
	b.levels = 4.0
	b.facade = BuildingBuilder.Facade.new()
	b.facade.style = "brick_row"
	var tiler := FacadeTiler.new([b])
	var built := BuildingBuilder.build([b], {}, null, tiler)
	var near: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
	var far: RoadMeshBuilder.ChunkTriangles = built["lod1"][Vector2i.ZERO]
	assert_that(far.vertices).is_equal(near.vertices)
	assert_that(far.uvs).is_equal(near.uvs)
	assert_that(far.uv2s).is_equal(near.uv2s)
	var walls := 0
	for i: int in range(0, near.vertices.size(), 3):
		var uv2 := near.uv2s[i]
		if uv2.x < 0.0 or uv2.x >= FacadeWindows.PANE_FLAG:
			continue
		assert_int(int(uv2.x)).is_equal(BuildingBuilder.KIT_WALL_FLAG)
		walls += 1
		for j: int in range(i, i + 3):
			var p := near.vertices[j]
			var uv := near.uvs[j]
			assert_float(uv.y).is_equal_approx(p.y / 3.0, 0.001)
			if near.vertices[i].z == 0.5 and near.vertices[i + 1].z == 0.5 and near.vertices[i + 2].z == 0.5:
				assert_float(uv.x).is_equal_approx((p.x - 0.5) * 4.0 / 9.0, 0.001)
	assert_int(walls).is_equal(8)
	var material := BuildingBuilder.material()
	assert_str((material.get_shader_parameter("kit_albedo_0") as Texture2D).resource_path.get_file()).is_equal("T_RedBrick_BaseColor.png")


func test_tagged_colour_and_material_win() -> void:
	assert_object(BuildingBuilder.parse_colour("#aabbcc")).is_equal(Color.html("#aabbcc"))
	assert_object(BuildingBuilder.parse_colour("red")).is_equal(BuildingBuilder.NAMED_COLOURS["red"])
	assert_object(BuildingBuilder.parse_colour("")).is_equal(Color.TRANSPARENT)
	var b := _box("w8.0", 0.0, 0.0, 5.0, 7.0, 0.0)
	b.colour = "#112233"
	assert_object(BuildingBuilder.color_for(b)).is_equal(Color.html("#112233"))
	assert_int(BuildingBuilder.treatment_of("office", 30.0, "brick", 0.1)).is_equal(BuildingBuilder.TREATMENT_PUNCHED)
	assert_int(BuildingBuilder.treatment_of("house", 7.0, "glass", 0.9)).is_equal(BuildingBuilder.TREATMENT_CURTAIN)
	assert_int(BuildingBuilder.treatment_of("house", 7.0, "", 0.2)).is_equal(BuildingBuilder.TREATMENT_STUCCO)
	assert_int(BuildingBuilder.treatment_of("house", 7.0, "", 0.8)).is_equal(BuildingBuilder.TREATMENT_PUNCHED)


## #80: OSM `building=roof` is a canopy. The hospital drop-off's was built as a solid block from
## the ground and boxed in the respawn under it; now nothing stands below the slab except a
## thin post at each corner.
func test_a_roof_building_is_a_canopy_open_underneath() -> void:
	var b := _box("w1.0", 0.0, 0.0, 6.0, 3.2, 10.0)
	b.kind = "roof"
	var built := BuildingBuilder.build([b] as Array[BuildingBuilder.Building])
	var tris: RoadMeshBuilder.ChunkTriangles = (built["lod0"] as Dictionary).values()[0]
	var mesh := tris.to_mesh()
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var slab_bottom := 10.0 + 3.2 - BuildingBuilder.CANOPY_THICK_M
	var low := 0
	for v in verts:
		if v.y < slab_bottom - 0.01:
			low += 1
			# Below the slab only the corner posts: within a post's width of a corner.
			assert_float(minf(absf(absf(v.x) - 6.0), absf(absf(v.z) - 6.0))).is_less(BuildingBuilder.CANOPY_POST_M * 2.0)
			assert_bool(absf(v.x) > 5.0 and absf(v.z) > 5.0).override_failure_message("something below the canopy away from its corners at %s" % v).is_true()
	assert_int(low).is_greater(0)  # the posts are there


## Houses wear black shingles whatever their walls; other buildings keep a darker wall colour.
func test_house_roofs_are_black_shingles() -> void:
	var house := _box("w1", 0, 0, 5, 7, 60)
	house.colour = "#d8c8a0"  # a pale tagged wall
	var wall := BuildingBuilder.color_for(house)
	var roof := BuildingBuilder.roof_color_for(house, wall)
	assert_float(roof.get_luminance()).is_less(0.2)
	assert_float(absf(roof.r - roof.b)).is_less(0.05)  # grey-black, not brown
	var office := _box("w2", 0, 0, 20, 40, 60)
	office.kind = "office"
	var ow := BuildingBuilder.color_for(office)
	assert_that(BuildingBuilder.roof_color_for(office, ow)).is_equal(ow.darkened(BuildingBuilder.ROOF_DARKEN))
	# Neighbouring houses differ a little.
	var other := _box("w3", 20, 0, 5, 7, 60)
	assert_bool(BuildingBuilder.roof_color_for(other, wall) != roof).is_true()
