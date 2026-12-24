extends GdUnitTestSuite
## Streaming tiers around an anchor on the Ottawa pack: spawn ring now, far ring over frames,
## downgrade on leaving, free beyond the far radius.

const PACK_ID := "code430.ottawa-centretown"

var _pack: MapPack
var _world: Node3D
var _streamer: ChunkStreamer


func before_test() -> void:
	_pack = SharedPacks.get_pack(PACK_ID)
	assert_object(_pack).is_not_null()
	_world = auto_free(Node3D.new())
	add_child(_world)
	_streamer = auto_free(ChunkStreamer.new())
	_streamer.set_process(false)  # tests drive update() themselves
	add_child(_streamer)
	_streamer.setup(_pack, _world)


func _coord_at(p: Vector3) -> Vector2i:
	return RoadGeometry.chunk_of(p)


func test_spawn_ring_is_built_now_with_collision() -> void:
	var spawn := _pack.spawn_transform().origin
	var built := _streamer.build_now(spawn, 300.0)
	assert_int(built).is_between(4, 9)
	var here := _coord_at(spawn)
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NEAR)
	var node: Node3D = _world.get_node("chunk_%d_%d" % [here.x, here.y])
	assert_object(node.get_node_or_null("collision")).is_not_null()
	assert_object(node.get_node_or_null("terrain_lod0")).is_not_null()


func test_queued_vegetation_uses_the_season_at_attachment() -> void:
	var chunk := Node3D.new()
	var row := [2.0, 4.0, 6.0, "broadleaf", 8.0, 3.0, 42, "scatter"]
	VegetationBuilder.add_to_chunk(chunk, {"trees": [row]}, true)
	_streamer._add_parts(Vector2i.ZERO, {"node": chunk, "tier": MapPack.Tier.NEAR, "collision_meshes": []})
	assert_object(chunk.get_node_or_null("vegetation")).is_null()
	var weather: WeatherController = auto_free(WeatherController.new())
	weather.ground_snow_changed.connect(_streamer.set_snow)
	weather.snow_cover = 0.05
	_streamer.flush()
	var plants := chunk.get_node("vegetation") as TreeMeshes.PlantBatches
	for batch: TreeMeshes.SeasonalBatch in plants.get_children():
		assert_object(batch.multimesh.mesh).is_same(batch.winter)
	weather.snow_cover = 0.0
	for batch: TreeMeshes.SeasonalBatch in plants.get_children():
		assert_object(batch.multimesh.mesh).is_same(batch.dry)


func test_build_now_finishes_collision_for_an_already_streaming_chunk() -> void:
	var spawn := _pack.spawn_transform().origin
	var here := _coord_at(spawn)
	var distant := here + Vector2i(10, 0)
	var faces := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.FORWARD])
	var chunk := Node3D.new()
	var other := Node3D.new()
	_streamer._add_parts(here, {
		"node": chunk, "tier": MapPack.Tier.NEAR, "shape_faces": [faces],
	})
	_streamer._add_parts(distant, {
		"node": other, "tier": MapPack.Tier.NEAR, "shape_faces": [faces],
	})
	var body := chunk.get_node("collision")
	assert_int(body.get_child_count()).is_equal(0)

	_streamer.build_now(spawn)

	assert_int(body.get_child_count()).is_equal(1)
	assert_int(other.get_node("collision").get_child_count()).is_equal(0)
	_streamer.flush()
	assert_int(body.get_child_count()).is_equal(1)


func test_ready_result_at_or_below_the_installed_tier_cannot_replace_an_immediate_near_build() -> void:
	var spawn := _pack.spawn_transform().origin
	var here := _coord_at(spawn)
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer.build_now(spawn)
	var chunk := _world.get_node("chunk_%d_%d" % [here.x, here.y])
	var body := chunk.get_node("collision")
	# A FAR result is below the immediate NEAR chunk and a NEAR one only equals it: both are
	# stale, whichever path lands them (the per-frame add or a flush).
	for tier: int in [MapPack.Tier.FAR, MapPack.Tier.NEAR]:
		for use_flush: bool in [false, true]:
			var stale := Node3D.new()
			_streamer._ready[here] = {"node": stale, "tier": tier}
			if use_flush:
				_streamer.flush()
			else:
				_streamer._add_ready()

			var how := "tier %d via %s" % [tier, "flush" if use_flush else "_add_ready"]
			assert_bool(is_instance_valid(stale)).override_failure_message("stale result landed: " + how).is_false()
			assert_object(_world.get_node("chunk_%d_%d" % [here.x, here.y])).override_failure_message("chunk replaced: " + how).is_same(chunk)
			assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NEAR)
			assert_bool(body.is_inside_tree()).is_true()
			assert_int(body.get_child_count()).is_greater(0)


