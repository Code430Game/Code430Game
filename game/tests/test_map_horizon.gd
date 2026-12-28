extends GdUnitTestSuite
# ci: fast clock
## add-map-horizon: the map's extent and edge, the horizon past it, and the invisible walls on it.

const WEST := "res://tests/fixtures/districts/west"
const EAST := "res://tests/fixtures/districts/east"


func _ottawa_like() -> MapExtent:
	# Centretown, the Glebe south of it and Hintonburg west of it: an L-ish union.
	var rects: Array[Rect2i] = [Rect2i(-7, -7, 14, 14), Rect2i(-7, 7, 14, 7), Rect2i(-14, -7, 7, 14)]
	return MapExtent.from_rects(rects)


func test_the_edge_runs_around_the_union_of_the_districts() -> void:
	var e := _ottawa_like()
	assert_bool(e.covers(Vector2(0, 0))).is_true()
	assert_bool(e.covers(Vector2(-3000, 0))).is_true()  # Hintonburg
	assert_bool(e.covers(Vector2(0, 3000))).is_true()  # the Glebe
	assert_bool(e.covers(Vector2(-3000, 3000))).is_false()  # the notch south of Hintonburg
	assert_that(e.bounds()).is_equal(Rect2(-14 * 256, -7 * 256, 21 * 256, 21 * 256))
	var edges := e.edges()
	# North: one run over Hintonburg and Centretown. The notch adds two runs, so 6 in all.
	assert_int(edges.size()).is_equal(6)
	var perimeter := 0.0
	for edge: Dictionary in edges:
		perimeter += (edge["a"] as Vector2).distance_to(edge["b"])
		# Just outside every run is off the map, just inside is on it.
		var mid: Vector2 = ((edge["a"] as Vector2) + (edge["b"] as Vector2)) * 0.5
		assert_bool(e.covers(mid + (edge["out"] as Vector2) * 1.0)).is_false()
		assert_bool(e.covers(mid - (edge["out"] as Vector2) * 1.0)).is_true()
	assert_float(perimeter).is_equal_approx(4.0 * 21.0 * 256.0, 0.01)
	assert_that(e.edges()).is_equal(edges)  # deterministic


func test_a_joined_map_covers_each_district_and_a_borderless_pack_uses_its_terrain() -> void:
	var joined: MapPack = auto_free(MapPack.new())
	assert_bool(joined.load_districts(PackedStringArray([WEST, EAST]))).is_true()
	var e := joined.map_extent()
	for dir in [WEST, EAST]:
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("pack.json")))
		var r := DistrictSet.border_rect(m["map"]["border"])
		for x in range(r.position.x, r.end.x):
			for z in range(r.position.y, r.end.y):
				assert_bool(e.covers(Vector2((x + 0.5) * 256.0, (z + 0.5) * 256.0))).is_true()
	var ground: MapPack = auto_free(MapPack.new())
	assert_bool(ground.load(PackLocator.find_pack("code430.proving-ground"))).is_true()
	assert_bool((ground.manifest["map"] as Dictionary).has("border")).is_false()
	var t := ground.map_extent()
	assert_int(t.cells.size()).is_equal((ground.terrain_index["chunks"] as Array).size())


static func _slope(x: float, z: float) -> float:
	return 10.0 + x * 0.01 + z * 0.002


func test_the_horizon_meets_the_edge_and_eases_to_the_mean() -> void:
	var e := MapExtent.from_rects([Rect2i(-2, -2, 4, 4)] as Array[Rect2i])
	var ground := Callable(self, "_slope")
	var samples := e.samples(func(x: float, z: float) -> float:
		return _slope(x, z) if e.covers(Vector2(x, z)) else NAN)
	assert_bool(samples.is_empty()).is_false()
	var mean := Horizon.mean_height(samples)
	var cfg := {"horizon_far_m": 6000.0, "horizon_ease_m": 1000.0}
	var mesh := Horizon.build_mesh(e, samples, ground, cfg)
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_int(verts.size() / 3).is_less(12000)
	var b := e.bounds()
	var on_edge := 0
	var far := 0
	var reach := 0.0
	for v in verts:
		var p := Vector2(v.x, v.z)
		assert_bool(e.covers(p) and not _on_boundary(p, b)).override_failure_message("a horizon vertex inside the map at %s" % p).is_false()
		if _on_boundary(p, b):
			on_edge += 1
			assert_float(v.y).is_equal_approx(_slope(p.x, p.y) - Horizon.SINK_M, 1e-3)
		elif Horizon._distance_to_rect(p, b) >= 1000.0:
			far += 1
			assert_float(v.y).is_equal_approx(mean - Horizon.SINK_M, 1e-3)
		reach = maxf(reach, Horizon._distance_to_rect(p, b))
	assert_int(on_edge).is_greater(0)
	assert_int(far).is_greater(0)
	assert_float(reach).is_greater_equal(6000.0)


