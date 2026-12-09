extends GdUnitTestSuite
## add-pickups stage 1: health and armour lie in the world, follow the tone (a first aid kit
## and a vest in gritty, a ration pack and a shield cell in dystopia, nothing in clean), are
## taken by walking over them up to the player's maximum, stay put when they would give
## nothing, come back after their time; drops despawn and are capped; armour takes a hit first.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current
	ContentMode.set_mode("gritty", false)


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


func _rig() -> Array:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var player: Player = PLAYER_SCENE.instantiate()
	holder.add_child(player)
	player.global_position = Vector3.ZERO
	var m := PickupManager.new()
	m.player = player
	holder.add_child(m)
	return [m, player]


func test_kinds_follow_the_tone() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var kit := m.place("health", Vector3(10, 0, 0))
	var vest := m.place("armour", Vector3(12, 0, 0))
	assert_str(kit.model).is_equal("first_aid")
	assert_str(vest.model).is_equal("vest")
	ContentMode.set_mode("dystopia", false)
	assert_str(kit.model).is_equal("ration")
	assert_str(vest.model).is_equal("shield_cell")
	ContentMode.set_mode("clean", false)
	assert_bool(kit.visible or vest.visible).override_failure_message("clean shows health or armour").is_false()
	assert_bool(kit.available()).is_false()


func test_walking_over_health_heals_up_to_the_maximum() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.health = 80.0
	var kit := m.place("health", Vector3(0.5, 0, 0), 30.0)
	m.step(0.016)
	assert_float(player.health).is_equal(100.0)
	assert_bool(kit.available()).is_false()
	m.step(29.0)
	assert_bool(kit.available()).is_false()
	m.step(1.1)
	assert_bool(kit.available()).override_failure_message("did not come back").is_true()


func test_a_full_player_leaves_the_kit() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	var kit := m.place("health", Vector3(0.5, 0, 0))
	m.step(0.016)
	assert_float(player.health).is_equal(100.0)
	assert_bool(kit.available()).override_failure_message("the kit was used up at full health").is_true()


func test_far_or_clean_pickups_are_not_taken() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	m.place("armour", Vector3(3, 0, 0))
	m.step(0.016)
	assert_float(player.armour).is_equal(0.0)
	m.place("armour", Vector3(0.3, 0, 0))
	ContentMode.set_mode("clean", false)
	m.step(0.016)
	assert_float(player.armour).is_equal(0.0)
	ContentMode.set_mode("gritty", false)
	m.step(0.016)
	assert_float(player.armour).is_equal(50.0)


func test_armour_takes_the_hit_first() -> void:
	var player: Player = auto_free(PLAYER_SCENE.instantiate())
	player.armour = 30.0
	assert_float(player.absorb_with_armour(20.0)).is_equal(0.0)
	assert_float(player.armour).is_equal(10.0)
	assert_float(player.absorb_with_armour(25.0)).is_equal(15.0)
	assert_float(player.armour).is_equal(0.0)


func test_drops_despawn_and_are_capped() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var cap := int(m.data["drops"]["max"])
	for i in range(cap + 3):
		m.drop("health", Vector3(20.0 + i, 0, 0))
	assert_int(m.drops.size()).is_equal(cap)
	m.step(float(m.data["drops"]["despawn_s"]) + 1.0)
	assert_int(m.drops.size()).is_equal(0)


func test_a_downed_officer_drops_health_at_the_configured_chance() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	m.data["drops"]["health_chance"] = 1.0
	m.on_downed(Vector3(30, 0, 0))
	assert_int(m.drops.size()).is_equal(1)
	m.data["drops"]["health_chance"] = 0.0
	m.on_downed(Vector3(30, 0, 0))
	assert_int(m.drops.size()).is_equal(1)
	ContentMode.set_mode("clean", false)
	m.data["drops"]["health_chance"] = 1.0
	m.on_downed(Vector3(30, 0, 0))
	assert_int(m.drops.size()).override_failure_message("clean dropped health").is_equal(1)


func test_a_taken_drop_is_gone() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.health = 50.0
	m.drop("health", Vector3(0.4, 0, 0))
	var seen: Array = []
	m.taken.connect(func(kind: String, _n: String, amount: float, _at: Vector3, dropped: bool) -> void: seen.append([kind, amount, dropped]))
	m.step(0.016)
	assert_int(m.drops.size()).is_equal(0)
	assert_array(seen).is_equal([["health", 40.0, true]])


func test_no_pickup_while_driving() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.health = 50.0
	var car: VehicleBody3D = auto_free(VehicleBody3D.new())
	player.vehicle = car
	m.place("health", Vector3(0.4, 0, 0))
	m.step(0.016)
	player.vehicle = null
	assert_float(player.health).is_equal(50.0)


