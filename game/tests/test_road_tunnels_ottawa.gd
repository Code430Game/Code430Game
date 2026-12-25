extends GdUnitTestSuite
## add-road-tunnels on the real Centretown pack: the service tunnel under Wellington Street by
## the river (#378, #379, #444) is a clear passage. A car-height line along it and a few metres
## past each portal meets nothing in the built chunks' collision (no hillside at the mouths, no
## terrain over the road), and from the sky the roof over it is hit before the road.

const PACK_ID := "code430.ottawa-centretown"
const TUNNEL := "w39674788.0"
const PAST_PORTAL_M := 6.0
const VOID_DEPTH_M := 20.0  # a first hit this far under the road is a hole, not the hillside


func _faces(pack: MapPack, coords: Dictionary) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var roads := pack.road_meshes  # road and junction collision too
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var coord := Vector2i(entry["cx"], entry["cz"])
		if not coords.has(coord):
			continue
		var parts := pack.build_chunk_meshes(coord, pack.terrain_heights(entry), roads, MapPack.Tier.NEAR)
		for m: Mesh in parts["collision_meshes"]:
			faces.append_array(m.get_faces())
		(parts["node"] as Node).free()
	return faces


func _hit(faces: PackedVector3Array, from: Vector3, to: Vector3) -> float:
	var best := INF
	for i in range(0, faces.size(), 3):
		var p: Variant = Geometry3D.segment_intersects_triangle(from, to, faces[i], faces[i + 1], faces[i + 2])
		if p != null:
			best = minf(best, from.distance_to(p))
	return best


func test_the_wellington_service_tunnel_is_a_clear_passage() -> void:
	var pack := SharedPacks.get_pack(PACK_ID)
	var e: RoadGraph.RoadEdge = pack.graph.edges.get(TUNNEL)
	assert_object(e).is_not_null()
	assert_str(e.profile).is_equal("tunnel")
	var pl := e.polyline
	var coords := {}
	for p in pl:
		for dx: float in [-12.0, 0.0, 12.0]:
			for dz: float in [-12.0, 0.0, 12.0]:
				coords[RoadGeometry.chunk_of(p + Vector3(dx, 0.0, dz))] = true
	var faces := _faces(pack, coords)
	# Along the road, past each portal too, at a car's height and at its roof.
	var line := PackedVector3Array([pl[0] + (pl[0] - pl[1]).normalized() * PAST_PORTAL_M])
	line.append_array(pl)
	line.append(pl[-1] + (pl[-1] - pl[-2]).normalized() * PAST_PORTAL_M)
	for h: float in [0.8, 2.5]:
		for i in range(line.size() - 1):
			var a := line[i] + Vector3.UP * h
			var b := line[i + 1] + Vector3.UP * h
			assert_float(_hit(faces, a, b)).override_failure_message("blocked at %.1f m up between %s and %s" % [h, a.round(), b.round()]).is_equal(INF)
	# From the sky over the middle: the roof (at the cover) comes before the ceiling and the road.
	var mid := pl.size() / 2
	var sky := Vector3(pl[mid].x, e.top[mid] + 30.0, pl[mid].z)
	var first := sky.y - _hit(faces, sky, Vector3(pl[mid].x, pl[mid].y - 1.0, pl[mid].z))
	assert_float(first).is_greater(RoadTunnelBuilder.ceiling(pl[mid].y, e.top[mid]) + 0.1)


## Deck, 2026-12-25: on foot beside the south portal the player fell out of the world. The
## tunnel's terrain holes took whole 4 m cells, up to half a cell past the cut strip, and past a
## portal nothing covered that. Around both portals, straight down, there is always something to
## land on.
func test_there_is_something_under_every_spot_around_the_portals() -> void:
	var pack := SharedPacks.get_pack(PACK_ID)
	var e: RoadGraph.RoadEdge = pack.graph.edges.get(TUNNEL)
	var pl := e.polyline
	var ends := [pl[0], pl[pl.size() - 1]]
	var coords := {}
	for p: Vector3 in ends:
		for dx: float in [-30.0, 0.0, 30.0]:
			for dz: float in [-30.0, 0.0, 30.0]:
				coords[RoadGeometry.chunk_of(p + Vector3(dx, 0.0, dz))] = true
	var root: Node3D = auto_free(Node3D.new())
	add_child(root)
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var coord := Vector2i(entry["cx"], entry["cz"])
		if coords.has(coord):
			var parts := pack.build_chunk_meshes(coord, pack.terrain_heights(entry), pack.road_meshes, MapPack.Tier.NEAR)
			MapPack.attach_collision(parts)
			root.add_child(parts["node"])
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := root.get_world_3d().direct_space_state
	var holes: Array = []
	for c: Vector3 in ends:
		var x := -20.0
		while x <= 20.0:
			var z := -20.0
			while z <= 20.0:
				var q := PhysicsRayQueryParameters3D.create(Vector3(c.x + x, c.y + 60.0, c.z + z), Vector3(c.x + x, c.y - 60.0, c.z + z))
				var hit := space.intersect_ray(q)
				# Something to land on within reach (a fall to nothing is how the player was lost; the
				# hillside does fall away below the road toward the river, which is ground, not a hole).
				if hit.is_empty() or (hit["position"] as Vector3).y < c.y - VOID_DEPTH_M:
					holes.append(Vector2(c.x + x, c.z + z))
				z += 0.5
			x += 0.5
	assert_array(holes).override_failure_message("%d spots have nothing under them, e.g. %s" % [holes.size(), holes.slice(0, 5)]).is_empty()
