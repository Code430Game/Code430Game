extends GdUnitTestSuite
## Kit models and impostors, seasonal swaps, per-chunk caps, street-tree collision and map areas.

const PACK_ID := "code430.ottawa-centretown"


func test_archetypes_use_kit_models_and_keep_the_impostor() -> void:
	for archetype: String in TreeMeshes.ARCHETYPES:
		var impostor := TreeMeshes.mesh(archetype, 1)
		assert_int(TreeMeshes.triangles(impostor)).is_less_equal(30)
		assert_bool(impostor.resource_path.begins_with("res://assets/vegetation/kit/")).is_false()
		var models := TreeMeshes.models(archetype)
		assert_int(models.size()).is_greater(1)
		for i in range(models.size()):
			var dry := TreeMeshes.mesh(archetype, 0, false, i)
			var snow := TreeMeshes.mesh(archetype, 0, true, i)
			assert_str(dry.resource_path).starts_with("res://assets/vegetation/kit/%s.glb" % models[i])
			assert_str(snow.resource_path).starts_with("res://assets/vegetation/kit/%s_snow.glb" % models[i])
			assert_int(dry.get_surface_count()).is_equal(1)
			assert_int(TreeMeshes.triangles(dry)).is_greater(TreeMeshes.triangles(impostor))
			var bounds := dry.get_aabb()
			var winter := snow.get_aabb()
			assert_float(bounds.position.y).is_equal_approx(0.0, 0.01)
			assert_float(bounds.size.y).is_equal_approx(1.0, 0.01)
			for axis in range(3):
				var tolerance: float = bounds.size[axis] * 0.05
				assert_float(winter.position[axis]).is_equal_approx(bounds.position[axis], tolerance)
				assert_float(winter.end[axis]).is_equal_approx(bounds.end[axis], tolerance)


func test_both_presets_declare_vegetation() -> void:
	var presets := Settings.load_presets(Settings.PRESETS_PATH)
	for name: String in ["deck", "high"]:
		for key in ["vegetation_trees_per_chunk", "vegetation_bushes_per_chunk", "vegetation_lod0_m", "vegetation_lod_bias", "vegetation_sway"]:
			assert_bool((presets[name] as Dictionary).has(key)).override_failure_message("%s lacks %s" % [name, key]).is_true()
	assert_bool(presets["deck"]["vegetation_sway"]).is_false()
	assert_bool(presets["high"]["vegetation_sway"]).is_true()


func test_a_cap_keeps_mapped_trees_before_scattered_ones() -> void:
	var by_chunk := VegetationBuilder.load_by_chunk(PackLocator.find_pack(PACK_ID), RoadGeometry.CHUNK_SIZE_M)
	assert_int(by_chunk.size()).is_greater(50)
	var busiest: Dictionary = {}
	for c in by_chunk:
		if (by_chunk[c]["trees"] as Array).size() > (busiest.get("trees", []) as Array).size():
			busiest = by_chunk[c]
	var all: Array = busiest["trees"]
	var kept: Array = VegetationBuilder.capped(busiest)["trees"]
	assert_int(kept.size()).is_equal(mini(all.size(), int(VegetationBuilder.preset_value("vegetation_trees_per_chunk", 400))))
	var tagged_total := all.filter(func(r: Array) -> bool: return r[7] == "tagged").size()
	var tagged_kept := kept.filter(func(r: Array) -> bool: return r[7] == "tagged").size()
	assert_int(tagged_kept).is_equal(mini(tagged_total, kept.size()))  # mapped trees survive the cap first


func test_a_near_chunk_gets_both_lods_and_street_tree_trunks() -> void:
	var by_chunk := VegetationBuilder.load_by_chunk(PackLocator.find_pack(PACK_ID), RoadGeometry.CHUNK_SIZE_M)
	var coord := Vector2i.ZERO
	for c: Vector2i in by_chunk:
		if (by_chunk[c]["trees"] as Array).any(func(r: Array) -> bool: return r[7] == "tagged"):
			coord = c
			break
	var chunk: Node3D = auto_free(Node3D.new())
	var trunks := VegetationBuilder.add_to_chunk(chunk, by_chunk[coord], true)
	assert_object(trunks).is_not_null()
	var lod0 := 0
	var lod1 := 0
	var bounds_by_cell := {}  # every batch in a cell switches at the same distance
	for child: TreeMeshes.SeasonalBatch in chunk.get_node("vegetation").get_children():
		var parts := String(child.name).split("_")
		var cell := "%s_%s" % [parts[-3], parts[-2]]  # veg_<model>_c<x>_<z>_lod<n>
		var aabb := child.multimesh.custom_aabb
		if not bounds_by_cell.has(cell):
			bounds_by_cell[cell] = aabb
		assert_bool(aabb == bounds_by_cell[cell]).is_true()
		# A cell's centre stays near its plants: the switch distance tracks the player's
		# distance to the trees, not to the middle of a 256 m chunk.
		assert_float(maxf(aabb.size.x, aabb.size.z)).is_less(VegetationBuilder.CELL_M + 40.0)
		if String(child.name).ends_with("_lod0"):
			lod0 += child.multimesh.instance_count
		elif String(child.name).ends_with("_lod1"):
			lod1 += child.multimesh.instance_count
	assert_int(lod0).is_greater(0)
	assert_int(lod1).is_equal(lod0)
	var mid: Node3D = auto_free(Node3D.new())
	assert_object(VegetationBuilder.add_to_chunk(mid, by_chunk[coord], false)).is_null()  # MID: no trunks
	for child in mid.get_node("vegetation").get_children():
		assert_bool(String(child.name).ends_with("_lod1")).is_true()


