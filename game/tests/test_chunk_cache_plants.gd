extends GdUnitTestSuite
## The chunk cache holds static geometry only; plants come back when a cached chunk loads.
## Runs the real export step (GlbChunks.export_cached_chunk, used by export_all) and the real
## load step (MapPack.cached_chunk_parts) on a copy of the proving ground.

const PACK_ID := "code430.proving-ground"

var _dir := ""
var _pack: MapPack


func before() -> void:
	_dir = ProjectSettings.globalize_path("user://cache_plants_%d" % Time.get_ticks_usec())
	_copy_dir(PackLocator.find_pack(PACK_ID), _dir)
	_pack = MapPack.new()
	assert_bool(_pack.load(_dir)).is_true()


func after() -> void:
	_remove_dir(_dir)


func test_cached_chunk_leaves_plants_out_and_near_loading_restores_them() -> void:
	var picked := _chunk_with_trunks_and_shrubs()
	assert_bool(picked.is_empty()).override_failure_message("no proving-ground chunk has street trees and yard shrubs").is_false()
	var coord: Vector2i = picked["coord"]
	var out_dir := _dir.path_join("chunks")
	DirAccess.make_dir_recursive_absolute(out_dir)
	assert_int(GlbChunks.export_cached_chunk(_pack, picked["entry"], _pack.road_meshes, out_dir)).is_equal(OK)

	# The cache file itself carries no plant batches.
	var raw := GlbChunks.import_chunk_parts(out_dir.path_join("chunk_%d_%d.glb" % [coord.x, coord.y]), _pack.materials(), MapPack.Tier.NEAR)
	var bare: Node3D = auto_free(raw["node"])
	assert_object(bare.get_node_or_null("vegetation")).is_null()
	assert_object(bare.get_node_or_null("yards_shrubs_lod0")).is_null()
	var bare_collisions := (raw["collision_meshes"] as Array).size()

	# Loading it NEAR restores one vegetation root, one shrub root and their collision.
	var parts := _pack.cached_chunk_parts(coord, picked["entry"], MapPack.Tier.NEAR)
	var node: Node3D = auto_free(parts["node"])
	var roots := node.get_children().filter(func(c: Node) -> bool: return c is TreeMeshes.PlantBatches)
	assert_int(roots.size()).is_equal(2)
	assert_object(node.get_node_or_null("vegetation")).is_not_null()
	assert_object(node.get_node_or_null("yards_shrubs_lod0")).is_not_null()
	assert_int((parts["collision_meshes"] as Array).size()).is_equal(bare_collisions + 2)  # trunks + shrub boxes


func test_cached_chunk_keeps_the_extrusion_and_restores_facade_batches() -> void:
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		if not _pack.facade_bounds.has(coord) or not _pack.building_chunks["lod1"].has(coord):
			continue
		var out_dir := _dir.path_join("chunks")
		DirAccess.make_dir_recursive_absolute(out_dir)
		assert_int(GlbChunks.export_cached_chunk(_pack, entry, _pack.road_meshes, out_dir)).is_equal(OK)
		var path := out_dir.path_join("chunk_%d_%d.glb" % [coord.x, coord.y])
		var raw := GlbChunks.import_chunk_parts(path, _pack.materials(), MapPack.Tier.NEAR)
		var bare := auto_free(raw["node"]) as Node3D
		assert_object(bare.get_node_or_null("facade_kit")).is_null()
		var extrusion := bare.get_node("buildings_lod0") as MeshInstance3D
		var cached := _pack.cached_chunk_parts(coord, entry, MapPack.Tier.NEAR, true)
		var near_chunk := auto_free(cached["node"]) as Node3D
		var root := near_chunk.get_node("facade_kit")
		assert_int(root.get_child_count()).is_greater(0)
		var building_collision := false
		for mesh: Mesh in cached["collision_meshes"]:
			if mesh.get_faces() == extrusion.mesh.get_faces():
				building_collision = true
				break
		assert_bool(building_collision).is_true()
		var distant := _pack.cached_chunk_parts(coord, entry, MapPack.Tier.FAR)
		var far_chunk := auto_free(distant["node"]) as Node3D
		assert_object(far_chunk.get_node_or_null("facade_kit")).is_null()
		var near_walls := near_chunk.get_node("buildings_lod1") as MeshInstance3D
		var far_walls := far_chunk.get_node("buildings_lod1") as MeshInstance3D
		assert_that(near_walls.mesh.surface_get_arrays(0)).is_equal(far_walls.mesh.surface_get_arrays(0))
		assert_object(far_walls.material_override).is_same(near_walls.material_override)
		return
	fail("No proving-ground terrain chunk has kit facades")


## The first chunk whose fresh NEAR build has both street-tree trunks and yard shrubs.
func _chunk_with_trunks_and_shrubs() -> Dictionary:
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		if not (_pack.vegetation_chunks.has(coord) and _pack.yard_chunks.has(coord)):
			continue
		var street := (_pack.vegetation_chunks[coord]["trees"] as Array).any(
			func(r: Array) -> bool: return VegetationBuilder.STREET_SOURCES.has(str(r[7])))
		if not street:
			continue
		var chunk := _pack.build_chunk(coord, _pack.terrain_heights(entry), _pack.road_meshes, false)
		var shrubs := chunk.get_node_or_null("yards_shrubs_lod0") != null
		chunk.free()
		if shrubs:
			return {"coord": coord, "entry": entry}
	return {}


static func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from):
		if d != "chunks":
			_copy_dir(from.path_join(d), to.path_join(d))


static func _remove_dir(path: String) -> void:
	if path == "" or not DirAccess.dir_exists_absolute(path):
		return
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	for d in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(d))
	DirAccess.remove_absolute(path)
