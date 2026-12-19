extends GdUnitTestSuite
## Kit layout, generated wall LODs and the proving-ground runtime coverage.


func test_wall_bays_and_storey_height() -> void:
	for example: Vector2 in [Vector2(10, 5), Vector2(9, 4), Vector2(1.5, 0)]:
		var b := _box("bays", Vector2(4, 10), example.x, 8.0)
		var tiler := FacadeTiler.new([b])
		var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
		assert_int(FacadeTiler.bay_count(example.x)).is_equal(int(example.y))
		var rows := _pieces(tiler)
		var front := _facing(rows, b.rings[0][0].y, Vector2(0, -1), "wall", 0.0)
		front.append_array(_facing(rows, b.rings[0][0].y, Vector2(0, -1), "window", 0.0))
		assert_int(front.size()).is_equal(int(example.y))
		for instance: Dictionary in front:
			var piece := KitPieces.get_piece(instance["name"])
			var at: Transform3D = instance["at"]
			assert_float(at.basis.x.length() * piece.dims.x).is_equal_approx(example.x / example.y, 0.001)
			assert_float(at.basis.y.length() * piece.dims.y).is_equal_approx(3.0, 0.001)
		assert_int(layout.levels).is_equal(4)
		assert_int(FacadeTiler.storey_count(12.0, 4.0)).is_equal(4)


func test_openings_and_partial_party_wall() -> void:
	var b := _box("shop", Vector2(10, 10), 12.0, 8.0)
	_entrance(b, 0, Vector2(12.7, 10), Vector2(0, -1))
	b.reserved = [_span(0, 2.1, 3.3, "entrance"), _span(0, 3.3, 7.3, "storefront"),
		_span(0, 8.0, 12.0, "garage_portal")]
	var next := _box("neighbour", Vector2(22.4, 10), 5.0, 5.0)
	next.facade.style = "house"
	var buildings: Array[BuildingBuilder.Building] = [b, next]
	var tiler := FacadeTiler.new(buildings)
	var built := BuildingBuilder.build(buildings, {}, null, tiler)
	var original := BuildingBuilder.build(buildings)
	var collision: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
	var original_collision: RoadMeshBuilder.ChunkTriangles = original["lod0"][Vector2i.ZERO]
	assert_that(collision.vertices).is_equal(original_collision.vertices)

	var rows := _pieces(tiler)
	for role: String in ["door", "door_frame"]:
		var placements := _by_role(rows, role)
		assert_int(placements.size()).is_equal(1)
		var at: Transform3D = placements[0]["at"]
		var point := _bottom_centre(placements[0])
		assert_float(Vector2(point.x, point.z).distance_to(b.entrance.point)).is_less(0.05)
		assert_float(at.basis.z.normalized().dot(Vector3(0, 0, -1))).is_greater(0.999)
		assert_float(at.basis.determinant()).is_greater(0.0)
	var shops := _by_role(rows, "shop")
	assert_int(shops.size()).is_equal(2)
	for cell: FacadeTiler.Cell in tiler.chunks[Vector2i.ZERO].values():
		for name: String in cell.window_data:
			if _role(name) == "shop":
				for data: Color in cell.window_data[name]:
					assert_int(floori(data.a / FacadeWindows.KIND_STRIDE)).is_equal(FacadeWindows.SHOP)
	for shop: Dictionary in shops:
		var p := _bottom_centre(shop)
		assert_float(p.x).is_between(13.3, 17.3)
		assert_float(p.y).is_equal_approx(0.0, 0.001)
	for row: Dictionary in rows:
		var p := _bottom_centre(row)
		var at: Transform3D = row["at"]
		if is_zero_approx(p.y) and at.basis.z.normalized().is_equal_approx(Vector3.FORWARD):
			assert_bool(p.x > 18.0 and p.x < 22.0).is_false()
		if at.basis.z.normalized().is_equal_approx(Vector3.RIGHT) and p.z < 15.0:
			assert_bool(row["role"] in ["window", "window_wide", "door", "door_frame"]).is_false()
	assert_int(_facing(rows, 22.0, Vector2.RIGHT, "wall", 3.0).size()).is_greater(0)


func test_a_shared_wall_rejects_an_entrance_and_a_house_keeps_its_extrusion() -> void:
	var b := _box("attached", Vector2(4, 10), 12.0, 8.0)
	_entrance(b, 1, Vector2(16, 14), Vector2.RIGHT)
	var house := _box("house", Vector2(16.4, 10), 12.0, 8.0)
	house.facade.style = "house"
	_entrance(house, 0, Vector2(20, 10), Vector2(0, -1))
	var tiler := FacadeTiler.new([b, house])
	var built := BuildingBuilder.build([b, house], {}, null, tiler)
	assert_bool(_by_role(_pieces(tiler), "door").is_empty()).is_true()
	var house_only := FacadeTiler.new([house])
	BuildingBuilder.build([house], {}, null, house_only)
	assert_bool(house_only.chunks.is_empty()).is_true()
	assert_bool(built["lod0"].has(Vector2i.ZERO)).is_true()