func test_the_proving_ground_places_health_and_armour() -> void:
	var spots := PickupManager.load_spots(PackLocator.find_pack("code430.proving-ground"))
	var kinds := {}
	for s: Dictionary in spots:
		kinds[s["kind"]] = true
	assert_bool(kinds.has("health") and kinds.has("armour")).override_failure_message("spots %s" % [spots]).is_true()


func test_the_minimap_lists_close_ready_pickups_only() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	var near := m.place("health", Vector3(20, 0, 0))
	m.place("armour", Vector3(float(m.data["minimap_m"]) + 10.0, 0, 0))
	m.drop("health", Vector3(0, 0, 30))
	var list := m.nearby(player.global_position)
	assert_int(list.size()).is_equal(2)
	near.take(60.0)
	list = m.nearby(player.global_position)
	assert_int(list.size()).is_equal(1)
	assert_bool(list[0]["dropped"]).is_true()
	ContentMode.set_mode("clean", false)
	assert_array(m.nearby(player.global_position)).is_empty()


func test_a_bad_spot_is_skipped_and_the_rest_load() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	m.place_all([{"id": "bad", "kind": "health", "at": []}, "junk", {"id": "ok", "kind": "armour", "at": [5, 2, 5]}])
	assert_int(m.placed.size()).is_equal(1)
	assert_vector(m.placed[0].global_position).is_equal(Vector3(5, 2, 5))


func test_a_drop_lands_on_the_deck_it_fell_on() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	m.ground = func(_x: float, _z: float) -> float: return 0.0  # the terrain far below
	var deck := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 0.5, 10)
	shape.shape = box
	deck.add_child(shape)
	m.get_parent().add_child(deck)
	deck.global_position = Vector3(40, 7.75, 0)  # top at y = 8
	await get_tree().physics_frame
	var p := m.drop("health", Vector3(40, 8.1, 0))
	assert_float(p.global_position.y).is_equal_approx(8.0, 0.01)


# --- update-player-hud: a pickup the player can't use says so ---


func test_standing_on_a_kit_at_full_health_dims_it_and_names_the_full_meter() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.armour = 77.0
	var said: Array = []
	m.standing_full.connect(func(meters: Array) -> void: said.append(meters))
	var kit := m.place("health", Vector3(0.5, 0, 0))
	m.step(0.016)
	assert_bool(kit.dimmed).is_true()
	assert_array(said).is_equal([["health"]])
	player.global_position = Vector3(10, 0, 0)  # steps off
	m.step(0.016)
	assert_bool(kit.dimmed).is_false()
	assert_array(said).is_equal([["health"], []])


func test_full_armour_names_armour_and_a_hurt_player_takes_the_kit_beside_it() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.armour = player.max_armour
	player.health = 50.0
	var vest := m.place("armour", Vector3(0.4, 0, 0))
	var kit := m.place("health", Vector3(-0.4, 0, 0))
	m.step(0.016)
	assert_bool(kit.available()).override_failure_message("the kit should be taken when hurt").is_false()
	assert_bool(vest.dimmed).is_true()
	assert_array(m.standing_on).is_equal([vest])


func test_the_minimap_marks_what_would_give_nothing() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	m.place("health", Vector3(20, 0, 0))
	m.place("armour", Vector3(25, 0, 0))
	var by_kind := {}
	for pk: Dictionary in m.nearby(Vector3.ZERO):
		by_kind[pk["kind"]] = pk["useful"]
	assert_bool(by_kind["health"]).is_false()
	assert_bool(by_kind["armour"]).is_true()


func test_every_full_pickup_in_reach_dims_and_pulses_its_meter() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var player: Player = r[1]
	player.armour = player.max_armour
	var said: Array = []
	m.standing_full.connect(func(meters: Array) -> void: said.append(meters))
	var kit := m.place("health", Vector3(-0.4, 0, 0))
	var vest := m.place("armour", Vector3(0.4, 0, 0))
	m.step(0.016)
	assert_bool(kit.dimmed and vest.dimmed).override_failure_message("both full pickups should dim").is_true()
	assert_array(said.back()).is_equal(["health", "armour"])
	player.global_position = Vector3(10, 0, 0)
	m.step(0.016)
	assert_bool(kit.dimmed or vest.dimmed).is_false()
	assert_array(said.back()).is_equal([])


func test_dimming_slows_the_spin_without_a_jump() -> void:
	var r := _rig()
	var m: PickupManager = r[0]
	var kit := m.place("health", Vector3(20, 0, 0))
	for i in range(120):
		kit.step(1.0 / 60.0)
	var before: float = kit.get_node("Model").rotation.y
	kit.set_dimmed(true)
	kit.step(1.0 / 60.0)
	var turned := wrapf(kit.get_node("Model").rotation.y - before, -PI, PI)
	assert_float(turned).is_between(0.0, Pickup.TURN_RAD_S / 60.0)
