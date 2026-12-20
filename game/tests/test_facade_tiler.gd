extends GdUnitTestSuite
## Kit layout, generated wall LODs and the proving-ground runtime coverage.


func test_short_walls_keep_trim_and_add_a_window_at_the_configured_threshold() -> void:
	for width: float in [1.0, 1.4]:
		var b := _box("narrow", Vector2(4, 10), width, 8.0)
		var tiler := FacadeTiler.new([b])
		var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
		var rows := _pieces(tiler)
		assert_int(layout.levels).is_equal(4)
		assert_int(FacadeTiler.bay_count(width)).is_equal(1)
		var cornices := _by_role(rows, "cornice").filter(func(row: Dictionary) -> bool:
			var at: Transform3D = row["at"]
			return at.basis.z.normalized().is_equal_approx(Vector3.FORWARD) and at.origin.z > 9.9)
		assert_int(cornices.size()).is_equal(1)
		var at: Transform3D = cornices[0]["at"]
		assert_float(at.basis.x.length() * KitPieces.get_piece(cornices[0]["name"]).dims.x).is_equal_approx(width, 0.001)
		assert_int(_by_role(rows, "corner_outer").size()).is_equal(16)
		assert_int(_facing(rows, 10.0, Vector2(0, -1), "window", 0.0).size()).is_equal(0 if width < 1.2 else 1)
		assert_bool(rows.any(func(row: Dictionary) -> bool: return row["role"] == "wall")).is_false()


func test_storefront_glazing_frames_and_door_gap() -> void:
	var b := _box("shop", Vector2(10, 10), 14.0, 8.0)
	b.facade.style = "brick_row"
	_entrance(b, 0, Vector2(16.1, 10), Vector2(0, -1))
	b.reserved = [_span(0, 0.0, 12.2, "storefront"), _span(0, 5.5, 6.7, "entrance"),
		_span(0, 12.2, 14.0, "garage_portal")]
	var tiler := FacadeTiler.new([b])
	var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
	var faces := layout.details
	var glass := _shop_faces(faces, b)
	assert_int(glass.size()).is_equal(6)
	var starts: Array[float] = []
	for pane: Rect2 in glass:
		starts.append(pane.position.x)
		assert_bool(pane.end.x <= 15.5 or pane.position.x >= 16.7).is_true()
		assert_float(pane.position.y).is_equal_approx(0.5, 0.001)
		assert_float(pane.end.y).is_equal_approx(FacadeTiler.fascia_heights(b).x, 0.001)
		assert_float(pane.size.x + float(FacadeTiler.CONFIG.data["storefront"]["mullion_width_m"])).is_between(1.5, 2.0)
	assert_float(starts[1] - starts[0]).is_equal_approx(starts[2] - starts[1], 0.001)
	var fascia := false
	var kick := false
	var mullion := false
	for i: int in range(0, faces.vertices.size(), 3):
		if int(faces.uv2s[i].x) != BuildingBuilder.KIT_TRIM_FLAG + 2:
			continue
		var a := faces.vertices[i]
		var c := faces.vertices[i + 2]
		var bottom := minf(a.y, c.y)
		var top := maxf(a.y, c.y)
		fascia = fascia or (is_equal_approx(bottom, FacadeTiler.fascia_heights(b).x)
			and is_equal_approx(top, 3.0) and is_equal_approx(absf(a.x - c.x), 12.2))
		kick = kick or (is_zero_approx(bottom) and is_equal_approx(top, 0.5))
		mullion = mullion or (is_equal_approx(bottom, 0.5) and is_equal_approx(top, FacadeTiler.fascia_heights(b).x)
			and is_equal_approx(absf(a.x - c.x), 0.07))
	assert_bool(fascia and kick and mullion).is_true()
	var rows := _pieces(tiler)
	for role: String in ["door", "door_frame"]:
		var placements := _by_role(rows, role)
		assert_int(placements.size()).is_equal(1)
		var p := _bottom_centre(placements[0])
		assert_float(p.x).is_equal_approx(b.entrance.point.x, 0.01)
		assert_float(p.y).is_equal_approx(b.ground_y, 0.01)
	assert_int(_facing(rows, 24.0, Vector2.RIGHT, "window", 3.0).size()).is_greater(0)


