extends GdUnitTestSuite
## Vacant storefront placement, back room geometry, and the on-foot round trip.

const PACK_ID := "code430.proving-ground"
const PARK_ROAD_BAY := "w22517.0/3/0"
const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const EPSILON := 0.001

var _pack: MapPack
var _park_road_bay: Dictionary
var _shop: BuildingBuilder.Building


func before() -> void:
	_pack = MapPack.new()
	assert_bool(_pack.load(PackLocator.find_pack(PACK_ID))).is_true()
	for bay: Dictionary in _pack.storefronts:
		if bay["id"] == PARK_ROAD_BAY:
			_park_road_bay = bay
			break
	for building in _pack.buildings:
		if building.id == _park_road_bay.get("building"):
			_shop = building
			break


func test_proving_ground_door_sits_on_a_vacant_street_face() -> void:
	var doors := InteriorDoors.new()
	doors.setup(_pack)
	assert_int(doors.doors.size()).is_greater_equal(1)
	var door := doors.doors[0]
	assert_str(door.bay_id).is_equal(PARK_ROAD_BAY)
	assert_str(_park_road_bay["kind"]).is_equal("vacant")
	assert_str(door.kit_id).is_equal("back_room")
	assert_object(_shop.entrance).is_not_null()
	var point := _shop.entrance.point
	assert_float(door.position.distance_to(Vector3(point.x, _shop.ground_y, point.y))).is_less(2.0)
	assert_vector(door.outward).is_equal_approx(Vector3.BACK, Vector3.ONE * EPSILON)
	assert_bool(_outside_shop(door.standing_point)).is_true()
	assert_object(doors.nearest(door.standing_point, doors.reach_m)).is_same(door)
	assert_object(doors.nearest(door.standing_point + door.outward * doors.reach_m, doors.reach_m)).is_null()


func test_vacant_bay_uses_the_entrance_only_within_its_wall_span() -> void:
	var pack := _test_pack()
	var building := BuildingBuilder.Building.new()
	building.id = _shop.id
	building.height_m = _shop.height_m
	building.ground_y = _shop.ground_y
	pack.buildings = [building]
	pack.storefronts = [_park_road_bay]
	var face := ShopSigns.bay_face(_park_road_bay, building)
	var mid := face.transform.origin
	var doors := InteriorDoors.new()
	doors.setup(pack)
	assert_vector(doors.doors[0].position).is_equal(mid)

	var entrance := BuildingBuilder.Entrance.new()
	entrance.outward = _shop.entrance.outward
	building.entrance = entrance
	var direction := face.transform.basis.x
	var near := mid + direction * (face.width_m * 0.25)
	entrance.point = Vector2(near.x, near.z)
	doors.setup(pack)
	assert_vector(doors.doors[0].position).is_equal_approx(near, Vector3.ONE * EPSILON)

	pack.facade_entrances[building.id] = _pack.facade_entrance(_shop)
	doors.setup(pack)
	var facade_visuals := auto_free(Node3D.new()) as Node3D
	doors.add_meshes(facade_visuals)
	assert_int(facade_visuals.get_child_count()).is_equal(0)
	assert_object(doors.nearest(doors.doors[0].standing_point, doors.reach_m)).is_same(doors.doors[0])

	var far := mid + direction * face.width_m
	entrance.point = Vector2(far.x, far.z)
	doors.setup(pack)
	assert_vector(doors.doors[0].position).is_equal(mid)

	# An entrance at the bay's corner but facing out of the adjacent wall is not the bay's door.
	var corner := mid + direction * (face.width_m * 0.5)
	entrance.point = Vector2(corner.x, corner.z)
	entrance.outward = Vector2(direction.x, direction.z)
	doors.setup(pack)
	assert_vector(doors.doors[0].position).is_equal(mid)
	assert_vector(doors.doors[0].outward).is_equal_approx(face.transform.basis.z, Vector3.ONE * EPSILON)