static func _on_boundary(p: Vector2, b: Rect2) -> bool:
	var inside := p.x >= b.position.x - 0.01 and p.x <= b.end.x + 0.01 and p.y >= b.position.y - 0.01 and p.y <= b.end.y + 0.01
	var on_x := absf(p.x - b.position.x) < 0.01 or absf(p.x - b.end.x) < 0.01
	var on_z := absf(p.y - b.position.y) < 0.01 or absf(p.y - b.end.y) < 0.01
	return inside and (on_x or on_z)


func test_the_walls_stop_bodies_at_the_edge_on_the_ground_and_at_helicopter_height() -> void:
	var e := MapExtent.from_rects([Rect2i(-1, -1, 2, 2)] as Array[Rect2i])
	var walls := Horizon.build_walls(e, 0.0, 20.0)
	add_child(walls)
	auto_free(walls)
	for height in [1.0, 170.0]:  # a car or walker, and the helicopter just under its ceiling
		var body := RigidBody3D.new()
		body.gravity_scale = 0.0
		body.continuous_cd = true
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 1.0
		shape.shape = sphere
		body.add_child(shape)
		add_child(body)
		body.global_position = Vector3(200.0, height, 0.0)
		body.linear_velocity = Vector3(40.0, 0.0, 0.0)  # 144 km/h straight at the east edge (x = 256)
		for i in range(90):
			await get_tree().physics_frame
		assert_float(body.global_position.x).override_failure_message("a body at %s m crossed the edge" % height).is_less(256.0)
		body.queue_free()


static func _bumpy(x: float, z: float) -> float:
	return 10.0 + 6.0 * sin(x / 23.0) + 4.0 * cos(z / 17.0)


func test_the_seam_follows_a_bumpy_edge_every_edge_step() -> void:
	# CodeRabbit on #435: straight lines between 128 m grid points bridge dips in the terrain.
	var e := MapExtent.from_rects([Rect2i(-1, -1, 2, 2)] as Array[Rect2i])
	var inside := func(x: float, z: float) -> float:
		return _bumpy(x, z) if e.covers(Vector2(x, z)) else NAN
	var samples := e.samples(inside)
	var mesh := Horizon.build_mesh(e, samples, Callable(self, "_bumpy"), {"horizon_far_m": 3000.0})
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var b := e.bounds()
	var seam := {}
	for v in verts:
		var p := Vector2(v.x, v.z)
		if _on_boundary(p, b):
			seam[p] = true
			assert_float(v.y).is_equal_approx(_bumpy(p.x, p.y) - Horizon.SINK_M, 1e-3)
	# Every 32 m along the 2 km of edge (plus the corners).
	assert_int(seam.size()).is_greater_equal(int(4 * 512 / 32.0))


func test_the_far_corner_keeps_its_samples() -> void:
	var e := MapExtent.from_rects([Rect2i(0, 0, 2, 2)] as Array[Rect2i])
	var strict := func(x: float, z: float) -> float:
		return 1.0 if e.covers(Vector2(x, z)) else NAN
	var corners := 0
	for s: Dictionary in e.samples(strict):
		if (s["at"] as Vector2).is_equal_approx(Vector2(512, 512)):
			corners += 1
	assert_int(corners).is_equal(2)  # one from each run meeting there


func test_reloading_another_map_gives_its_own_extent() -> void:
	var pack: MapPack = auto_free(MapPack.new())
	assert_bool(pack.load(WEST)).is_true()
	var west := pack.map_extent().bounds()
	assert_bool(pack.load(EAST)).is_true()
	assert_that(pack.map_extent().bounds()).is_not_equal(west)
	assert_bool(pack.load_districts(PackedStringArray([WEST, EAST]))).is_true()
	assert_bool(pack.map_extent().bounds().encloses(west)).is_true()
	assert_bool(pack.load(WEST)).is_true()
	assert_that(pack.map_extent().bounds()).is_equal(west)


func test_a_preset_switch_moves_the_fade() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Horizon.SHADER
	Horizon.apply_preset(mat, {"horizon_fade_start_m": 3500.0, "horizon_fade_end_m": 7600.0})
	Horizon.apply_preset(mat, {"horizon_fade_start_m": 2500.0})
	assert_float(mat.get_shader_parameter("fade_start")).is_equal(2500.0)
	assert_float(mat.get_shader_parameter("fade_end")).is_equal(Horizon.DEFAULTS["horizon_fade_end_m"])