func test_tertiary_frontage_between_party_walls_gets_a_storefront() -> void:
	var b := _box("middle", Vector2(10, 10), 12.0, 8.0)
	var left := _box("left", Vector2(0, 10), 10.0, 8.0)
	var right := _box("right", Vector2(22, 10), 10.0, 8.0)
	var street := RoadGraph.RoadEdge.new()
	street.polyline = PackedVector3Array([Vector3(0, 0, 5), Vector3(32, 0, 5)])
	street.road_class = "tertiary"
	var roads := RoadGraph.new()
	roads.edges["street"] = street
	var tiler := FacadeTiler.new([b, left, right], roads)
	var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
	assert_int(_shop_faces(layout.details, b).size()).is_equal(6)
	for row: Dictionary in _by_role(_pieces(tiler), "window"):
		var p := _bottom_centre(row)
		assert_bool(is_zero_approx(p.y) and (absf(p.x - 10.0) < 0.2 or absf(p.x - 22.0) < 0.2)).is_false()


func _shop_faces(faces: RoadMeshBuilder.ChunkTriangles, b: BuildingBuilder.Building) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var frontage := b.rings[0][0].y
	for i: int in range(0, faces.vertices.size(), 3):
		if int(faces.uv2s[i].x) != FacadeWindows.PANE_FLAG + BuildingBuilder.FACADE_STYLES[b.facade.style] + FacadeWindows.SHOP * FacadeWindows.KIND_STRIDE:
			continue
		var uv := faces.uvs.slice(i, i + 3)
		if not Vector2.ZERO in uv or not Vector2.RIGHT in uv:
			continue  # The first triangle contains both bottom corners.
		var a := faces.vertices[i]
		var c := faces.vertices[i + 2]
		var normal := (c - a).cross(faces.vertices[i + 1] - a).normalized()
		assert_that(normal).is_equal(Vector3.FORWARD)
		assert_float(a.z).is_equal_approx(frontage - float(FacadeTiler.CONFIG.data["storefront"]["glass_depth_m"]), 0.01)
		var corner := faces.vertices[i + 1]
		var lo := a.min(c).min(corner)
		var hi := a.max(c).max(corner)
		result.append(Rect2(Vector2(lo.x, lo.y), Vector2(hi.x - lo.x, hi.y - lo.y)))
	return result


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


func test_courtyard_uses_kit_walls_and_permanent_panes_without_relief() -> void:
	var b := _box("courtyard", Vector2(10, 10), 12.0, 12.0)
	b.rings.append(PackedVector2Array([Vector2(13, 13), Vector2(13, 19), Vector2(19, 19), Vector2(19, 13)]))
	b.roof_vertices = PackedVector2Array()
	b.roof_triangles = PackedInt32Array()
	var tiler := FacadeTiler.new([b])
	var built := BuildingBuilder.build([b], {}, null, tiler)
	var faces: RoadMeshBuilder.ChunkTriangles = built["lod0"][Vector2i.ZERO]
	var panes := 0
	var walls := 0
	var wall_flag := BuildingBuilder.KIT_WALL_FLAG + FacadeTiler.wall_texture(b.facade)
	for i: int in range(0, faces.vertices.size(), 3):
		var a := faces.vertices[i]
		var c := faces.vertices[i + 2]
		var normal := (c - a).cross(faces.vertices[i + 1] - a).normalized()
		if absf(a.x - 13.0) > 0.05 or not normal.is_equal_approx(Vector3.RIGHT):
			continue
		if int(faces.uv2s[i].x) == wall_flag:
			walls += 1
		elif int(faces.uv2s[i].x) >= FacadeWindows.PANE_FLAG:
			panes += 1
	assert_int(walls).is_greater(0)
	assert_int(panes).is_greater(0)
	for row: Dictionary in _by_role(_pieces(tiler), "window"):
		var p := _bottom_centre(row)
		assert_bool(Rect2(13, 13, 6, 6).has_point(Vector2(p.x, p.z))).is_false()


