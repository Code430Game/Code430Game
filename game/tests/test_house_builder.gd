extends GdUnitTestSuite
## House forms, permanent mesh attributes, entrance geometry and cached relief.


func test_house_hints_load_the_street_and_preserve_the_mapped_entrance() -> void:
	var buildings := BuildingBuilder.load_buildings(PackLocator.find_pack("code430.ottawa-centretown"))
	for b: BuildingBuilder.Building in buildings:
		if b.id != "r21046839.0":
			continue
		assert_str(b.house.kind).is_equal("terrace")
		assert_float(b.house.storeys).is_equal(2.0)
		assert_int(b.house.front_edge).is_equal(9)
		assert_that(b.house.party_walls).is_equal(PackedInt32Array([2, 3]))
		assert_str(b.house.street).is_equal("w611713892.3")
		assert_str(b.entrance.source).is_equal("osm")
		assert_int(b.entrance.edge).is_equal(12)
		assert_bool(b.entrance.point != b.house.door).is_true()
		return
	fail("Mapped terrace entrance missing from fixture")


func test_detached_gable_ridge_runs_back_from_the_front() -> void:
	var b := _house("detached", Vector2(4, 4), 11, 8)
	var form := _form(b)
	assert_float(form.axis.dot(Vector2.RIGHT)).is_equal_approx(0.0, 0.001)
	assert_float(form.roof_y(Vector2(9.5, 4))).is_equal_approx(form.ridge_y, 0.001)
	assert_float(form.roof_y(Vector2(9.5, 12))).is_equal_approx(form.ridge_y, 0.001)
	assert_float(form.overhang_lo.x).is_equal_approx(0.3, 0.001)
	var mesh: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build([b])["lod0"][Vector2i.ZERO]
	var gable := false
	for i: int in range(0, mesh.vertices.size(), 3):
		if mesh.vertices[i].z == 4.0 and mesh.vertices[i + 1].z == 4.0 and mesh.vertices[i + 2].z == 4.0:
			var height := maxf(mesh.vertices[i].y, maxf(mesh.vertices[i + 1].y, mesh.vertices[i + 2].y))
			if height > form.eave_y:
				assert_bool(mesh.uv2s[i].x != BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE).is_true()
				gable = true
	assert_bool(gable).is_true()


func test_terraces_share_eave_ridge_and_finishes_across_a_chunk_border() -> void:
	var row: Array[BuildingBuilder.Building] = []
	for i: int in range(3):
		var b := _house("terrace", Vector2(247 + i * 6, 10), 6, 10)
		b.id = "terrace-%d" % i
		b.ground_y = i * 0.2
		b.house.party_walls = PackedInt32Array([1] if i == 0 else ([3] if i == 2 else [1, 3]))
		row.append(b)
	HouseBuilder.group_attached(row)
	var reference := _form(row[0])
	for i: int in range(row.size()):
		var b := row[i]
		var form := _form(b)
		assert_float(form.ridge_y).is_equal_approx(reference.ridge_y, 0.001)
		assert_float(form.eave_y).is_equal_approx(reference.eave_y, 0.001)
		assert_float(form.overhang_lo.x).is_equal_approx(0.3 if i == 0 else 0.0, 0.001)
		assert_float(form.overhang_hi.x).is_equal_approx(0.3 if i == 2 else 0.0, 0.001)
		assert_that(HouseBuilder.roof_tint(b)).is_equal(HouseBuilder.roof_tint(row[0]))
		assert_that(HouseBuilder.wall_finish(b)).is_equal(HouseBuilder.wall_finish(row[0]))
	row.reverse()
	HouseBuilder.group_attached(row)
	assert_float(_form(row[0]).ridge_y).is_equal_approx(reference.ridge_y, 0.001)


