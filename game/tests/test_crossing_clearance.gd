extends GdUnitTestSuite
## Sample the same upward-facing triangles that the game turns into collision shapes.

const OTTAWA_PACKS := ["centretown", "glebe", "hintonburg"]
const REPORTED_JUNCTION := "n901048036"
const SAMPLE_STEP_M := 0.25
const MAX_LIP_M := 0.03
const TRIANGLE_EPS := 0.00001
const CELL_M := 12.0
const MIN_OVERHEAD_M := 5.0
const OVERHEAD := {
	"code430.ottawa-centretown": [
		"n1417117485",  # Sussex Drive bridge sidewalk over the motorway
		"n472497779",  # ground-level walk over the Maisonneuve/Courcelette tunnel
		"n6858994558", "n6858994560",  # ground-level ways over underground parking aisles
		"w510049468.0",  # Booth Street sidewalk over the Jemruss Private tunnel
	],
	"code430.ottawa-glebe": ["n901055442"],  # Bronson Bridge over Queen Elizabeth Driveway
}


class SurfaceSamples:
	var cells: Dictionary = {}

	## Index the upward faces of each bucket in world space.
	func add(buckets: Dictionary, underside: bool = false) -> void:
		for bucket: RoadMeshBuilder.ChunkTriangles in buckets.values():
			add_bucket(bucket, underside)

	## Index a generated chunk bucket when it has a surface.
	func add_bucket(bucket: RoadMeshBuilder.ChunkTriangles, underside: bool = false) -> void:
		if bucket == null:
			return
		for i in range(0, bucket.vertices.size(), 3):
			var a := bucket.vertices[i]
			var u := bucket.vertices[i + 1] - a
			var v := bucket.vertices[i + 2] - a
			var det := u.x * v.z - u.z * v.x
			if (det <= TRIANGLE_EPS and not underside) or (det >= -TRIANGLE_EPS and underside):
				continue
			var bounds := Rect2(Vector2(a.x, a.z), Vector2.ZERO)
			bounds = bounds.expand(Vector2(a.x + u.x, a.z + u.z)).expand(Vector2(a.x + v.x, a.z + v.z)).grow(TRIANGLE_EPS)
			var first := Vector2i((bounds.position / CELL_M).floor())
			var last := Vector2i((bounds.end / CELL_M).floor())
			var face := [a, u, v, det]
			for x in range(first.x, last.x + 1):
				for z in range(first.y, last.y + 1):
					var key := Vector2i(x, z)
					if not cells.has(key):
						cells[key] = []
					cells[key].append(face)

	func heights(p: Vector3) -> Array[float]:
		var key := Vector2i((Vector2(p.x, p.z) / CELL_M).floor())
		var hits: Array[float] = []
		for face: Array in cells.get(key, []):
			var a: Vector3 = face[0]
			var u: Vector3 = face[1]
			var v: Vector3 = face[2]
			var det: float = face[3]
			var dx := p.x - a.x
			var dz := p.z - a.z
			var s := (dx * v.z - dz * v.x) / det
			var t := (u.x * dz - u.z * dx) / det
			if minf(s, t) >= 0.0 and s + t <= 1.0:
				hits.append(a.y + s * u.y + t * v.y)
		return hits


class BridgeDeckSamples:
	var _tops := SurfaceSamples.new()
	var _soffits := SurfaceSamples.new()

	## Index the game's deck faces without piers or abutments.
	func _init(bridges: Array[BridgeBuilder.Bridge]) -> void:
		var spans: Array[BridgeBuilder.Bridge] = []
		for bridge in bridges:
			var span := BridgeBuilder.Bridge.new()
			span.decks = bridge.decks
			span.depth_m = bridge.depth_m
			spans.append(span)
		var buckets := BridgeBuilder.build(spans)
		_tops.add(buckets)
		_soffits.add(buckets, true)

	## Confirm that the ribbon sits on a deck with full clearance below its soffit.
	func supports_overhead(p: Vector3, road_y: float, walk_y: float) -> bool:
		var expected_top := walk_y - SidewalkBuilder.SURFACE_LIFT_M - BridgeBuilder.TOP_BELOW_M
		for top: float in _tops.heights(p):
			if absf(top - expected_top) > MAX_LIP_M:
				continue
			var lowest := INF
			for soffit: float in _soffits.heights(p):
				if soffit > road_y and soffit < top:
					lowest = minf(lowest, soffit)
			if is_finite(lowest) and lowest - road_y >= MIN_OVERHEAD_M:
				return true
		return false