func test_far_chunks_stream_in_over_frames_without_collision() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.build_now(spawn, 300.0)
	_streamer.anchors = PackedVector3Array([spawn])
	var frames := 0
	while _streamer.chunk_count() < 40 and frames < 600:
		_streamer.update()
		await get_tree().process_frame
		frames += 1
	assert_int(_streamer.chunk_count()).is_greater_equal(40)
	# Chunks land in pieces over frames; wait for the queued meshes before looking inside one.
	while _streamer.collision_pending() > 0 and frames < 900:
		_streamer.update()
		await get_tree().process_frame
		frames += 1
	assert_int(_streamer.collision_pending()).is_equal(0)
	# Something far from the spawn is FAR tier: no LOD0 terrain, no collision, but LOD1/LOD2 terrain.
	var far_found := false
	for child in _world.get_children():
		var coord := Vector2i(int(child.name.get_slice("_", 1)), int(child.name.get_slice("_", 2)))
		if _streamer.tier_of(coord) == MapPack.Tier.FAR:
			far_found = true
			assert_object(child.get_node_or_null("collision")).is_null()
			assert_object(child.get_node_or_null("terrain_lod0")).is_null()
			assert_object(child.get_node_or_null("terrain_lod2")).is_not_null()
			break
	assert_bool(far_found).is_true()


func test_leaving_downgrades_and_going_far_frees() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.build_now(spawn, 300.0)
	var here := _coord_at(spawn)
	# Move the anchor 1.2 km away: the spawn chunk loses collision but stays as a far chunk.
	_streamer.anchors = PackedVector3Array([spawn + Vector3(1200, 0, 0)])
	_streamer.update()
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.FAR)
	var node: Node3D = _world.get_node("chunk_%d_%d" % [here.x, here.y])
	assert_object(node.get_node_or_null("collision")).is_null()
	assert_object(node.get_node_or_null("terrain_lod1")).is_not_null()
	# Beyond the far release radius it is freed.
	_streamer.anchors = PackedVector3Array([spawn + Vector3(8000, 0, 0)])
	_streamer.update()
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NONE)
	await get_tree().process_frame
	while _streamer.is_busy():
		_streamer.update()
		await get_tree().process_frame


func test_streamed_chunks_get_their_collision_over_frames() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.anchors = PackedVector3Array([spawn])
	# No spawn ring: everything streams, so collision arrives through the queue.
	var frames := 0
	while _streamer.chunk_count() < 3 and frames < 600:
		_streamer.update()
		await get_tree().process_frame
		frames += 1
	assert_int(_streamer.chunk_count()).is_greater_equal(3)
	var here := _coord_at(spawn)
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NEAR)
	var node: Node3D = _world.get_node("chunk_%d_%d" % [here.x, here.y])
	var body: StaticBody3D = node.get_node("collision")
	for i in range(600):
		_streamer.update()
		await get_tree().process_frame
		if _streamer.collision_pending() == 0 and body.get_child_count() > 0:
			break
	assert_int(_streamer.collision_pending()).override_failure_message(
		"pending meshes %d, trimeshes %d, box batches %d" % [_streamer._mesh_queue.size(),
			_streamer._shape_queue.size(), _streamer._box_queue.size()]).is_equal(0)
	assert_int(body.get_child_count()).is_greater(0)
	while _streamer.is_busy():
		_streamer.update()
		await get_tree().process_frame