func test_semi_pair_meets_at_the_party_wall_and_hips_at_the_free_ends() -> void:
	var left := _house("semi", Vector2(4, 4), 6, 11)
	var right := _house("semi", Vector2(10, 4), 7, 11)
	left.house.party_walls = PackedInt32Array([1])
	# Older hints can record the party wall on only one of the adjacent units.
	right.ground_y = 0.6
	HouseBuilder.group_attached([right, left])
	var a := _form(left)
	var b := _form(right)
	assert_float(a.hip.x).is_greater(0.0)
	assert_float(b.hip.y).is_greater(0.0)
	assert_float(a.hip.y).is_equal(0.0)
	assert_float(b.hip.x).is_equal(0.0)
	assert_that(HouseBuilder.party_walls(right)).is_equal(PackedInt32Array([3]))
	assert_float(a.pitch).is_equal_approx(b.pitch, 0.001)
	assert_float(a.ridge_y).is_equal_approx(b.ridge_y, 0.001)
	for z: float in [4.0, 6.0, 9.5, 15.0]:
		assert_float(a.roof_y(Vector2(10, z))).is_equal_approx(b.roof_y(Vector2(10, z)), 0.001)
	assert_that(HouseBuilder.wall_finish(left)).is_equal(HouseBuilder.wall_finish(right))
	assert_that(HouseBuilder.roof_tint(left)).is_equal(HouseBuilder.roof_tint(right))


func test_cottage_has_a_centered_front_dormer_and_bungalow_has_one_storey() -> void:
	var cottage := _house("cottage", Vector2(4, 4), 10, 10)
	cottage.house.storeys = 1.5
	var roof := _form(cottage)
	assert_object(roof.dormer).is_not_null()
	assert_vector((roof.dormer.a + roof.dormer.b) * 0.5).is_equal_approx(Vector2(9, 4.48), Vector2.ONE * 0.001)
	assert_vector(roof.dormer.outward).is_equal(Vector2.UP)
	var tiler := FacadeTiler.new([cottage])
	BuildingBuilder.build([cottage], {}, null, tiler)
	var dormers := 0
	for box: AABB in _pieces(tiler, "window"):
		if box.get_center().y > roof.dormer_sill and absf(box.end.z - roof.dormer.a.y) < 0.02:
			dormers += 1
	assert_int(dormers).is_equal(1)
	var bungalow := _house("bungalow", Vector2(20, 4), 8, 12)
	assert_float(_form(bungalow).eave_y).is_equal_approx(2.9, 0.001)
	assert_str(BuildingBuilder.roof_style_for(bungalow, BuildingBuilder.oriented_box(bungalow.rings[0]))).is_equal("hip")
	var long_bungalow := _house("bungalow", Vector2(20, 4), 6, 13)
	assert_str(BuildingBuilder.roof_style_for(long_bungalow, BuildingBuilder.oriented_box(long_bungalow.rings[0]))).is_equal("gable")


func test_house_wall_weights_and_slate_tints_are_stable() -> void:
	var b := _house("detached", Vector2.ZERO, 8, 10)
	var count := {}
	var tints := {}
	for i: int in range(6000):
		b.id = "house-%d" % i
		var finish := HouseBuilder.wall_finish(b)
		var texture: int = int(finish["texture"])
		count[texture] = int(count.get(texture, 0)) + 1
		var tint := HouseBuilder.roof_tint(b)
		tints[tint] = int(tints.get(tint, 0)) + 1
		assert_that(HouseBuilder.roof_tint(b)).is_equal(tint)
	for finish: Dictionary in HouseBuilder.CONFIG.data["wall_finishes"]:
		assert_float(float(count.get(int(finish["texture"]), 0)) / 6000.0).is_equal_approx(finish["weight"], 0.022)
	for entry: Dictionary in HouseBuilder.CONFIG.data["roof_tints"]:
		assert_float(float(tints.get(Color.html(entry["colour"]), 0)) / 6000.0).is_equal_approx(entry["weight"], 0.022)