## Recheck all twelve connectors at the intersection from the player report.
func test_somerset_and_cartier() -> void:
	var pack := _load_pack("centretown")
	var points: Array[Vector3] = []
	var counts := _sweep(pack, REPORTED_JUNCTION, points)
	assert_int(counts["connectors"]).is_equal(12)
	assert_int(counts["samples"]).is_equal(551)
	assert_int(counts["holes"]).is_equal(0)
	assert_int(counts["violations"]).is_equal(0)

	var world := Node3D.new()
	add_child(auto_free(world))
	var streamer := ChunkStreamer.new()
	streamer.set_process(false)
	add_child(auto_free(streamer))
	streamer.setup(pack, world)
	var junction: JunctionBuilder.Junction = pack.junctions[REPORTED_JUNCTION]
	assert_int(streamer.build_now(junction.centre, RoadGeometry.CHUNK_SIZE_M * 0.75)).is_greater_equal(2)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := world.get_world_3d().direct_space_state
	var missed := 0
	var raised := 0
	for p: Vector3 in points:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN))
		if hit.is_empty():
			missed += 1
		elif float(hit["position"].y) - p.y > MAX_LIP_M:
			raised += 1
	assert_int(missed).is_equal(0)
	assert_int(raised).is_equal(0)


## Audit every lane connector in each Ottawa road graph.
func test_ottawa_junction_clearance() -> void:
	for district: String in OTTAWA_PACKS:
		var counts := _sweep(_load_pack(district))
		assert_int(counts["connectors"]).is_greater(0)
		assert_int(counts["violations"]).override_failure_message(
			"%s raised pedestrian samples: %s" % [district, counts]).is_equal(0)



## Keep the off-road kerb and a separate upper deck when clearing a sloping roadway.
func test_clipping_preserves_the_two_levels_and_the_kerb() -> void:
	var roads := RoadMeshBuilder.Result.new()
	var chunk := Vector2i.ZERO
	var road := roads.get_bucket(roads.roads, chunk + Vector2i.LEFT)  # the face overhangs its owner
	road.add_quad(Vector3(0, 0, -2), Vector3(0, 0, 2),
		Vector3(6, 0.3, -2), Vector3(6, 0.8, 2), Color.BLACK)
	var ribbons: Array[RoadGraph.PedestrianWay] = []
	for height: float in [1.0, 6.0]:
		var walk := RoadGraph.PedestrianWay.new()
		walk.kind = "sidewalk"
		walk.width_m = 2.0
		walk.polyline = PackedVector3Array([Vector3(0, height, 3), Vector3(6, height, 0)])
		ribbons.append(walk)
	var pack := MapPack.new()
	pack.sidewalk_chunks = SidewalkBuilder.build(ribbons)
	var detail := pack.build_pedestrian_detail(chunk, roads)
	var walks := SurfaceSamples.new()
	walks.add_bucket(detail.sidewalks)
	var on_road := walks.heights(Vector3(5, 0, 0.5))
	var beside_road := walks.heights(Vector3(0.5, 0, 3))
	assert_array(on_road).has_size(1)
	assert_float(on_road[0]).is_equal_approx(6.0 + SidewalkBuilder.SURFACE_LIFT_M, TRIANGLE_EPS)
	assert_float(beside_road.min()).is_equal_approx(1.0 + SidewalkBuilder.SURFACE_LIFT_M, TRIANGLE_EPS)

	var paint := RoadMeshBuilder.ChunkTriangles.new()
	paint.add_quad(Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(5, 0, -1), Vector3(5, 0, 1), Color.WHITE)
	var lift := 0.032
	var pavement := PavementSurface.new(roads, paint.xz_bounds())
	var painted := pavement.drape_markings(paint, lift)
	assert_int(painted.vertices.size()).is_greater(6)  # split at the pavement's change in slope
	var surface := SurfaceSamples.new()
	surface.add(roads.roads)
	for i in range(0, painted.vertices.size(), 3):
		var centre := (painted.vertices[i] + painted.vertices[i + 1] + painted.vertices[i + 2]) / 3.0
		assert_float(centre.y - float(surface.heights(centre).max())).is_equal_approx(lift, TRIANGLE_EPS)