## add-flyable-helicopter: a long jump (or flying fast) downgrades chunks whose meshes and
## shapes are still queued; landing them must skip the freed chunk without an error (typing a
## freed instance into a variable was one, 180 times on a jump to the helipad).
func test_queued_pieces_of_a_freed_chunk_are_skipped() -> void:
	var gone := StaticBody3D.new()
	gone.free()
	var gone_parent := Node3D.new()
	gone_parent.free()
	var child := MeshInstance3D.new()
	_streamer._mesh_queue.append([gone_parent, child])
	_streamer._shape_queue.append([gone, PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.FORWARD])])
	_streamer._box_queue.append([gone, [[Transform3D.IDENTITY, Vector3.ONE]]])
	_streamer._create_queued_shapes()
	_streamer._create_queued_shapes()
	assert_bool(_streamer._mesh_queue.is_empty()).is_true()
	assert_bool(_streamer._shape_queue.is_empty()).is_true()
	assert_bool(_streamer._box_queue.is_empty()).is_true()
	assert_bool(is_instance_valid(child)).override_failure_message("the orphaned mesh was left alive").is_false()


## The ground guard (#443, #440, #362, #330): a chunk under a player whose collision is still
## queued behind other chunks' meshes gets it now, not after the mesh queue drains.
func test_ground_guard_installs_collision_ahead_of_queued_meshes() -> void:
	var spawn := _pack.spawn_transform().origin
	var here := _coord_at(spawn)
	var parts := _streamer._build_parts(here, MapPack.Tier.NEAR)
	_streamer._add_parts(here, parts)  # streamed: its meshes and shapes wait in the queues
	var body: StaticBody3D = (parts["node"] as Node3D).get_node("collision")
	assert_int(_streamer._mesh_queue.size()).is_greater(0)
	assert_int(body.get_child_count()).is_equal(0)
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer.update()
	assert_int(body.get_child_count()).override_failure_message(
		"no collision under the player while %d meshes are queued" % _streamer._mesh_queue.size()).is_greater(0)
	assert_int(int(_streamer.stats["ground_guard"])).is_greater_equal(1)
	_streamer.flush()


## A player in a chunk nothing has built yet stands on ground after one update.
func test_ground_guard_builds_the_chunk_under_a_player_at_once() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer.update()
	var here := _coord_at(spawn)
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NEAR)
	var node: Node3D = _world.get_node("chunk_%d_%d" % [here.x, here.y])
	assert_int(node.get_node("collision").get_child_count()).is_greater(0)
	_streamer.flush()


## Ground anchors keep the guard to the players' bodies: a look-ahead anchor alone builds nothing now.
func test_ground_guard_follows_the_bodies_not_the_look_ahead() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer.ground_anchors = PackedVector3Array([Vector3(1.0e6, 0.0, 1.0e6)])  # off the map
	_streamer._guard_ground()
	assert_int(_streamer.tier_of(_coord_at(spawn))).is_equal(MapPack.Tier.NONE)
	assert_int(int(_streamer.stats["ground_guard"])).is_equal(0)


## Builds finish in any order; the nearest waiting chunk lands first.
func test_ready_chunks_land_nearest_first() -> void:
	var spawn := _pack.spawn_transform().origin
	var here := _coord_at(spawn)
	var far := here + Vector2i(2, 0)
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer._ready[far] = _streamer._build_parts(far, MapPack.Tier.NEAR)
	_streamer._ready[here] = _streamer._build_parts(here, MapPack.Tier.NEAR)
	_streamer._add_ready()
	assert_int(_streamer.tier_of(here)).is_equal(MapPack.Tier.NEAR)
	assert_int(_streamer.tier_of(far)).is_equal(MapPack.Tier.NONE)
	_streamer.flush()


func test_coords_near_takes_the_chunks_a_circle_reaches() -> void:
	assert_array(ChunkStreamer.coords_near(Vector3(128.0, 0.0, 128.0), 48.0)).contains_exactly([Vector2i(0, 0)])
	assert_array(ChunkStreamer.coords_near(Vector3(10.0, 0.0, 10.0), 48.0)).contains_exactly_in_any_order(
		[Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(0, 0)])


## A ground-anchor list set empty (the only player is a helicopter high up) stays empty: the
## look-ahead and scenario anchors get no synchronous builds.
func test_an_empty_ground_anchor_list_guards_nothing() -> void:
	var spawn := _pack.spawn_transform().origin
	_streamer.anchors = PackedVector3Array([spawn])
	_streamer.ground_anchors = PackedVector3Array()
	_streamer._guard_ground()
	assert_int(_streamer.tier_of(_coord_at(spawn))).is_equal(MapPack.Tier.NONE)
	assert_int(int(_streamer.stats["ground_guard"])).is_equal(0)