func test_near_and_far_share_house_geometry_uvs_slate_and_panes() -> void:
	var b := _house("detached", Vector2(4, 4), 20, 16)
	var tiler := FacadeTiler.new([b])
	var built := BuildingBuilder.build([b], {}, null, tiler)
	var near: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
	var far: RoadMeshBuilder.ChunkTriangles = built["lod1"][Vector2i.ZERO]
	assert_that(far.vertices).is_equal(near.vertices)
	assert_that(far.uvs).is_equal(near.uvs)
	assert_that(far.uv2s).is_equal(near.uv2s)
	var slate := Vector2(BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE, BuildingBuilder.FACADE_TINT_FLAG)
	assert_bool(slate in far.uv2s).is_true()
	assert_bool(far.uv2s.has(Vector2(FacadeWindows.PANE_FLAG + BuildingBuilder.TREATMENT_PUNCHED,
		FacadeWindows.seed_key(b.facade.variant)))).is_true()
	var shader := BuildingBuilder.material()
	for suffix: String in ["albedo", "normal", "orm"]:
		var texture: Texture2D = shader.get_shader_parameter("kit_%s_5" % suffix)
		assert_bool(texture.resource_path.get_file().begins_with("T_RoofSlate_")).is_true()


func test_pitched_rejection_keeps_flat_footprint_but_uses_slate_and_textured_walls() -> void:
	var b := _house("cottage", Vector2(4, 4), 22, 20)
	b.entrance = null
	b.rings.append(PackedVector2Array([Vector2(8, 8), Vector2(8, 10), Vector2(10, 10), Vector2(10, 8)]))
	var form := _form(b)
	assert_bool(form.pitched).is_false()
	assert_object(form.dormer).is_null()
	var mesh: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build([b])["lod0"][Vector2i.ZERO]
	var slate := 0
	var walls := 0
	for i: int in range(0, mesh.vertices.size(), 3):
		if mesh.uv2s[i].x == BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE:
			assert_float(mesh.vertices[i].y).is_equal_approx(form.eave_y, 0.001)
			slate += 1
		elif mesh.uv2s[i].x >= BuildingBuilder.KIT_WALL_FLAG:
			walls += 1
	assert_int(slate).is_equal(2)
	assert_int(walls).is_greater(0)


func test_front_windows_balance_at_the_door_and_avoid_steps_and_party_walls() -> void:
	var b := _house("semi", Vector2(4, 4), 11, 10)
	b.house.party_walls = PackedInt32Array([1])
	b.entrance.point.x = 8.15
	var tiler := FacadeTiler.new([b])
	BuildingBuilder.build([b], {}, null, tiler)
	var porch := HouseBuilder.entry_for(b, [], [])
	var left := 0
	var right := 0
	for box: AABB in _pieces(tiler, "window"):
		var centre := box.get_center()
		assert_bool(absf(box.position.x - 15.0) > 0.025).is_true()
		if centre.z < 4.0 and centre.y < 2.9:
			var gap := absf(centre.x - porch.door.x) - box.size.x * 0.5
			assert_float(gap).is_greater(porch.steps_width * 0.5)
			left += int(centre.x < porch.door.x)
			right += int(centre.x > porch.door.x)
	assert_int(absi(left - right)).is_less_equal(1)
	assert_int(left + right).is_greater(1)