func test_chunk_batches_and_lod_ranges_are_deterministic() -> void:
	var b := _box("long", Vector2(60, 10), 12.0, 8.0)
	_entrance(b, 0, Vector2(65, 10), Vector2(0, -1))
	var tiler := FacadeTiler.new([b])
	BuildingBuilder.build([b], {}, null, tiler)
	var next := FacadeTiler.new([b])
	BuildingBuilder.build([b], {}, null, next)
	var cells: Dictionary = tiler.chunks[Vector2i.ZERO]
	assert_int(cells.size()).is_equal(2)
	for coord: Vector2i in cells:
		var cell: FacadeTiler.Cell = cells[coord]
		var rebuilt: FacadeTiler.Cell = next.chunks[Vector2i.ZERO][coord]
		assert_that(cell.pieces).is_equal(rebuilt.pieces)
		assert_that(cell.window_data).is_equal(rebuilt.window_data)
		assert_that(cell.trim_data).is_equal(rebuilt.trim_data)
	for preset_name: String in ["deck", "high"]:
		var preset: Dictionary = FacadeTiler.PRESETS.data[preset_name]
		var a := auto_free(Node3D.new()) as Node3D
		var copy := auto_free(Node3D.new()) as Node3D
		FacadeTiler.add_to_chunk(a, cells, BuildingBuilder.material(), 600.0, preset)
		FacadeTiler.add_to_chunk(copy, next.chunks[Vector2i.ZERO], BuildingBuilder.material(), 600.0, preset)
		var root := a.get_node("facade_kit")
		var twin := copy.get_node("facade_kit")
		var distances := {}
		for node: Node in root.get_children():
			if node is MeshInstance3D:
				var extrusion := node as MeshInstance3D
				distances[extrusion.custom_aabb] = extrusion.visibility_range_begin
				assert_float(extrusion.visibility_range_begin_margin).is_equal(float(preset["facade_fade_m"]))
		for node: Node in root.get_children():
			if node is MultiMeshInstance3D:
				var batch := node as MultiMeshInstance3D
				assert_float(batch.visibility_range_end).is_equal(float(preset["facade_lod0_m"]))
				assert_float(batch.visibility_range_end).is_equal(distances[batch.custom_aabb])
				assert_float(batch.visibility_range_end_margin).is_equal(float(preset["facade_fade_m"]))
				var twin_batch := twin.get_node(NodePath(batch.name)) as MultiMeshInstance3D
				assert_that(batch.multimesh.buffer).is_equal(twin_batch.multimesh.buffer)
				assert_bool(batch.multimesh.use_custom_data).is_equal(twin_batch.multimesh.use_custom_data)
				if String(batch.name).begins_with("DoorFrame_Trim"):
					assert_bool(batch.multimesh.use_colors).is_true()
				if batch.multimesh.use_custom_data:
					assert_that(batch.multimesh.get_instance_custom_data(0)).is_equal(
						twin_batch.multimesh.get_instance_custom_data(0))
		MapPack.downgrade_chunk(a)
		await get_tree().process_frame
		assert_object(a.get_node_or_null("facade_kit")).is_null()