func test_short_neighbour_only_blocks_shared_windows_and_corners_below_its_roof() -> void:
	var b := _box("tall", Vector2(10, 10), 12.0, 8.0)
	var short := _box("short", Vector2(22, 10), 12.0, 8.0)
	short.height_m = 3.0
	short.levels = 1.0
	var tiler := FacadeTiler.new([b, short])
	var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
	var rows := _pieces(tiler)
	for floor_y: float in [0.0, 3.0, 6.0, 9.0]:
		var windows := _facing(rows, 22.0, Vector2.RIGHT, "window", floor_y)
		if floor_y == 0.0:
			assert_int(windows.size()).is_equal(0)
		else:
			assert_int(windows.size()).is_greater(0)
	var cornice_y := b.height_m - float(FacadeTiler.CONFIG.data["cornice_height_m"])
	assert_int(_facing(rows, 22.0, Vector2.RIGHT, "cornice", cornice_y).size()).is_greater(0)
	var shared_corners := 0
	for row: Dictionary in _by_role(rows, "corner_outer"):
		var centre := _bottom_centre(row)
		if is_equal_approx(centre.x, 22.0):
			assert_float(centre.y).is_greater_equal(3.0)
			shared_corners += 1
	assert_int(shared_corners).is_equal(6)
	var shared_panes := 0
	for vertex: Vector3 in layout.details.vertices:
		if absf(vertex.x - 22.0) < 0.05 and vertex.z > 10.05 and vertex.z < 17.95:
			assert_float(vertex.y).is_greater(3.0)
			shared_panes += 1
	assert_int(shared_panes).is_greater(0)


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
		FacadeTiler.add_to_chunk(a, cells, preset)
		FacadeTiler.add_to_chunk(copy, next.chunks[Vector2i.ZERO], preset)
		var root := a.get_node("facade_kit")
		var twin := copy.get_node("facade_kit")
		for node: Node in root.get_children():
			if node is MultiMeshInstance3D:
				var batch := node as MultiMeshInstance3D
				assert_float(batch.visibility_range_end).is_equal(float(preset["facade_lod0_m"]))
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


func test_streamer_keeps_permanent_walls_and_streams_relief_in_range() -> void:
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
	var generated := chunk.get_node("buildings_lod1") as MeshInstance3D
	var wall_mesh := generated.mesh
	var near_point := pack.facade_bounds[coord].get_center()
	var close := Vector3(near_point.x, 0, near_point.y)
	var distant := centre + Vector3.RIGHT * 550.0
	streamer.anchors = PackedVector3Array([distant])
	streamer.update()
	assert_bool(pack.facade_chunks.has(coord)).is_true()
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
	assert_bool(generated.visible).is_true()
	streamer.anchors = PackedVector3Array([distant])
	streamer.update()
	assert_object(chunk.get_node_or_null("facade_kit")).is_null()
	assert_bool(generated.visible).is_true()
	assert_object(generated.mesh).is_same(wall_mesh)
	streamer.anchors = PackedVector3Array([close])
	streamer.update()
	assert_object(pack.facade_layout(coord)).is_same(cached)
	await get_tree().process_frame