func test_porch_boxes_and_stoop_steps_reach_the_yard_path() -> void:
	var b := _house("detached", Vector2(4, 4), 10, 10)
	var porch := HouseBuilder.entry_for(b, [], [])
	assert_bool(porch.porch).is_true()
	assert_float(porch.depth).is_equal_approx(1.8, 0.001)
	var offset := (porch.door - porch.edge.a).dot(porch.edge.along)
	assert_bool(porch.deck.x < offset and offset < porch.deck.y).is_true()
	assert_vector(porch.bottom_step()).is_equal_approx(Vector2(9, 1.25), Vector2.ONE * 0.001)
	var boxes := porch.collision_boxes()
	assert_int(boxes.size()).is_equal(6)
	var first: Transform3D = boxes[1][0]
	var last: Transform3D = boxes.back()[0]
	assert_float(first.origin.y).is_greater(last.origin.y)
	var pack := MapPack.new()
	pack.building_chunks = BuildingBuilder.build([b], {}, null, null, true)
	var heights := TerrainBuilder.ChunkHeights.new()
	heights.samples = 5
	heights.resolution_m = 64.0
	heights.heights.resize(25)
	var chunk: Node3D = auto_free(pack.build_chunk(Vector2i.ZERO, heights, RoadMeshBuilder.Result.new(), true))
	var shapes := 0
	for node: CollisionShape3D in chunk.get_node("collision").get_children():
		shapes += int(node.shape is BoxShape3D)
	assert_int(shapes).is_equal(6)
	var yard := YardBuilder.Yard.new()
	yard.house = b.id
	yard.path = PackedVector2Array([b.entrance.point, Vector2(9, 0)])
	var yards := {Vector2i.ZERO: {"yards": [yard], "fences": []}}
	YardBuilder.meet_house_steps(yards, pack.building_chunks["house_steps"], 256.0)
	assert_vector(yard.path[0]).is_equal_approx(porch.bottom_step(), Vector2.ONE * 0.001)
	var terrace := _house("terrace", Vector2(20, 4), 7, 10)
	var stoop := HouseBuilder.entry_for(terrace, [], [])
	assert_bool(stoop.porch).is_false()
	assert_float(stoop.depth).is_less(porch.depth)


func test_only_high_uploads_railings_and_shutters_from_the_shared_cache() -> void:
	var b := _house("detached", Vector2(4, 4), 10, 10)
	for i: int in range(100):
		b.id = "clapboards-%d" % i
		if HouseBuilder.has_shutters(b):
			break
	assert_bool(HouseBuilder.has_shutters(b)).is_true()
	var tiler := FacadeTiler.new([b])
	BuildingBuilder.build([b], {}, null, tiler)
	var cells := FacadeTiler.pack_cells(tiler.chunks[Vector2i.ZERO])
	for preset: String in ["deck", "high"]:
		var parts := FacadeTiler.cached_render_parts(cells, FacadeTiler.PRESETS.data[preset])
		var names := parts.map(func(part: FacadeTiler.RenderPart) -> String: return part.piece_name)
		assert_bool(KitPieces.HOUSE_RAIL in names).is_equal(preset == "high")
		assert_bool(KitPieces.HOUSE_SHUTTER in names).is_equal(preset == "high")
		assert_bool("Stairs_Entrance_Concrete" in names).is_true()
		for part: FacadeTiler.RenderPart in parts:
			assert_float(part.distance).is_equal(112.0 if preset == "deck" else 224.0)


func test_dense_cell_can_drop_optional_batches_but_keeps_every_opening_and_steps() -> void:
	var row: Array[BuildingBuilder.Building] = []
	for i: int in range(20):
		var b := _house("terrace", Vector2(3 + (i % 10) * 5, 12 + (i / 10) * 25), 5, 10)
		b.id = "dense-%d" % i
		row.append(b)
	var capped := FacadeTiler.new(row)
	capped.optional_batch_limit = 0
	var full := FacadeTiler.new(row)
	BuildingBuilder.build(row, {}, null, capped)
	BuildingBuilder.build(row, {}, null, full)
	assert_int(capped.chunks[Vector2i.ZERO].size()).is_equal(1)
	for role: String in ["door", "door_frame", "stairs", "window"]:
		var required := _pieces(capped, role)
		assert_int(required.size()).is_greater_equal(row.size())
		assert_that(required).is_equal(_pieces(full, role))