func test_each_street_door_mesh_sits_at_ground_level_below_its_fascia() -> void:
	var pack := _test_pack()
	var tall_shop := BuildingBuilder.Building.new()
	tall_shop.id = "tall_shop"
	tall_shop.ground_y = _shop.ground_y + 2.0
	tall_shop.height_m = 4.0
	pack.buildings.append(tall_shop)
	var tall_bay := _test_bay("tall_bay", "vacant", 0)
	tall_bay.merge({"building": tall_shop.id, "a": [10.0, 0.0], "b": [0.0, 0.0]}, true)
	pack.storefronts = [_park_road_bay, tall_bay]

	var signs: ShopSigns = auto_free(ShopSigns.new())
	add_child(signs)
	signs.setup(pack.storefronts, {_shop.id: _shop, tall_shop.id: tall_shop}, ShopBrands.load_tables()["brands"])
	var world: Node3D = auto_free(Node3D.new())
	add_child(world)
	var doors := InteriorDoors.new()
	doors.setup(pack, 1.0)
	doors.add_meshes(world)
	assert_int(world.get_child_count()).is_equal(2)
	assert_int(signs.signs.size()).is_equal(2)
	var cfg: Dictionary = InteriorDoors.CONFIG.data["door"]
	for i in doors.doors.size():
		var door := doors.doors[i]
		var visual := world.get_child(i) as Node3D
		var sign := signs.signs[i]
		assert_str(sign.pick["bay"]["id"]).is_equal(door.bay_id)
		assert_str(sign.form).is_equal("fascia")
		assert_vector(visual.global_basis.z).is_equal_approx(door.outward, Vector3.ONE * EPSILON)
		assert_vector(visual.global_position).is_equal_approx(
			door.position + door.outward * float(cfg["wall_gap_m"]), Vector3.ONE * EPSILON)
		var leaf: MeshInstance3D = visual.get_node("Leaf")
		var leaf_bounds := leaf.global_transform * leaf.get_aabb()
		assert_float(leaf_bounds.position.y).is_equal_approx(door.position.y, EPSILON)
		assert_float(leaf_bounds.size.x).is_equal_approx(float(cfg["leaf_size_m"][0]), EPSILON)
		var fascia_bottom := sign.origin.y - sign.text_h * 0.5
		for part: MeshInstance3D in visual.get_children():
			var part_bounds := part.global_transform * part.get_aabb()
			assert_float(part_bounds.end.y).is_less(fascia_bottom)
			assert_float(part.visibility_range_end).is_equal(float(cfg["visibility_range_m"]))
		var full_height := float(cfg["leaf_size_m"][1])
		if door.bay_id == PARK_ROAD_BAY:
			assert_float(leaf_bounds.size.y).is_greater(2.0)
			assert_float(leaf_bounds.size.y).is_less(full_height)
		else:
			assert_float(leaf_bounds.size.y).is_equal_approx(full_height, EPSILON)


func test_seeded_share_is_repeatable() -> void:
	var pack := _test_pack()
	for seed_value in range(24):
		pack.storefronts.append(_test_bay("bay_%02d" % seed_value, "vacant", seed_value))
	var first := InteriorDoors.new()
	first.setup(pack, 0.5)
	assert_int(first.doors.size()).is_greater(1)
	assert_int(first.doors.size()).is_less(pack.storefronts.size())

	pack.storefronts.reverse()
	pack.storefronts.append(_test_bay("mapped", "mapped", 0))
	var second := InteriorDoors.new()
	second.setup(pack, 0.5)
	assert_int(second.doors.size()).is_equal(first.doors.size())
	for i in first.doors.size():
		var a := first.doors[i]
		var b := second.doors[i]
		assert_str(a.bay_id).is_equal(b.bay_id)
		assert_str(a.kit_id).is_equal(b.kit_id)
		assert_vector(a.position).is_equal(b.position)
		assert_vector(a.outward).is_equal(b.outward)
		assert_vector(a.standing_point).is_equal(b.standing_point)


func test_no_vacant_bay_means_no_door() -> void:
	var pack := _test_pack()
	pack.storefronts = [_test_bay("mapped", "mapped", 0), _test_bay("filler", "filler", 1)]
	var doors := InteriorDoors.new()
	doors.setup(pack, 1.0)
	assert_int(doors.doors.size()).is_equal(0)


func test_zero_share_still_selects_the_lowest_vacant_seed() -> void:
	var pack := _test_pack()
	pack.storefronts = [
		_test_bay("a", "vacant", 23), _test_bay("b", "mapped", 0),
		_test_bay("c", "vacant", 7), _test_bay("d", "vacant", 19),
	]
	var doors := InteriorDoors.new()
	doors.setup(pack, 0.0)
	assert_int(doors.doors.size()).is_equal(1)
	assert_str(doors.doors[0].bay_id).is_equal("c")