## The curb beside a road has an upright face down to it; the side away from the road has none,
## and cars never touch the face.
func test_a_cut_sidewalk_and_kerb_get_a_face_along_the_road() -> void:
	var roads := RoadMeshBuilder.Result.new()
	var road := roads.get_bucket(roads.roads, Vector2i.ZERO)
	road.add_quad(Vector3(10, 0, 10), Vector3(10, 0, 17), Vector3(60, 0, 10), Vector3(60, 0, 17), Color.BLACK)
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.width_m = 3.0
	walk.polyline = PackedVector3Array([Vector3(12, 0.12, 18.4), Vector3(58, 0.12, 18.4)])  # 0.1 m over the road
	var ribbons: Array[RoadGraph.PedestrianWay] = [walk]
	var pack := MapPack.new()
	pack.sidewalk_chunks = SidewalkBuilder.build(ribbons)
	var detail := pack.build_pedestrian_detail(Vector2i.ZERO, roads)
	var faces := detail.curb_faces
	assert_int(faces.vertices.size()).is_greater(0)
	var length := 0.0
	for i in range(0, faces.vertices.size(), 3):
		var a := faces.vertices[i]
		var b := faces.vertices[i + 1]
		var c := faces.vertices[i + 2]
		var n := (c - a).cross(b - a)
		assert_float(n.normalized().z).is_equal_approx(-1.0, 0.001)  # it looks at the road
		length += n.length() / (0.12 + SidewalkBuilder.SURFACE_LIFT_M + PavementSurface.CURB_FACE_BED_M) * 0.5
		for v: Vector3 in [a, b, c]:
			assert_float(v.z).is_equal_approx(17.0, 0.02)
			assert_float(v.y).is_between(-0.03, 0.15)
	assert_float(length).is_equal_approx(46.0, 0.5)
	assert_int(detail.sidewalks.vertices.size() % 3).is_equal(0)
	for i in range(0, detail.sidewalks.vertices.size()):
		assert_float(detail.sidewalks.vertices[i].y).is_greater(0.1)  # the walked surface is unchanged


## A level sidewalk starting 3 cm beyond a road that slopes away: the face reaches the road at both ends.
func test_a_curb_face_follows_a_sloping_road_a_little_way_off() -> void:
	var roads := RoadMeshBuilder.Result.new()
	var road := roads.get_bucket(roads.roads, Vector2i.ZERO)
	var fall := 0.04  # metres down per metre along
	road.add_quad(Vector3(10, 0, 10), Vector3(10, 0, 17), Vector3(20, -10 * fall, 10), Vector3(20, -10 * fall, 17), Color.BLACK)
	var walk := RoadGraph.PedestrianWay.new()
	walk.kind = "sidewalk"
	walk.width_m = 3.0
	walk.polyline = PackedVector3Array([Vector3(10.5, 0.1, 18.53), Vector3(17, 0.1, 18.53)])
	var ribbons: Array[RoadGraph.PedestrianWay] = [walk]
	var pack := MapPack.new()
	pack.sidewalk_chunks = SidewalkBuilder.build(ribbons)
	var faces := pack.build_pedestrian_detail(Vector2i.ZERO, roads).curb_faces
	assert_int(faces.vertices.size()).is_greater(0)
	for v in faces.vertices:
		if v.y < 0.1:  # a lower corner
			assert_float(v.y).is_equal_approx(-(v.x - 10.0) * fall - PavementSurface.CURB_FACE_BED_M, 0.001)


## A chunk saved to a file and read back draws its curb faces and keeps them out of what cars hit.
func test_curb_faces_stay_out_of_collision_in_a_cached_chunk() -> void:
	var pack := MapPack.new()
	assert_bool(pack.load("res://../packs/ottawa-hintonburg")).is_true()
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		if not pack.curb_chunks.has(coord) or not pack.sidewalk_chunks.has(coord):
			continue
		var built := pack.build_chunk_meshes(coord, pack.terrain_heights(entry), pack.road_meshes, MapPack.Tier.NEAR, false, false)
		var chunk: Node3D = auto_free(built["node"])
		var drawn := chunk.get_node_or_null("curb_faces_lod0") as MeshInstance3D
		if drawn == null:
			continue
		assert_array(built["collision_meshes"]).not_contains([drawn.mesh])
		var path := "user://test_curb_faces.glb"
		assert_int(GlbChunks.export_chunk(chunk, path)).is_equal(OK)
		var parts := GlbChunks.import_chunk_parts(path, pack.materials(), MapPack.Tier.NEAR)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		var node: Node3D = auto_free(parts["node"])
		var back := node.get_node("curb_faces_lod0") as MeshInstance3D
		assert_int(back.mesh.get_faces().size()).is_equal(drawn.mesh.get_faces().size())
		assert_object(back.material_override).is_same(pack.barrier_material)
		assert_array(parts["collision_meshes"]).not_contains([back.mesh])
		assert_int(parts["collision_meshes"].size()).is_greater(0)
		return
	fail("no chunk with curb faces")