func test_fixture_plants_switch_with_ground_snow_and_keep_their_instances() -> void:
	var entry := {"trees": [], "bushes": []}
	var models := {}
	for seed in range(16):
		entry["trees"].append([float(seed), 10.0, 0.0, "broadleaf", 8.0, 3.0, seed, "row"])
		models[TreeMeshes.variant_for_seed("broadleaf", seed)] = true
	assert_int(models.size()).is_equal(TreeMeshes.models("broadleaf").size())
	var chunk: Node3D = auto_free(Node3D.new())
	VegetationBuilder.add_to_chunk(chunk, entry, true)
	var plants := chunk.get_node("vegetation") as TreeMeshes.PlantBatches
	var weather: WeatherController = auto_free(WeatherController.new())
	weather.ground_snow_changed.connect(plants.set_snow)
	var batches: Array[MultiMesh] = []
	var counts: Array[int] = []
	for child: TreeMeshes.SeasonalBatch in plants.get_children():
		assert_object(child.multimesh.mesh).is_same(child.dry)
		batches.append(child.multimesh)
		counts.append(child.multimesh.instance_count)
	assert_int(plants.get_child_count()).is_equal(models.size() + 1)
	weather.snow_cover = 0.001
	for i in range(plants.get_child_count()):
		var child := plants.get_child(i) as TreeMeshes.SeasonalBatch
		assert_object(child.multimesh.mesh).is_same(child.winter)
		assert_int(child.multimesh.instance_count).is_equal(counts[i])
		assert_object(child.multimesh).is_same(batches[i])
	weather.snow_cover = 0.0
	for i in range(plants.get_child_count()):
		var child := plants.get_child(i) as TreeMeshes.SeasonalBatch
		assert_object(child.multimesh.mesh).is_same(child.dry)
		assert_int(child.multimesh.instance_count).is_equal(counts[i])
		assert_object(child.multimesh).is_same(batches[i])


func test_green_areas_load_for_the_maps() -> void:
	var areas := VegetationBuilder.load_areas(PackLocator.find_pack(PACK_ID))
	assert_int(areas.size()).is_greater(100)
	var kinds := {}
	for a: Dictionary in areas:
		kinds[a["kind"]] = true
		assert_int((a["triangles"] as PackedInt32Array).size() % 3).is_equal(0)
	assert_bool(kinds.has("park")).is_true()


func test_downgrading_a_chunk_drops_lod0_and_lets_lod1_stand_in() -> void:
	var by_chunk := VegetationBuilder.load_by_chunk(PackLocator.find_pack(PACK_ID), RoadGeometry.CHUNK_SIZE_M)
	var chunk: Node3D = auto_free(Node3D.new())
	VegetationBuilder.add_to_chunk(chunk, by_chunk[by_chunk.keys()[0]], true)
	MapPack.downgrade_chunk(chunk)
	await get_tree().process_frame
	for child in chunk.get_node("vegetation").get_children():
		assert_bool(String(child.name).ends_with("_lod1")).is_true()
		assert_float((child as GeometryInstance3D).visibility_range_begin).is_equal(0.0)


## The impostor canopy matches its kit models' mean leaf colour, so the LOD switch keeps the colour.
func test_impostor_leaf_matches_the_kit_models() -> void:
	for a: String in TreeMeshes.LEAF:
		var sum := Vector3.ZERO
		var area := 0.0
		for model: String in TreeMeshes.models(a):
			var arr := TreeMeshes.kit_mesh(model).surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var c: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var col := c[idx[t]]
				if col.g <= col.r:  # trunks and branches
					continue
				var w := (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]]).length()
				sum += Vector3(col.r, col.g, col.b) * w
				area += w
		var kit := sum / area  # linear, as the kit material reads it
		var leaf: Color = TreeMeshes.LEAF[a]
		var impostor := Vector3(pow(leaf.r, 2.2), pow(leaf.g, 2.2), pow(leaf.b, 2.2))  # canopy.gdshader decodes sRGB
		assert_float((impostor - kit).length()).override_failure_message("%s impostor %s vs kit %s" % [a, impostor, kit]).is_less(0.01)
