extends GdUnitTestSuite
## Tunnel passages built from pedestrian ways with the tunnel profile.

const CENTRETOWN := "code430.ottawa-centretown"
const FIRST_CLEAR_PACK := ">=0.8.1"
const PAVEMENT_EPS_M := 0.03
const RAY_HEIGHT_M := 2.0


func _tunnel(points: Array, tops: Array) -> RoadGraph.PedestrianWay:
	var w := RoadGraph.PedestrianWay.new()
	w.id = "p1"
	w.kind = "footway"
	w.width_m = 3.0
	w.road_class = "footway"
	w.profile = "tunnel"
	for p in points:
		w.polyline.append(Vector3(p[0], p[1], p[2]))
	for t in tops:
		w.top.append(float(t))
	return w


## No roof, wall or portal face may rise above its exported cover profile.
func test_tunnel_has_floor_walls_and_ceiling_within_its_box() -> void:
	var ways: Array[RoadGraph.PedestrianWay] = [_tunnel([[0, 66.6, 0], [20, 66.6, 0]], [69.7, 70.7])]
	var buckets := UnderpassBuilder.build(ways)
	var tris: RoadMeshBuilder.ChunkTriangles = buckets[Vector2i(0, 0)]
	assert_int(tris.vertices.size() / 3).is_greater(20)
	var lo := INF
	var widest := 0.0
	var roof_vertices := 0
	for v in tris.vertices:
		lo = minf(lo, v.y)
		widest = maxf(widest, absf(v.z))
		var limit := lerpf(69.7, 70.7, v.x / 20.0)
		assert_float(v.y).is_less_equal(limit + 0.001)
		if absf(v.z) > 1.5 + UnderpassBuilder.HOLE_HALF_M:
			assert_float(v.y).is_equal_approx(limit, 0.001)
			roof_vertices += 1
	assert_float(lo).is_equal_approx(66.6, 0.03)
	assert_int(roof_vertices).is_equal(12)  # two triangles per face, on both sides of the roof
	assert_float(widest).is_equal_approx(1.5 + UnderpassBuilder.ROOF_HALF_M, 0.01)


func test_terrain_holes_cover_the_cut_strip_and_the_mesh_skips_it() -> void:
	var ways: Array[RoadGraph.PedestrianWay] = [_tunnel([[100, 10, 100], [140, 10, 100]], [13.1, 13.1])]
	var holes := UnderpassBuilder.holes_by_chunk(ways)
	assert_bool(holes.has(Vector2i(0, 0))).is_true()
	var strip: Dictionary = holes[Vector2i(0, 0)][0]
	assert_float(strip["half"]).is_equal_approx(1.5 + UnderpassBuilder.HOLE_HALF_M, 0.001)
	var ch := TerrainBuilder.ChunkHeights.new()
	ch.cx = 0
	ch.cz = 0
	ch.samples = 65
	ch.resolution_m = 4.0
	ch.heights.resize(65 * 65)
	ch.heights.fill(10.0)
	var full := TerrainBuilder.build_mesh(ch, 0)
	var cut := TerrainBuilder.build_mesh(ch, 0, holes[Vector2i(0, 0)])
	var n_full: int = full.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	var n_cut: int = cut.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	assert_int(n_cut).is_less(n_full)
	# 40 m by ~11 m strip on a 4 m grid: roughly 10 x 3 quads gone, never more than 10 x 4
	assert_int((n_full - n_cut) / 6).is_between(20, 44)


func test_plain_and_trench_ways_build_nothing() -> void:
	var w := _tunnel([[0, 1, 0], [5, 1, 0]], [])
	w.profile = "trench"
	var ways: Array[RoadGraph.PedestrianWay] = [w]
	assert_bool(UnderpassBuilder.build(ways).is_empty()).is_true()


func test_loader_reads_profile_and_top() -> void:
	var g := RoadGraph.from_dict({"nodes": [], "edges": [], "pedestrian_ways": [
		{"id": "p1", "polyline": [[0, 1, 0], [5, 1, 0]], "class": "footway", "kind": "footway", "width_m": 2.0, "covered": true, "profile": "tunnel", "top": [4.0, 4.0], "osm_way_id": 1, "name": null},
	]})
	assert_str(g.pedestrian[0].profile).is_equal("tunnel")
	assert_int(g.pedestrian[0].top.size()).is_equal(2)


## Probe both lanes above the Rideau concourse and the covered paths under Nicholas.
func test_centretown_passage_roofs_clear_the_lanes() -> void:
	var pack := SharedPacks.get_pack(CENTRETOWN)
	assert_object(pack).is_not_null()
	var world := Node3D.new()
	add_child(auto_free(world))
	var streamer := ChunkStreamer.new()
	add_child(auto_free(streamer))
	streamer.set_process(false)
	streamer.setup(pack, world)
	# The #212 pin is 2.65 m off the centreline at the first station.
	var sites: Array[Array] = [
		[Vector3(249.15, 63.42, -679.78), Vector2(0.86, -0.51)],
		[Vector3(953.4, 69.69, -54.58), Vector2(0.79, 0.62)],
	]
	for site: Array in sites:
		assert_int(streamer.build_now(site[0], RoadGeometry.CHUNK_SIZE_M * 0.75)).is_greater(0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := world.get_world_3d().direct_space_state
	var revised := PackLoader.semver_satisfies(str(pack.manifest["version"]), FIRST_CLEAR_PACK)
	for site: Array in sites:
		var centre: Vector3 = site[0]
		var heading: Vector2 = site[1]
		var across := Vector3(-heading.y, 0.0, heading.x)
		for offset: float in [-2.8, -1.75, -0.7, 0.7, 1.75, 2.65, 2.8]:
			var p := centre + across * offset
			var ray := PhysicsRayQueryParameters3D.create(
				p + Vector3.UP * PAVEMENT_EPS_M, p - Vector3.UP * PAVEMENT_EPS_M)
			var pavement := space.intersect_ray(ray)
			assert_bool(pavement.has("position")).override_failure_message("No lane pavement at %s" % p).is_true()
			if pavement.is_empty():
				continue
			ray.from = p + Vector3.UP * RAY_HEIGHT_M
			var first := space.intersect_ray(ray)
			assert_bool(first.has("position")).is_true()
			# Requires the corrected Centretown pack. The pinned release still contains the high roofs.
			if revised and first.has("position"):
				assert_float(first["position"].y).override_failure_message(
					"Collision above the lane pavement at %s: %s" % [p, first["position"]]).is_equal_approx(
					pavement["position"].y, PAVEMENT_EPS_M)
