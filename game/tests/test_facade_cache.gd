extends GdUnitTestSuite
## Layouts round-trip as data, invalidation evicts old keys, and misses share one tiler.

const PACK_ID := "code430.proving-ground"

var _root: String


func before_test() -> void:
	_root = "user://facade-cache-test-%d" % Time.get_ticks_usec()


func after_test() -> void:
	_remove_tree(_root)


func test_cold_and_disk_layouts_have_identical_buffers_and_permanent_walls() -> void:
	var pack := _pack()
	var coord := Vector2i(2, 1)
	var cold := pack.load_facade(coord)
	assert_bool(cold.stored).is_true()
	assert_bool(cold.cache_hit).is_false()
	assert_bool(cold.layout.cells.is_empty()).is_false()
	var warm := _pack()
	var from_disk := warm.load_facade(coord)
	assert_bool(from_disk.cache_hit).is_true()
	assert_int(from_disk.tiling_usec).is_equal(0)
	assert_that(from_disk.layout.cells).is_equal(cold.layout.cells)
	assert_that(from_disk.layout.base).is_equal(cold.layout.base)
	assert_that(from_disk.layout.far).is_equal(cold.layout.far)
	var saw_window := false
	for cell: Dictionary in cold.layout.cells.values():
		for batch: Array in cell["batches"].values():
			if (int(batch[0]) & FacadeTiler.BATCH_CUSTOM) != 0:
				saw_window = true
	assert_bool(saw_window).is_true()


func test_disk_layout_preserves_glebe_slate_tops_and_roof_undersides() -> void:
	var id := "code430.ottawa-glebe"
	var houses := BuildingBuilder.load_buildings(PackLocator.find_pack(id))
	var b: BuildingBuilder.Building
	# The detached front gable from the doorstep screenshot.
	for house: BuildingBuilder.Building in houses:
		if house.id == "w460236999.0":
			b = house
			break
	assert_object(b).is_not_null()
	if b == null:
		return
	var coord := Vector2i(-3, 7)
	var tiler := FacadeTiler.new([b])
	var walls := BuildingBuilder.build_facade_chunk(coord, [b], {}, null, tiler)
	var cold := FacadeTiler.pack_walls(walls[0])
	var cache := FacadeCache.new(id, FacadeCache.key_for(["roof-shell-fixture"]), _root)
	assert_bool(cache.write(coord, {"base": cold, "far": [], "cells": {}})).is_true()
	var warm: Array = cache.read(coord).get("base", [])
	assert_that(warm).is_equal(cold)
	var slate := BuildingBuilder.KIT_WALL_FLAG + HouseBuilder.SLATE
	var roof_tops := 0
	var undersides := 0
	for arrays: Array in warm:
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i: int in range(0, vertices.size(), 3):
			if uv2s[i].x == slate:
				assert_float(normals[i].y).is_greater(0.0)
				roof_tops += 1
			elif uv2s[i].x == BuildingBuilder.TRIM_UV2 and normals[i].y < -0.1:
				undersides += 1
	assert_int(roof_tops).is_greater(0)
	assert_int(undersides).is_greater(0)

func test_a_config_or_format_change_rebuilds_and_prunes_the_previous_key() -> void:
	var pack := _pack()
	var coord := Vector2i(2, 1)
	var inputs := PackedStringArray([GlbChunks.inputs_hash(pack.pack_dir)])
	var style_hash := FileAccess.get_sha256(FacadeTiler.CONFIG.resource_path)
	var original := FacadeCache.key_for(inputs)
	var changed_config := FacadeCache.key_for(inputs, FacadeCache.LAYOUT_VERSION, (style_hash + "test").sha256_text())
	var changed_version := FacadeCache.key_for(inputs, FacadeCache.LAYOUT_VERSION + 1)
	assert_str(changed_config).is_not_equal(original)
	assert_str(changed_version).is_not_equal(original)
	var path := _root.path_join(PACK_ID)
	for key: String in [original, changed_config, changed_version]:
		pack.facade_chunks.clear()
		pack.facade_cache = FacadeCache.new(PACK_ID, key, _root)
		var result := pack.load_facade(coord)
		assert_bool(result.cache_hit).is_false()
		assert_bool(result.stored).is_true()
		assert_array(Array(DirAccess.get_directories_at(path))).contains_exactly([key])
		assert_bool(pack.facade_cache.read(coord).is_empty()).is_false()