func test_both_house_door_leaves_face_the_street_and_carry_the_seeded_paint() -> void:
	var b := _house("detached", Vector2(4, 4), 10, 10)
	var seen := {}
	for i: int in range(10):
		b.id = "painted-house-%d" % i
		var tiler := FacadeTiler.new([b])
		BuildingBuilder.build([b], {}, null, tiler)
		var cell: FacadeTiler.Cell = tiler.chunks[Vector2i.ZERO][Vector2i.ZERO]
		var leaves := 0
		for name: String in cell.pieces:
			if KitPieces.role_of(name) != "door":
				continue
			leaves += 1
			seen[name] = true
			var at: Transform3D = cell.pieces[name][0]
			var piece := KitPieces.get_piece(name)
			var box: AABB = at * piece.bounds
			assert_float(b.entrance.point.y - box.end.z).is_greater(0.0)
			assert_float(b.entrance.point.y - box.position.z).is_less(0.15)
			assert_that(cell.trim_data[name][0]).is_equal(HouseBuilder.door_paint(b))
			assert_bool(piece.has_glass).is_false()
			for surface: int in range(piece.mesh.get_surface_count()):
				var paint := piece.mesh.surface_get_material(surface) as StandardMaterial3D
				assert_object(paint.albedo_texture).is_null()
				assert_bool(paint.vertex_color_use_as_albedo).is_true()
		assert_int(leaves).is_equal(1)
	assert_int(seen.size()).is_equal(2)


func test_seeded_porches_keep_a_visible_landing_and_steps_at_the_sampled_grade() -> void:
	for i: int in range(64):
		var b := _house("detached", Vector2(4, 4), 10, 10)
		b.id = "sloping-porch-%d" % i
		# Model the Glebe entrance whose terrain rises above the building's stored grade.
		b.ground_y = -0.8 if i % 3 == 0 else 0.0
		if i % 3 != 2:
			HouseBuilder.grade_entry(b, [], func(_x: float, z: float) -> float: return (4.0 - z) * 0.04)
		var entry := HouseBuilder.entry_for(b, [], [])
		assert_bool(entry.porch).is_true()
		assert_float(entry.deck_y() - entry.grade_y).is_greater(0.19)
		var tiler := FacadeTiler.new([b])
		var built := BuildingBuilder.build([b], {}, null, tiler)
		var triangles: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
		var deck_centroid := entry.door + entry.edge.outward * entry.depth * 0.5
		assert_bool(_has_landing_height(triangles.vertices, deck_centroid, entry.deck_y())).is_true()
		for door: AABB in _pieces(tiler, "door"):
			assert_float(door.position.y).is_equal_approx(entry.deck_y(), 0.001)
		assert_int(_pieces(tiler, "door").size()).is_equal(1)
		if i % 3 != 2:
			assert_int(entry.short_step_count()).is_equal(2)
			var tread: Array = entry.collision_boxes()[2]
			var at: Transform3D = tread[0]
			var size: Vector3 = tread[1]
			assert_bool(_has_landing_height(triangles.vertices, Vector2(at.origin.x, at.origin.z),
				at.origin.y + size.y * 0.5)).is_true()
		else:
			var stairs := _pieces(tiler, "stairs")
			assert_int(stairs.size()).is_equal(1)
			assert_float(stairs[0].end.y).is_equal_approx(entry.deck_y(), 0.001)


func test_large_or_many_storeyed_houses_use_brick_or_stucco_even_with_wood_tags() -> void:
	var large := _house("detached", Vector2.ZERO, 16, 16)
	var tall := _house("detached", Vector2.ZERO, 8, 8)
	tall.levels = 4.0
	for b: BuildingBuilder.Building in [large, tall]:
		b.material = "wood"
		for i: int in range(80):
			b.id = "large-house-%d" % i
			assert_bool(int(HouseBuilder.wall_finish(b)["texture"]) in [0, 1, HouseBuilder.STUCCO]).is_true()