func test_streamer_tiles_only_in_range_and_reuses_the_layout() -> void:
	var pack := MapPack.new()
	assert_bool(pack.load(PackLocator.find_pack("code430.proving-ground"))).is_true()
	assert_bool(pack.facade_chunks.is_empty()).is_true()
	var coord := Vector2i(2, 1) # Park Road shop and surrounding blocks.
	var entry: Dictionary = {}
	for item: Dictionary in pack.terrain_index["chunks"]:
		if Vector2i(item["cx"], item["cz"]) == coord:
			entry = item
			break
	assert_bool(pack.facade_bounds.has(coord)).is_true()
	assert_bool(entry.is_empty()).is_false()
	var world := auto_free(Node3D.new()) as Node3D
	var streamer := ChunkStreamer.new()
	world.add_child(streamer)
	add_child(world)
	streamer.set_process(false)
	streamer.threaded = false
	streamer.setup(pack, world)
	streamer.set("_entries", {coord: entry})
	var chunk_size := RoadGeometry.CHUNK_SIZE_M
	var centre := Vector3((coord.x + 0.5) * chunk_size, 0.0, (coord.y + 0.5) * chunk_size)
	assert_int(streamer.build_now(centre, 1.0)).is_equal(1)
	var chunk := world.get_node("chunk_%d_%d" % [coord.x, coord.y])
	var generated := chunk.get_node("buildings_lod0") as MeshInstance3D
	var near_point := pack.facade_bounds[coord].get_center()
	var close := Vector3(near_point.x, 0, near_point.y)
	var distant := centre + Vector3.RIGHT * 550.0
	streamer.anchors = PackedVector3Array([distant])
	streamer.update()
	assert_bool(pack.facade_chunks.is_empty()).is_true()
	assert_object(chunk.get_node_or_null("facade_kit")).is_null()
	streamer.anchors = PackedVector3Array([close])
	streamer.update()
	assert_bool(generated.visible).is_true()
	assert_bool(pack.facade_chunks.has(coord)).is_true()
	var cached := pack.facade_layout(coord)
	var root := chunk.get_node("facade_kit") as Node3D
	assert_bool(root.visible).is_false()
	streamer.call("_install_facade_parts", Time.get_ticks_usec() - 1, false)
	assert_int(root.get_child_count()).is_equal(0)
	streamer.update()
	assert_bool(root.visible).is_false()
	assert_bool(root.get_child_count() <= int(FacadeTiler.CONFIG.data["attach_per_frame"])).is_true()
	for i: int in range(150):
		streamer.update()
		if root.visible:
			break
	assert_bool(root.visible).is_true()
	assert_bool(generated.visible).is_false()
	streamer.anchors = PackedVector3Array([distant])
	streamer.update()
	assert_object(chunk.get_node_or_null("facade_kit")).is_null()
	var distant_facade := chunk.get_node("facade_extrusion") as Node3D
	assert_bool(distant_facade.visible).is_true()
	for item: Node in distant_facade.get_children():
		assert_bool(item is MultiMeshInstance3D).is_false()
	streamer.anchors = PackedVector3Array([close])
	streamer.update()
	assert_object(pack.facade_layout(coord)).is_same(cached)
	await get_tree().process_frame


func test_split_extrusion_uses_the_same_seed_floor_and_bay_as_the_glass() -> void:
	var b := _box("window", Vector2(10, 10), 12.0, 8.0)
	b.facade.variant = 4095
	var tiler := FacadeTiler.new([b])
	var built := BuildingBuilder.build([b], {}, null, tiler)
	assert_bool(built["facade_base"].has(Vector2i.ZERO)).is_true()
	for cell: FacadeTiler.Cell in tiler.chunks[Vector2i.ZERO].values():
		var faces := cell.fallback
		for name: String in cell.window_data:
			if _role(name) != "window":
				continue
			for window: Color in cell.window_data[name]:
				var at: int = cell.window_data[name].find(window)
				var transform: Transform3D = cell.pieces[name][at]
				var z := transform.origin.z
				var matches := false
				for i: int in range(0, faces.vertices.size(), 3):
					var profile := roundi(faces.uv2s[i].x) - BuildingBuilder.PANEL_FLAG
					if profile != int(window.a) or absf(faces.vertices[i].z - z) > 0.01:
						continue
					var bay := floori(faces.uvs[i].x + 0.001)
					var storey := floori(faces.uvs[i].y + 0.001)
					if bay == int(window.b) and storey == int(window.g):
						var seed := roundi(faces.uv2s[i].y * FacadeWindows.SEED_COUNT)
						assert_int(seed).is_equal(int(window.r))
						matches = true
						break
				# Use one frontage-facing physical pane to check the emitted render attributes.
				if absf(transform.basis.z.z) > 0.9 and matches:
					return
	fail("No generated window panel matched its kit pane")