func test_a_corrupt_stage_cannot_replace_a_good_layout() -> void:
	var cache := FacadeCache.new(PACK_ID, FacadeCache.key_for(["fixture"]), _root)
	var coord := Vector2i.ZERO
	var good := {"cells": {}, "base": [], "far": []}
	assert_bool(cache.write(coord, good)).is_true()
	var path := cache._chunk_path(coord)
	var stage := path + ".tmp"
	var file := FileAccess.open_compressed(stage, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	assert_bool(file.store_var({"cells": []})).is_true()
	var size := file.get_position()
	file.close()
	assert_bool(FacadeCache._publish_stage(stage, path, size)).is_false()
	assert_bool(FileAccess.file_exists(stage)).is_false()
	assert_that(cache.read(coord)).is_equal(good)


func test_two_simultaneous_cache_misses_take_turns_tiling() -> void:
	FacadeTiler.warm_assets()
	var pack := _pack()
	var coords := pack.facade_bounds.keys()
	coords.sort()
	var gate := Semaphore.new()
	var first := Thread.new()
	var second := Thread.new()
	assert_int(first.start(_miss.bind(pack, coords[0], gate))).is_equal(OK)
	assert_int(second.start(_miss.bind(pack, coords[1], gate))).is_equal(OK)
	gate.post(2)
	var a: MapPack.FacadeLoad = first.wait_to_finish()
	var b: MapPack.FacadeLoad = second.wait_to_finish()
	assert_bool(a.cache_hit or b.cache_hit).is_false()
	assert_bool(a.stored and b.stored).is_true()
	assert_int(a.tiling_usec).is_greater(0)
	assert_int(b.tiling_usec).is_greater(0)
	var disjoint := (a.tiling_started_usec + a.tiling_usec <= b.tiling_started_usec
		or b.tiling_started_usec + b.tiling_usec <= a.tiling_started_usec)
	assert_bool(disjoint).is_true()


func test_prewarm_fills_every_proving_ground_kit_chunk() -> void:
	var pack := _pack()
	assert_int(pack.facade_bounds.size()).is_greater(1)
	var cold := pack.prewarm_facades()
	assert_int(cold["misses"]).is_equal(pack.facade_bounds.size())
	assert_int(cold["failed"]).is_equal(0)
	assert_bool(pack.facade_chunks.is_empty()).is_true()
	assert_int(DirAccess.get_files_at(pack.facade_cache.directory).size()).is_equal(pack.facade_bounds.size())
	var warm := pack.prewarm_facades()
	assert_int(warm["hits"]).is_equal(pack.facade_bounds.size())
	assert_int(warm["misses"]).is_equal(0)


func test_a_parallel_cold_build_writes_the_same_layouts_as_the_serial_prewarm() -> void:
	var parallel := _pack()
	var cold := parallel.cold_facade_chunks()
	assert_int(cold.size()).is_equal(parallel.facade_bounds.size())
	var task := parallel.start_cold_facade_build(cold)
	WorkerThreadPool.wait_for_group_task_completion(task)
	assert_int(parallel.cold_build_done()).is_equal(cold.size())
	assert_int(parallel.cold_build_failed()).is_equal(0)
	assert_bool(parallel.cold_facade_chunks().is_empty()).is_true()
	assert_bool(parallel.facade_chunks.is_empty()).is_true()
	var serial := _pack(_root + "-serial")
	assert_int(serial.prewarm_facades()["misses"]).is_equal(cold.size())
	for coord: Vector2i in cold:
		assert_that(parallel.facade_cache.read(coord)).is_equal(serial.facade_cache.read(coord))
	_remove_tree(_root + "-serial")
	var warm := parallel.prewarm_facades()
	assert_int(warm["hits"]).is_equal(cold.size())
	assert_int(warm["misses"]).is_equal(0)


func test_the_loading_bar_moves_through_the_cache_build_and_never_back() -> void:
	var last := 0.3
	for done in range(0, 11):
		var step := ColdCacheBuild.step(0.3, done, 10)
		assert_float(step[0]).is_greater_equal(last)
		last = step[0]
		assert_str(step[1]).contains("%d / 10" % done)
	assert_float(last).is_equal_approx(ColdCacheBuild.END, 1e-6)
	assert_float(ColdCacheBuild.step(0.95, 5, 10)[0]).is_equal(0.95)


class RecordingLoadingScreen extends LoadingScreen:
	var shown: Array[String] = []

	func set_progress(fraction: float, text: String) -> void:
		shown.append(text)
		super(fraction, text)


func test_a_cold_load_shows_the_cache_step_to_the_end_and_a_warm_load_does_not() -> void:
	# update-cache-build-loading 2.1/2.3, through the loading step the testbed runs.
	var pack := _pack()
	var cold := pack.cold_facade_chunks().size()
	var screen: RecordingLoadingScreen = auto_free(RecordingLoadingScreen.new())
	screen.set_progress(0.4, "Loading the map...")
	var built := await ColdCacheBuild.run(pack, screen, get_tree())
	assert_int(built["cold"]).is_equal(cold)
	assert_int(built["failed"]).is_equal(0)
	assert_str(screen.shown[-1]).is_equal(ColdCacheBuild.TEXT % [cold, cold])
	assert_float(screen.progress()).is_equal_approx(ColdCacheBuild.END, 1e-3)
	var warm_screen: RecordingLoadingScreen = auto_free(RecordingLoadingScreen.new())
	var before := warm_screen.shown.size()  # the screen's own "Loading..."
	var warm := await ColdCacheBuild.run(pack, warm_screen, get_tree())
	assert_int(warm["cold"]).is_equal(0)
	assert_int(warm_screen.shown.size()).is_equal(before)


func _pack(root: String = "") -> MapPack:
	var pack := MapPack.new()
	assert_bool(pack.load(PackLocator.find_pack(PACK_ID))).is_true()
	pack.facade_cache = FacadeCache.new(PACK_ID, pack.facade_cache.key, _root if root.is_empty() else root)
	return pack


static func _miss(pack: MapPack, coord: Vector2i, gate: Semaphore) -> MapPack.FacadeLoad:
	gate.wait()
	return pack.load_facade(coord, false)


static func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	for subdir: String in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(subdir))
	if DirAccess.dir_exists_absolute(path):
		DirAccess.remove_absolute(path)