func test_brick_gables_use_lighter_clapboard_than_their_slate() -> void:
	var b := _house("detached", Vector2(4, 4), 10, 10)
	b.material = "brick"
	var found := false
	for i: int in range(24):
		b.id = "brick-gable-%d" % i
		var form := _form(b)
		var triangles: RoadMeshBuilder.ChunkTriangles = BuildingBuilder.build([b])["lod0"][Vector2i.ZERO]
		for v: int in range(triangles.vertices.size()):
			if triangles.uv2s[v].x == BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.CLAPBOARD:
				assert_float(triangles.vertices[v].y).is_greater_equal(form.eave_y - 0.001)
				assert_float(triangles.colors[v].get_luminance()).is_greater(HouseBuilder.roof_tint(b).get_luminance())
				found = true
	assert_bool(found).is_true()


func test_a_house_keeps_its_upper_windows_above_a_short_neighbour() -> void:
	var house := _house("detached", Vector2(4, 4), 10, 10)
	house.house.party_walls = PackedInt32Array([1])
	var neighbour := _house("bungalow", Vector2(14, 4), 10, 10)
	var tiler := FacadeTiler.new([house, neighbour])
	BuildingBuilder.build([house, neighbour], {}, null, tiler)
	var upper := 0
	for window: AABB in _pieces(tiler, "window"):
		if absf(window.position.x - 14.0) < 0.02:
			assert_float(window.position.y).is_greater(2.9)
			upper += 1
	assert_int(upper).is_greater(0)


func _has_landing_height(vertices: PackedVector3Array, point: Vector2, y: float) -> bool:
	var start := Vector3(point.x, y + 0.01, point.y)
	var end := Vector3(point.x, y - 0.01, point.y)
	for i: int in range(0, vertices.size(), 3):
		if Geometry3D.segment_intersects_triangle(start, end, vertices[i], vertices[i + 1], vertices[i + 2]) != null:
			return true
	return false


func test_each_roof_shape_covers_its_footprint_with_outward_top_and_soffit_normals() -> void:
	var cases := [
		["detached", 20.0, 16.0, "gable", []],
		["semi", 20.0, 16.0, "semi", [3]],
		["terrace", 20.0, 16.0, "gable", [1, 3]],
		["bungalow", 20.0, 16.0, "hip", []],
		["bungalow", 32.0, 10.0, "gable", []],
		["cottage", 20.0, 16.0, "gable", []],
	]
	for row: Array in cases:
		var b := _house(row[0], Vector2(4, 4), row[1], row[2])
		b.entrance = null
		b.house.party_walls = PackedInt32Array(row[4])
		var label := "%s %s" % [row[0], row[3]]
		assert_str(BuildingBuilder.roof_style_for(b, BuildingBuilder.oriented_box(b.rings[0]))).is_equal(row[3])
		var built := BuildingBuilder.build([b], {}, null, FacadeTiler.new([b]))
		var near: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
		var far: RoadMeshBuilder.ChunkTriangles = built["lod1"][Vector2i.ZERO]
		var permanent := BuildingBuilder.build_facade_chunk(Vector2i.ZERO, [b], {}, null, FacadeTiler.new([b]))
		assert_that(permanent[1].vertices).is_equal(far.vertices)
		for faces: RoadMeshBuilder.ChunkTriangles in [near, far]:
			_assert_roof_surface(BuildingBuilder.to_mesh(faces).surface_get_arrays(0), b.footprint_area(), label)
		_assert_roof_surface(FacadeTiler.pack_walls(permanent[1])[0], b.footprint_area(), label + " facade cache")