func test_flat_window_triangles_match_kit_pane_positions_and_shader_inputs() -> void:
	var b := _box("window", Vector2(10, 10), 12.0, 8.0)
	b.facade.variant = 4095
	b.facade.style = "apartment_block"
	var tiler := FacadeTiler.new([b])
	var layout := tiler.dress(b, Vector2i.ZERO, [], [], false)
	var faces := layout.details
	var triangle := 0
	for cell: FacadeTiler.Cell in tiler.chunks[Vector2i.ZERO].values():
		for name: String in cell.window_data:
			var piece := KitPieces.get_piece(name)
			if piece.glass_faces.is_empty():
				continue
			var glass_points: PackedVector3Array = piece.glass_faces[Mesh.ARRAY_VERTEX]
			var glass_uv: PackedVector2Array = piece.glass_faces[Mesh.ARRAY_TEX_UV]
			var indices: PackedInt32Array = piece.glass_faces[Mesh.ARRAY_INDEX]
			for i: int in range(cell.window_data[name].size()):
				var window: Color = cell.window_data[name][i]
				var at: Transform3D = cell.pieces[name][i]
				var pane_start := at * glass_points[indices[0]]
				var outward := at.basis.z.normalized()
				var candidates := PackedInt32Array()
				for f: int in range(0, faces.vertices.size(), 3):
					var data := faces.colors[f]
					var storey := roundi(data.r * 255) + 256 * roundi(data.g * 255)
					var bay := roundi(data.b * 255) + 256 * roundi(data.a * 255)
					if storey == int(window.g) and bay == int(window.b):
						candidates.append(f)
				assert_int(candidates.size()).is_equal(indices.size() / 3)
				var first := candidates[0]
				var delta := pane_start - faces.vertices[first]
				assert_float(delta.cross(outward).length()).is_equal_approx(0.0, 0.001)
				assert_float(delta.dot(outward)).is_greater(0.0)
				for j: int in range(indices.size()):
					var f := first + j
					var k := indices[j]
					assert_float((at * glass_points[k] - faces.vertices[f]).cross(outward).length()).is_equal_approx(0.0, 0.001)
					assert_that(faces.uvs[f]).is_equal(glass_uv[k])
					assert_that(faces.uv2s[f]).is_equal(Vector2(FacadeWindows.PANE_FLAG + window.a, window.r))
				triangle += candidates.size()
	assert_int(triangle * 3).is_equal(faces.vertices.size())
	assert_int(triangle).is_greater(0)


func test_required_batches_survive_a_dense_cell_with_no_optional_slots() -> void:
	var buildings: Array[BuildingBuilder.Building] = []
	for i: int in range(8):
		var a := Vector2(3 + 14 * (i % 4), 3 + 20 * floori(i / 4.0))
		var b := _box(str(i), a, 10, 9)
		b.facade.style = ["brick_row", "office_precast", "industrial", "stone_heritage"][i % 4]
		_entrance(b, 0, a + Vector2(5, 0), Vector2(0, -1))
		buildings.append(b)
	var capped := FacadeTiler.new(buildings)
	capped.optional_batch_limit = 0
	BuildingBuilder.build(buildings, {}, null, capped)
	var uncapped := FacadeTiler.new(buildings)
	BuildingBuilder.build(buildings, {}, null, uncapped)
	var required := _pieces(uncapped).filter(func(row: Dictionary) -> bool:
		return row["role"] in ["window", "window_wide", "door", "door_frame"])
	var rows := _pieces(capped)
	assert_int(_by_role(rows, "door").size()).is_equal(buildings.size())
	assert_int(_by_role(rows, "door_frame").size()).is_equal(buildings.size())
	assert_int(_by_role(rows, "window").size()).is_greater(0)
	assert_int(rows.size()).is_equal(required.size())
	assert_array(rows).contains_exactly_in_any_order(required)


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
			var optional := 0
			for name: String in models:
				if _role(name) not in ["window", "window_wide", "door", "door_frame"]:
					optional += 1
				var batch: Array = models[name]
				var count := int(batch[1].size() / float(FacadeTiler.batch_stride(batch[0])))
				pieces += count
				if _role(name) == "door":
					doors += count
				if _role(name) == "door_frame":
					frames += count
			peak = maxi(peak, optional)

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
	print("Proving ground facades: %d pieces, %d doors, %d frames, %d batches, %d optional batches/cell max" % [pieces, doors, frames, batches, peak])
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
			if absf(coordinate - plane) < 0.5 and is_equal_approx(at.origin.y, bottom):
				matches.append(row)
	return matches


func _bottom_centre(row: Dictionary) -> Vector3:
	var piece := KitPieces.get_piece(row["name"])
	var centre := piece.bounds.get_center()
	var at: Transform3D = row["at"]
	return at * Vector3(centre.x, piece.bounds.position.y, centre.z)