func test_building_extrusions_round_trip_through_the_disk_cache() -> void:
	var buildings := BuildingBuilder.load_buildings(PackLocator.find_pack(PACK_ID))
	var built := BuildingBuilder.build(buildings, {}, null, null, true)
	var cache := FacadeCache.new(PACK_ID, FacadeCache.key_for(["buildings-fixture"]), _root)
	assert_bool(cache.write_buildings(BuildingBuilder.pack_chunks(built))).is_true()
	var read := cache.read_buildings()
	assert_bool(read.is_empty()).is_false()
	var back := BuildingBuilder.unpack_chunks(read)
	for key: String in ["lod0", "lod1"]:
		assert_array(back[key].keys()).contains_exactly_in_any_order(built[key].keys())
		for coord: Vector2i in built[key]:
			var a: RoadMeshBuilder.ChunkTriangles = built[key][coord]
			var b: RoadMeshBuilder.ChunkTriangles = back[key][coord]
			assert_bool(a.vertices == b.vertices and a.colors == b.colors and a.uvs == b.uvs and a.uv2s == b.uv2s).is_true()
	assert_dict(back["house_steps"]).is_equal(built["house_steps"])
	assert_array(back["house_boxes"].keys()).contains_exactly_in_any_order(built["house_boxes"].keys())


func test_a_malformed_building_cache_is_a_miss() -> void:
	var cache := FacadeCache.new(PACK_ID, FacadeCache.key_for(["buildings-bad"]), _root)
	# Colours shorter than vertices must not load as a mesh.
	var bad := {"lod0": {Vector2i.ZERO: [PackedVector3Array([Vector3.ZERO, Vector3.ONE, Vector3.UP]), PackedColorArray(), PackedVector2Array(), PackedVector2Array()]},
		"lod1": {}, "house_boxes": {}, "house_steps": {}}
	assert_bool(cache.write_buildings(bad)).is_false()
	assert_dict(cache.read_buildings()).is_empty()