func test_porch_and_stoop_roofs_cover_the_landing_and_have_visible_undersides() -> void:
	for kind: String in ["detached", "terrace"]:
		var b := _house(kind, Vector2(4, 4), 10, 10)
		var entry := HouseBuilder.entry_for(b, [], [])
		var faces := RoadMeshBuilder.ChunkTriangles.new()
		HouseBuilder.entry_mesh(faces, entry)
		var depth := entry.depth if entry.porch else float(HouseBuilder.CONFIG.data["stoop_canopy_depth_m"])
		_assert_roof_surface(FacadeTiler.pack_walls(faces)[0], (entry.deck.y - entry.deck.x) * depth, kind + " canopy")
		if not entry.porch:
			var paint_colour := FacadeWindows.trim_colour("house", b.facade.variant)
			var bracket := false
			var head := HouseBuilder.canopy_lip(entry) + b.ground_y
			for i: int in range(faces.vertices.size()):
				if faces.colors[i] == paint_colour and faces.vertices[i].y < head - float(HouseBuilder.CONFIG.data["canopy_clearance_m"]):
					bracket = true
			assert_bool(bracket).is_true()


func test_house_posts_rails_and_window_frames_share_light_paint_in_cache() -> void:
	var minimum := float(FacadeWindows.STYLES.data["house"]["trim_min_luminance"])
	for material: String in ["brick", "wood"]:
		var b := _house("detached", Vector2(4, 4), 10, 10)
		b.material = material
		for variant: int in range(8):
			b.facade.variant = variant
			var tiler := FacadeTiler.new([b])
			BuildingBuilder.build([b], {}, null, tiler)
			var cells := FacadeTiler.pack_cells(tiler.chunks[Vector2i.ZERO])
			var batches: Dictionary = cells[Vector2i.ZERO]["batches"]
			var paint_colour := FacadeWindows.trim_colour("house", variant)
			assert_float(paint_colour.get_luminance()).is_greater_equal(minimum)
			var found := {}
			for name: String in batches:
				var role := KitPieces.role_of(name)
				if name != KitPieces.HOUSE_POST and name != KitPieces.HOUSE_RAIL and role != "window":
					continue
				var batch: Array = batches[name]
				var flags: int = batch[0]
				var buffer: PackedFloat32Array = batch[1]
				assert_bool((flags & FacadeTiler.BATCH_COLOURS) != 0).override_failure_message(name).is_true()
				if (flags & FacadeTiler.BATCH_COLOURS) == 0:
					continue
				for i: int in range(0, buffer.size(), FacadeTiler.batch_stride(flags)):
					var tint := Color(buffer[i + 12], buffer[i + 13], buffer[i + 14], buffer[i + 15])
					assert_float(tint.get_luminance()).override_failure_message(name).is_greater_equal(minimum)
					assert_that(tint).is_equal(paint_colour)
				found[role if role == "window" else name] = true
			assert_array(found.keys()).contains_exactly_in_any_order([KitPieces.HOUSE_POST, KitPieces.HOUSE_RAIL, "window"])


func _assert_roof_surface(arrays: Array, footprint: float, label: String) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var cover := 0.0
	var soffit := 0.0
	var slate := BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE
	for i: int in range(0, vertices.size(), 3):
		var cross := (vertices[i + 2] - vertices[i]).cross(vertices[i + 1] - vertices[i])
		if uv2s[i].x == slate:
			assert_float(cross.y).override_failure_message(label).is_greater(0.0)
			cover += cross.y * 0.5
		elif uv2s[i].x == BuildingBuilder.TRIM_UV2 and cross.y < 0.0:
			soffit -= cross.y * 0.5
		else:
			continue
		for j: int in range(i, i + 3):
			assert_float(normals[j].dot(cross.normalized())).override_failure_message(label).is_greater(0.999)
	assert_float(cover).override_failure_message(label).is_greater_equal(footprint - 0.001)
	assert_float(soffit).override_failure_message(label).is_greater_equal(footprint - 0.001)