func test_proving_ground_has_one_kit_door_and_frame_per_non_house_entrance() -> void:
	var pack := MapPack.new()
	assert_bool(pack.load(PackLocator.find_pack("code430.proving-ground"))).is_true()
	var pieces := 0
	var doors := 0
	var frames := 0
	var batches := 0
	var peak := 0
	assert_bool(pack.facade_chunks.is_empty()).is_true()
	for coord: Vector2i in pack.facade_bounds:
		var cells: Dictionary = pack.facade_layout(coord).cells
		for cell: Dictionary in cells.values():
			var models: Dictionary = cell["batches"]
			batches += models.size()
			peak = maxi(peak, models.size())
			for name: String in models:
				var batch: Array = models[name]
				var count := int(batch[1].size() / float(FacadeTiler.batch_stride(batch[0])))
				pieces += count
				if _role(name) == "door":
					doors += count
				if _role(name) == "door_frame":
					frames += count

	var expected := 0
	for b: BuildingBuilder.Building in pack.buildings:
		if b.facade.style == "house" or b.entrance == null:
			continue
		expected += 1
		var coord := RoadGeometry.chunk_of(Vector3(b.centroid().x, 0, b.centroid().y))
		var matches := {"door": 0, "door_frame": 0}
		var layout: MapPack.FacadeChunk = pack.facade_chunks.get(coord)
		var cells: Dictionary = layout.cells if layout != null else {}
		for cell: Dictionary in cells.values():
			var models: Dictionary = cell["batches"]
			for name: String in models:
				var role := _role(name)
				if not matches.has(role):
					continue
				var batch: Array = models[name]
				var buffer: PackedFloat32Array = batch[1]
				for i: int in range(0, buffer.size(), FacadeTiler.batch_stride(batch[0])):
					var at := Transform3D(
						Vector3(buffer[i], buffer[i + 4], buffer[i + 8]),
						Vector3(buffer[i + 1], buffer[i + 5], buffer[i + 9]),
						Vector3(buffer[i + 2], buffer[i + 6], buffer[i + 10]),
						Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11]))
					var p := _bottom_centre({"name": name, "at": at})
					if Vector2(p.x, p.z).distance_to(b.entrance.point) < 0.05 and absf(p.y - b.ground_y) < 0.05:
						var facing := Vector2(at.basis.z.x, at.basis.z.z).normalized()
						if facing.dot(b.entrance.outward) > 0.999:
							matches[role] += 1
		assert_int(matches["door"]).override_failure_message("%s door at %s" % [b.id, b.entrance.point]).is_equal(1)
		assert_int(matches["door_frame"]).override_failure_message("%s frame at %s" % [b.id, b.entrance.point]).is_equal(1)
	print("Proving ground facades: %d pieces, %d doors, %d frames, %d batches, %d batches/cell max" % [pieces, doors, frames, batches, peak])
	assert_int(expected).is_greater(0)
	assert_int(doors).is_equal(expected)
	assert_int(frames).is_equal(expected)
	assert_bool(peak <= int(FacadeTiler.CONFIG.data["batches_per_cell"])).is_true()


func _box(id: String, a: Vector2, width: float, depth: float) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.id = id
	b.kind = "office"
	b.roof_shape = "flat"
	b.height_m = 12.0
	b.levels = 4
	b.rings = [PackedVector2Array([a, a + Vector2(width, 0), a + Vector2(width, depth), a + Vector2(0, depth)])]
	b.roof_vertices = b.rings[0]
	b.roof_triangles = PackedInt32Array([0, 1, 2, 0, 2, 3])
	b.facade = BuildingBuilder.Facade.new()
	b.facade.style = "office_precast"
	return b


func _entrance(b: BuildingBuilder.Building, edge: int, point: Vector2, outward: Vector2) -> void:
	b.entrance = BuildingBuilder.Entrance.new()
	b.entrance.edge = edge
	b.entrance.point = point
	b.entrance.outward = outward


func _span(edge: int, lo: float, hi: float, kind: String) -> BuildingBuilder.ReservedSpan:
	var span := BuildingBuilder.ReservedSpan.new()
	span.edge = edge
	span.from_m = lo
	span.to_m = hi
	span.kind = kind
	return span


func _pieces(tiler: FacadeTiler) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for cells: Dictionary in tiler.chunks.values():
		for cell: FacadeTiler.Cell in cells.values():
			for name: String in cell.pieces:
				for at: Transform3D in cell.pieces[name]:
					rows.append({"name": name, "role": _role(name), "at": at})
	return rows


func _role(name: String) -> String:
	return KitPieces.MANIFEST.data[name]["role"]


func _by_role(rows: Array[Dictionary], role: String) -> Array[Dictionary]:
	var matches: Array[Dictionary] = []
	for row: Dictionary in rows:
		if row["role"] == role:
			matches.append(row)
	return matches


func _facing(rows: Array[Dictionary], plane: float, outward: Vector2, role: String, bottom: float) -> Array[Dictionary]:
	var matches: Array[Dictionary] = []
	for row: Dictionary in _by_role(rows, role):
		var at: Transform3D = row["at"]
		var position := _bottom_centre(row)
		if Vector2(at.basis.z.x, at.basis.z.z).normalized().is_equal_approx(outward):
			var coordinate := position.x if outward.x != 0.0 else position.z
			if absf(coordinate - plane) < 0.5 and is_equal_approx(position.y, bottom):
				matches.append(row)
	return matches


func _bottom_centre(row: Dictionary) -> Vector3:
	var piece := KitPieces.get_piece(row["name"])
	var centre := piece.bounds.get_center()
	var at: Transform3D = row["at"]
	return at * Vector3(centre.x, piece.bounds.position.y, centre.z)