## A high ribbon needs deck support and headroom to count as a separated level.
func test_overhead_ribbon_requires_support_and_vehicle_clearance() -> void:
	var deck := BridgeBuilder.Deck.new()
	deck.points = PackedVector3Array([Vector3(-4.0, 7.0, 0.0), Vector3(4.0, 7.0, 0.0)])
	deck.left_m = PackedFloat32Array([1.0, 1.0])
	deck.right_m = PackedFloat32Array([1.0, 1.0])
	var span := BridgeBuilder.Bridge.new()
	span.depth_m = 1.0
	span.decks.append(deck)
	var spans: Array[BridgeBuilder.Bridge] = [span]
	var bridges := BridgeDeckSamples.new(spans)
	var walk_y := 7.0 + SidewalkBuilder.SURFACE_LIFT_M
	assert_bool(bridges.supports_overhead(Vector3.ZERO, 0.0, walk_y)).is_true()
	assert_bool(bridges.supports_overhead(Vector3.ZERO, 1.2, walk_y)).is_false()
	assert_bool(bridges.supports_overhead(Vector3.ZERO, 0.0, walk_y + 0.5)).is_false()


func _load_pack(district: String) -> MapPack:
	var pack := SharedPacks.get_pack("code430.ottawa-" + district)
	assert_object(pack).is_not_null()
	return pack


func _sweep(pack: MapPack, only_node: String = "", points: Array[Vector3] = []) -> Dictionary:
	var roads := RoadMeshBuilder.build(pack.graph, pack.junctions)
	var lanes := LaneGraph.build(pack.graph, pack.junctions)
	var pavement := SurfaceSamples.new()
	pavement.add(roads.roads)
	pavement.add(roads.junctions)
	var walks := SurfaceSamples.new()
	var detail_coords := pack.sidewalk_chunks.duplicate()
	detail_coords.merge(pack.curb_chunks)
	for coord: Vector2i in detail_coords:
		var detail := pack.build_pedestrian_detail(coord, roads)
		walks.add_bucket(detail.sidewalks)
		walks.add_bucket(detail.curbs)
	var pack_id: String = pack.manifest["id"]
	var exception_keys: Array = OVERHEAD.get(pack_id, [])
	var bridges := BridgeDeckSamples.new(pack.bridges)
	var counts := {"connectors": 0, "samples": 0, "holes": 0, "violations": 0, "over_10cm": 0}
	var overhead := {}
	var worst := ""
	for lane: LaneGraph.LanePath in lanes.paths:
		if not lane.is_connector or (not only_node.is_empty() and lane.junction_node != only_node):
			continue
		var key := lane.junction_node
		if key.is_empty() and lane.tunnel:
			var outgoing: LaneGraph.LanePath = lanes.paths[lane.next[0]]
			key = outgoing.edge_id
		counts["connectors"] += 1
		var steps := ceili(lane.length / SAMPLE_STEP_M)
		for i in range(1, steps):
			var p := lane.position_at(lane.length * float(i) / steps)
			counts["samples"] += 1
			var road_hits := pavement.heights(p)
			if road_hits.is_empty():
				counts["holes"] += 1
				continue
			# The pavement on this connector's own level: a deck above must not hide a lip below.
			var surface: float = road_hits[0]
			for h: float in road_hits:
				if absf(h - p.y) < absf(surface - p.y):
					surface = h
			if not only_node.is_empty():
				points.append(Vector3(p.x, surface, p.z))
			var violation := false
			var high := false
			var separated := false
			for height: float in walks.heights(p):
				var lip := height - surface
				high = high or lip > 0.10
				if lip <= MAX_LIP_M:
					continue
				if lip >= MIN_OVERHEAD_M and (key in exception_keys or bridges.supports_overhead(p, surface, height)):
					separated = true
				else:
					violation = true
					worst = "lane %d at %s, %.3f m above pavement" % [lane.id, p, lip]
			counts["over_10cm"] += int(high)
			counts["violations"] += int(violation)
			if separated:
				overhead[key] = int(overhead.get(key, 0)) + 1
	print("Crossing clearance ", pack_id, " ", only_node, " ", counts, " overhead=", overhead)
	if not worst.is_empty():
		print("At-grade lip: ", worst)
	return counts