func _house(kind: String, a: Vector2, width: float, depth: float) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.id = kind + str(a)
	b.kind = "house"
	b.height_m = 5.8
	b.rings = [PackedVector2Array([a, a + Vector2(width, 0), a + Vector2(width, depth), a + Vector2(0, depth)])]
	b.roof_vertices = b.rings[0]
	b.roof_triangles = PackedInt32Array([0, 1, 2, 0, 2, 3])
	b.facade = BuildingBuilder.fallback_facade(b)
	b.house = HouseBuilder.Hint.new()
	b.house.kind = kind
	b.house.storeys = 2.0
	b.house.setback_m = 7.0
	b.house.door = a + Vector2(width * 0.5, 0.0)
	b.entrance = BuildingBuilder.Entrance.new()
	b.entrance.point = b.house.door
	b.entrance.outward = Vector2.UP
	return b


func _form(b: BuildingBuilder.Building) -> HouseBuilder.Form:
	var box := BuildingBuilder.oriented_box(b.rings[0])
	return HouseBuilder.form_for(b, box, BuildingBuilder.roof_style_for(b, box))


func _pieces(tiler: FacadeTiler, role: String) -> Array[AABB]:
	var bounds: Array[AABB] = []
	for cells: Dictionary in tiler.chunks.values():
		for cell: FacadeTiler.Cell in cells.values():
			for name: String in cell.pieces:
				if KitPieces.role_of(name) == role:
					for at: Transform3D in cell.pieces[name]:
						bounds.append(at * KitPieces.get_piece(name).bounds)
	return bounds


func test_porch_boxes_become_one_outward_trimesh_per_chunk() -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.4), Vector3(3.0, 1.0, -2.0))
	var size := Vector3(2.0, 0.5, 1.5)
	var faces := MapPack.box_faces([[at, size]])
	assert_int(faces.size()).is_equal(36)
	var area := 0.0
	for i: int in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		var outward := (c - a).cross(b - a)
		assert_float(outward.dot((a + b + c) / 3.0 - at.origin)).is_greater(0.0)
		area += outward.length() * 0.5
	assert_float(area).is_equal_approx(2.0 * (size.x * size.y + size.y * size.z + size.x * size.z), 0.001)
	var parts := {"collision_meshes": [], "collision_boxes": [[at, size], [at.translated(Vector3.RIGHT * 4.0), size]]}
	MapPack.prepare_shapes(parts)
	assert_array(parts["collision_boxes"]).is_empty()
	assert_int(parts["shape_faces"].size()).is_equal(1)
	assert_int(parts["shape_faces"][0].size()).is_equal(72)


func test_a_refused_cottage_reports_its_full_wall_height_to_cut_caps_and_neighbours() -> void:
	var b := _house("cottage", Vector2(4, 4), 22, 20)
	b.rings.append(PackedVector2Array([Vector2(8, 8), Vector2(8, 10), Vector2(10, 10), Vector2(10, 8)]))
	var form := _form(b)
	assert_float(form.eave_y).is_equal_approx(b.ground_y + b.height_m, 0.001)
	assert_float(HouseBuilder.eave_of(b)).is_equal_approx(form.eave_y, 0.001)
	assert_float(HouseBuilder.wall_top(b)).is_less(form.eave_y)
	var pitched := _house("detached", Vector2(40, 4), 10, 10)
	assert_float(HouseBuilder.eave_of(pitched)).is_equal_approx(_form(pitched).eave_y, 0.001)


func test_the_porch_canopy_slopes_from_the_wall_to_its_lip() -> void:
	for kind: String in ["detached", "terrace"]:
		var b := _house(kind, Vector2(4, 4), 10, 10)
		var entry := HouseBuilder.entry_for(b, [], [])
		var depth := entry.depth if entry.porch else float(HouseBuilder.CONFIG.data["stoop_canopy_depth_m"])
		var lip := HouseBuilder.canopy_lip(entry)
		assert_float(HouseBuilder.canopy_height_at(entry, depth)).is_equal_approx(lip, 0.0001)
		assert_float(HouseBuilder.canopy_height_at(entry, 0.0)).is_greater(lip)
		var near := HouseBuilder.canopy_height_at(entry, 0.2)
		assert_float(near).is_less(HouseBuilder.canopy_height_at(entry, 0.0))
		assert_float(near).is_greater(lip)