func test_back_room_bounds_spawn_and_closed_shell() -> void:
	var room: BackRoom = auto_free(BackRoom.build())
	add_child(room)
	var size: Array = BackRoom.CONFIG.data["room"]["size_m"]
	assert_vector(room.bounds.size).is_equal(Vector3(size[0], size[1], size[2]))
	assert_bool(room.bounds.has_point(room.spawn_point)).is_true()
	assert_bool(room.bounds.has_point(room.exit_position)).is_true()
	assert_float((room.spawn_point - room.exit_position).dot(room.exit_facing)).is_greater(0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var center := room.bounds.get_center()
	var ray_length := room.bounds.size.length()
	var directions: Array[Vector3] = [
		Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK,
		Vector3(-1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(1, 0, 1),
	]
	var shell := [&"Floor", &"Ceiling", &"WestWall", &"EastWall", &"NorthWall", &"SouthWall"]
	# Exclude the ceiling strip and furnishings to check the shell itself.
	var fixtures: Array[RID] = []
	for child in room.get_children():
		if child is StaticBody3D and child.name not in shell:
			fixtures.append((child as StaticBody3D).get_rid())
	for direction in directions:
		var query := PhysicsRayQueryParameters3D.create(center, center + direction.normalized() * ray_length)
		query.exclude = fixtures
		var hit := room.get_world_3d().direct_space_state.intersect_ray(query)
		var collider := hit.get("collider") as StaticBody3D
		assert_bool(collider != null and collider.get_parent() == room and collider.name in shell) \
			.override_failure_message("No room shell collision in direction %s" % [direction]).is_true()


func test_back_room_light_and_triangle_budget() -> void:
	var previous_preset := Settings.current_preset_name
	for preset: String in ["deck", "high"]:
		Settings.current_preset_name = preset
		var room: BackRoom = auto_free(BackRoom.build())
		var light_count := 0
		var triangles := 0
		for child in room.get_children():
			if child is OmniLight3D:
				light_count += 1
				assert_bool((child as OmniLight3D).shadow_enabled).is_equal(preset == "high")
		for part: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
			triangles += floori(part.mesh.get_faces().size() / 3.0)
		assert_int(light_count).is_equal(1)
		assert_int(triangles).is_less(500)
	Settings.current_preset_name = previous_preset


func test_back_room_light_follows_a_preset_change_and_stops_when_freed() -> void:
	var room: BackRoom = BackRoom.build()
	var light: OmniLight3D = room.get_node("CeilingLight")
	Settings.preset_applied.emit("high", {})
	assert_bool(light.shadow_enabled).is_true()
	Settings.preset_applied.emit("deck", {})
	assert_bool(light.shadow_enabled).is_false()
	# A freed room must not be reached by a later preset change.
	room.free()
	Settings.preset_applied.emit("high", {})
	for connection: Dictionary in Settings.preset_applied.get_connections():
		assert_bool(is_instance_valid((connection["callable"] as Callable).get_object())).is_true()


func test_back_room_has_a_black_blind_around_it() -> void:
	var room: BackRoom = auto_free(BackRoom.build())
	var blind: MeshInstance3D = room.get_node("Blind")
	var mesh := blind.mesh as BoxMesh
	var margin := float(BackRoom.CONFIG.data["room"]["blind_margin_m"])
	assert_bool(mesh.flip_faces).is_true()
	assert_vector(mesh.size).is_equal(room.bounds.size + Vector3.ONE * margin * 2.0)
	assert_vector(blind.position).is_equal(room.bounds.get_center())
	var material := mesh.material as StandardMaterial3D
	assert_bool(material.albedo_color == Color.BLACK).is_true()
	assert_int(material.shading_mode).is_equal(BaseMaterial3D.SHADING_MODE_UNSHADED)
	# Wider than the camera arm at full reach, so a camera outside a wall is still inside it.
	assert_float(margin).is_greater(PlayerConfig.new().camera_distance_m)


func test_back_room_shell_is_drawn_from_inside_only() -> void:
	var room: BackRoom = auto_free(BackRoom.build())
	add_child(room)
	var centre := room.bounds.get_center()
	for label: String in ["FloorFace", "CeilingFace", "WestFace", "EastFace", "NorthFace", "SouthFace"]:
		var face: MeshInstance3D = room.get_node(label)
		assert_bool(face.mesh is QuadMesh).is_true()
		var material := face.mesh.surface_get_material(0) as StandardMaterial3D
		assert_int(material.cull_mode).is_equal(BaseMaterial3D.CULL_BACK)
		# The drawn side (the quad's +Z) looks at the middle of the room.
		assert_float(face.basis.z.dot((centre - face.position).normalized())).is_greater(0.5)
	# The solid slabs behind the faces collide but draw nothing.
	for label: String in ["Floor", "Ceiling", "WestWall", "EastWall", "NorthWall", "SouthWall"]:
		assert_int(room.get_node(label).find_children("*", "MeshInstance3D", true, false).size()).is_equal(0)


func test_enter_then_leave_returns_the_player_to_the_street() -> void:
	var doors := InteriorDoors.new()
	doors.setup(_pack)
	var door := doors.doors[0]
	var door_world: Node3D = auto_free(Node3D.new())
	add_child(door_world)
	doors.add_meshes(door_world)
	_build_street_chunk(door.standing_point)
	var loader: InteriorLoader = auto_free(InteriorLoader.new(_pack))
	add_child(loader)
	var player: Player = auto_free(PLAYER_SCENE.instantiate())
	player.position = door.standing_point
	player.rotation.y = 0.7
	add_child(player)
	var body := player.get_node("Mesh") as Node3D
	var entered_doors: Array[InteriorDoors.Door] = []
	var left_doors: Array[InteriorDoors.Door] = []
	loader.entered.connect(func(value: InteriorDoors.Door) -> void: entered_doors.append(value))
	loader.left.connect(func(value: InteriorDoors.Door) -> void: left_doors.append(value))

	assert_bool(loader.enter(player, door)).is_true()
	assert_bool(loader.is_inside()).is_true()
	assert_object(loader.current_door()).is_same(door)
	var room := loader.get_child(0) as BackRoom
	var exit_visual: Node3D = room.get_node("ExitDoor")
	assert_vector(exit_visual.basis.z).is_equal(room.exit_facing)
	assert_object(door.kit_visual).is_not_null()
	assert_int(door_world.get_child_count()).is_equal(0)
	assert_int(exit_visual.get_child_count()).is_equal(door.kit_visual.pieces.size())
	for part: MeshInstance3D in exit_visual.get_children():
		assert_bool(door.kit_visual.pieces.has(part.name)).is_true()
		assert_object(part.mesh).is_same(KitPieces.get_piece(part.name).mesh)
		var room_bounds: AABB = exit_visual.transform * part.transform * part.get_aabb()
		assert_bool(room_bounds.end.y <= room.bounds.end.y + EPSILON).is_true()
	assert_vector(player.global_position).is_equal_approx(room.to_global(room.spawn_point), Vector3.ONE * EPSILON)
	assert_float((-body.global_basis.z).dot(room.exit_facing)).is_greater(0.999)
	var cfg: Dictionary = BackRoom.CONFIG.data["room"]
	var lowest := INF
	for chunk: Dictionary in _pack.terrain_index["chunks"]:
		lowest = minf(lowest, float(chunk["min_y"]))
	var roof_y := room.global_position.y + room.bounds.end.y + float(cfg["shell_thickness_m"])
	assert_float(lowest - roof_y).is_equal_approx(float(cfg["depth_below_ground_m"]), EPSILON)
	assert_bool(loader.enter(player, door)).is_false()
	assert_int(loader.get_child_count()).is_equal(1)
	assert_array(entered_doors).contains_exactly([door])

	assert_bool(loader.leave(player)).is_true()
	assert_bool(loader.is_inside()).is_false()
	assert_object(loader.current_door()).is_null()
	assert_vector(player.global_position).is_equal_approx(door.standing_point, Vector3.ONE * EPSILON)
	assert_array(left_doors).contains_exactly([door])
	for frame in range(6):
		await get_tree().physics_frame
	assert_bool(is_instance_valid(room)).is_false()
	assert_float(player.global_position.distance_to(door.position)).is_less(2.0)
	assert_bool(_outside_shop(player.global_position)).is_true()
	assert_bool(player.is_on_floor()).is_true()
	assert_float((-body.global_basis.z).dot(door.outward)).is_greater(0.999)


func _test_pack() -> MapPack:
	var pack := MapPack.new()
	pack.buildings = [_shop]
	return pack


func _test_bay(bay_id: String, kind: String, seed_value: int) -> Dictionary:
	var bay := _park_road_bay.duplicate()
	bay.merge({"id": bay_id, "kind": kind, "seed": seed_value}, true)
	return bay


func _outside_shop(point: Vector3) -> bool:
	return not Geometry2D.is_point_in_polygon(Vector2(point.x, point.z), _shop.rings[0])


func _build_street_chunk(point: Vector3) -> void:
	var coord := RoadGeometry.chunk_of(point)
	for entry: Dictionary in _pack.terrain_index["chunks"]:
		if Vector2i(entry["cx"], entry["cz"]) == coord:
			var chunk := _pack.build_chunk(coord, _pack.terrain_heights(entry), _pack.road_meshes, true)
			add_child(auto_free(chunk))
			return
