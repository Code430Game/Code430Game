extends GdUnitTestSuite
# ci: fast clock
## add-police 2.x: routes, cars per star, officers, busted, and the officer weapon by tone.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)
	ShotOdds.set_config({})


## A straight road east from the origin, a node every 20 m to 400 m.
func _graph() -> RoadGraph:
	var nodes := {}
	var edges := []
	for i in range(21):
		nodes["n%d" % i] = {"id": "n%d" % i, "position": [i * 20.0, 0.0, 0.0], "ground_y": 0.0, "junction_type": "junction", "control": "none", "osm_node_ids": [i]}
	for i in range(20):
		edges.append({"id": "w%d" % i, "from": "n%d" % i, "to": "n%d" % (i + 1), "class": "residential", "polyline": [[i * 20.0, 0.0, 0.0], [(i + 1) * 20.0, 0.0, 0.0]], "length_m": 20.0, "lanes_forward": 1, "lanes_backward": 1, "oneway": false, "speed_kph": 40, "width_m": 7.0, "layer": 0, "bridge": false, "tunnel": false, "name": null, "osm_way_id": i, "control_from": "none", "control_to": "none"})
	return RoadGraph.from_dict({"nodes": nodes.values(), "edges": edges, "pedestrian_ways": [], "bus_stops": []})


func _setup() -> PoliceManager:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800, 1, 800)
	shape.shape = box
	floor.add_child(shape)
	holder.add_child(floor)
	floor.position = Vector3(200, -0.5, 0)
	var p: Player = auto_free(PLAYER_SCENE.instantiate())
	holder.add_child(p)
	p.global_position = Vector3(0, 1, 0)
	var w: Wanted = auto_free(Wanted.new())
	add_child(w)
	var pm: PoliceManager = auto_free(PoliceManager.new())
	pm.wanted = w
	pm.graph = _graph()
	pm.player = p
	pm.holder = holder
	add_child(pm)
	return pm


func test_a_route_follows_the_road() -> void:
	var pm := _setup()
	var r := pm.route(Vector3(395, 0, 1), Vector3(5, 0, 0))
	assert_int(r.size()).is_greater(10)
	assert_float(r[0].x).is_greater(370.0)
	assert_float(r[r.size() - 1].x).is_less(10.0)


func test_cars_come_per_star_and_leave_when_the_level_clears() -> void:
	var pm := _setup()
	pm.wanted.set_stars(2)
	for i in range(5):
		await get_tree().physics_frame
	assert_int(pm.cars.size()).is_equal(2)
	for car in pm.cars:
		assert_object(car.get_node_or_null("LightBar")).is_not_null()
		var d := car.global_position.distance_to(pm.player.global_position)
		assert_float(d).is_between(85.0, 165.0)
	pm.wanted.clear()
	for i in range(3):
		await get_tree().physics_frame
	assert_int(pm.cars.size()).is_equal(0)


func test_standing_still_beside_an_officer_is_busted() -> void:
	var pm := _setup()
	pm.wanted.set_stars(1)
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]  # just the officer
	var caught := [0]
	pm.busted.connect(func() -> void: caught[0] += 1)
	pm.officers.append(pm._make_officer(pm.player.global_position + Vector3(1.5, 0, 0)))
	await get_tree().create_timer(float(pm.cfg("busted_s", 1.5)) + 1.0).timeout  # allow time to land first
	assert_int(caught[0]).is_greater_equal(1)


func test_the_officer_weapon_follows_the_tone() -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)  # this test is about the weapon, not the odds
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	var nets := [0]
	var shots := [0]
	pm.net_hit.connect(func(_s: float) -> void: nets[0] += 1)
	pm.shot_at.connect(func(_d: float) -> void: shots[0] += 1)
	ContentMode.set_mode("clean", false)
	pm.wanted.set_stars(1)
	pm.officers.append(pm._make_officer(pm.player.global_position + Vector3(8, 0, 0)))
	for i in range(30):
		await get_tree().physics_frame
	assert_int(nets[0]).is_greater(0)  # clean: a net
	assert_int(shots[0]).is_equal(0)
	ContentMode.set_mode("gritty", false)
	pm._officer_cooldown.clear()
	nets[0] = 0
	for i in range(10):
		await get_tree().physics_frame
	assert_int(shots[0]).is_equal(0)  # gritty below 3 stars: no firing
	pm.wanted.set_stars(3)
	pm._officer_cooldown.clear()
	for i in range(10):
		await get_tree().physics_frame
	assert_int(shots[0]).is_greater(0)


func test_net_projectile_opens_from_the_muzzle_and_is_freed_on_arrival() -> void:
	ContentMode.set_mode("clean", false)
	var pm := _setup()
	pm.set_physics_process(false)
	pm.player.set_physics_process(false)
	var hits: Array[PlayerHit] = []
	pm.player_hit.connect(func(hit: PlayerHit) -> void: hits.append(hit))
	var officer := pm.place_officer(pm.player.global_position + Vector3.RIGHT * 7.0)
	var held: HeldWeapon = officer.get_meta("held")
	pm._step_officer(officer, 0.0)
	var flight := pm._net_projectile
	assert_object(flight).is_not_null()
	if flight == null:
		return
	assert_vector(flight.global_position).is_equal_approx(held.muzzle(), Vector3.ONE * 0.001)
	assert_array(hits).is_empty()
	var packed_scale := flight.scale.x
	var duration := float(pm.cfg("net_flight_s", 0.0))
	pm._step_net_flight(duration * 0.5)
	assert_float(flight.scale.x).is_greater(packed_scale)
	var height := PlayerHit.CONTACT_HEIGHT_M * float(pm.player.profile["height"])
	var contact := pm.player.global_position + Vector3.UP * height
	assert_vector(flight.global_position).is_equal_approx(held.muzzle().lerp(contact, 0.5), Vector3.ONE * 0.001)
	assert_array(hits).is_empty()
	pm._step_net_flight(duration * 0.5)
	assert_int(hits.size()).is_equal(1)
	assert_object(pm._net_projectile).is_null()
	await get_tree().process_frame
	assert_bool(is_instance_valid(flight)).is_false()


func test_entering_a_vehicle_during_flight_cancels_the_hit() -> void:
	ContentMode.set_mode("clean", false)
	var pm := _setup()
	pm.set_physics_process(false)
	var hits: Array[PlayerHit] = []
	pm.player_hit.connect(func(hit: PlayerHit) -> void: hits.append(hit))
	var officer := pm.place_officer(pm.player.global_position + Vector3.RIGHT * 7.0)
	pm._step_officer(officer, 0.0)
	assert_object(pm._net_projectile).is_not_null()
	var car: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(car)
	pm.player.enter_vehicle(car)
	pm._step_net_flight(float(pm.cfg("net_flight_s", 0.0)))
	assert_array(hits).is_empty()
	assert_object(pm._net_projectile).is_null()


func test_base_net_outlasts_the_netted_arrest_unless_the_player_taps() -> void:
	var config := Wanted.new()
	auto_free(config)
	var seconds := float(config.config["net_s"])
	var arrest := float(config.config["busted_netted_s"])
	var tap_cut := float(config.config["net_tap_cut_s"])
	assert_float(arrest).is_greater(0.0)
	assert_float(seconds).is_greater(arrest)
	assert_float(seconds - 2.0 * tap_cut).is_less(arrest)


func test_the_helicopter_comes_at_three_stars_and_heads_home_below() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	pm.wanted.set_stars(2)
	for i in range(3):
		await get_tree().physics_frame
	assert_bool(pm.helicopter == null).is_true()
	pm.wanted.set_stars(3)
	for i in range(3):
		await get_tree().physics_frame
	assert_bool(pm.helicopter != null).is_true()
	var y := pm.helicopter.global_position.y - pm.player.global_position.y
	assert_float(y).is_greater(40.0)  # no pad here: it arrives at cruise height
	pm.wanted.set_stars(2)
	await get_tree().physics_frame
	assert_int(pm.helicopter.state).is_equal(PoliceHelicopter.State.RETURN)
	assert_bool(pm.wanted.helicopter_sees).is_false()


func test_a_ceiling_hides_the_player_from_the_helicopter() -> void:
	var pm := _setup()
	var heli: PoliceHelicopter = auto_free(PoliceHelicopter.new())
	pm.holder.add_child(heli)
	heli.state = PoliceHelicopter.State.CHASE
	heli.target = pm.player
	heli.global_position = pm.player.global_position + Vector3(0, 55, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(heli.sees_target()).is_true()
	var slab := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(300, 1, 300)
	shape.shape = box
	slab.add_child(shape)
	pm.holder.add_child(slab)
	slab.global_position = pm.player.global_position + Vector3(0, 6, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(heli.sees_target()).is_false()


func test_an_officer_gets_out_at_the_players_stopped_car_and_busts_them() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	var car: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(car)
	car.global_position = Vector3(0, 0.6, 0)
	pm.player.enter_vehicle(car)
	var caught := [0]
	pm.busted.connect(func() -> void: caught[0] += 1)
	pm.wanted.set_stars(1)
	# A patrol car stopped 12 m away: too far to count by itself.
	var cop: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(cop)
	cop.global_position = Vector3(12, 0.6, 0)
	pm.cars.append(cop)
	for i in range(240):  # physics frames, not wall time (slow CI runners)
		if not pm.officers.is_empty():
			break
		await get_tree().physics_frame
	assert_int(pm.officers.size()).is_equal(1)
	for i in range(600):  # walks up to the door, then the arrest countdown (up to 10 s of frames)
		if caught[0] > 0:
			break
		await get_tree().physics_frame
	assert_int(caught[0]).is_greater_equal(1)


func test_the_helicopter_searches_where_it_lost_the_player_and_finds_them_by_sight() -> void:
	var pm := _setup()
	var heli: PoliceHelicopter = auto_free(PoliceHelicopter.new())
	pm.holder.add_child(heli)
	heli.state = PoliceHelicopter.State.CHASE
	heli.target = pm.player
	heli.global_position = pm.player.global_position + Vector3(0, 55, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(heli.sees_target()).is_true()
	# The player slips away out of sight range: it circles the last place it saw them.
	pm.player.global_position = Vector3(390, 1, 0)
	await get_tree().create_timer(float(PoliceHelicopter.DEFAULTS["lost_s"]) + 0.3).timeout
	assert_int(heli.state).is_equal(PoliceHelicopter.State.SEARCH)
	assert_bool(heli.sees_target()).is_false()
	assert_float(heli.last_seen.x).is_less(10.0)
	# A tip from the ground moves the search; in sight again, the chase is back on.
	heli.tip(pm.player.global_position)
	heli.global_position = pm.player.global_position + Vector3(0, 55, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_int(heli.state).is_equal(PoliceHelicopter.State.CHASE)


func test_a_taken_patrol_car_is_handed_over_not_freed() -> void:
	var pm := _setup()
	pm.wanted.set_stars(1)
	for i in range(5):
		await get_tree().physics_frame
	assert_int(pm.cars.size()).is_equal(1)
	var car := pm.cars[0]
	assert_array([Radio.CHATTER, Radio.OFF]).contains([str(car.get("radio_station"))])  # talk radio or nothing
	car.set("driver_peer_id", Players.LOCAL_PEER_ID)
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]  # no replacement for this test
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(pm.cars.has(car)).is_false()
	pm.wanted.clear()
	await get_tree().physics_frame
	assert_bool(is_instance_valid(car) and not car.is_queued_for_deletion()).is_true()
	auto_free(car)


## Human, 2026-10-06: the minimap showed neither the police nor the helicopter.
func test_the_police_report_their_cars_and_helicopter_for_the_minimap() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	assert_array(pm.markers()).is_empty()
	var cop: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(cop)
	cop.global_position = Vector3(30, 0.6, 0)
	pm.cars.append(cop)
	pm.wanted.set_stars(3)
	for i in range(3):
		await get_tree().physics_frame
	var kinds: Array = pm.markers().map(func(m: Dictionary) -> String: return m["kind"])
	assert_array(kinds).contains(["car", "helicopter"])
	for m: Dictionary in pm.markers():
		if m["kind"] == "car":
			assert_float((m["at"] as Vector3).distance_to(cop.global_position)).is_less(0.01)


## Backlog 2026-10-06: under a deck, patrol cars stopped 44-48 m short (a pier or wall in the
## straight line from the last route node to the player), and `_unstick` took them away as
## stuck, so police vanished mid-chase. A car that can't get closer now lets its officer out.
func test_a_blocked_car_near_a_player_on_foot_lets_its_officer_out_and_stays() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	pm.wanted.set_stars(1)
	var cop: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(cop)
	cop.global_position = Vector3(50, 0.6, 0)
	cop.freeze = true  # wedged: it can't move however it steers
	cop.set_meta("police", true)
	pm.cars.append(cop)
	await get_tree().create_timer(2.5).timeout
	assert_int(pm.officers.size()).override_failure_message("the blocked car's officer never got out").is_equal(1)
	await get_tree().create_timer(2.0).timeout  # past STUCK_S
	assert_bool(pm.cars.has(cop)).override_failure_message("the blocked car was taken away").is_true()


## A car parked on purpose (its officer out chasing on foot) is never taken away as stuck,
## however far the chase goes from it.
func test_a_parked_car_with_its_officer_out_is_never_taken_away() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	pm.wanted.set_stars(1)
	var cop: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(cop)
	cop.global_position = Vector3(80, 0.6, 0)
	cop.set_meta("police", true)
	cop.set_meta("officer_out", true)
	pm.cars.append(cop)
	await get_tree().create_timer(PoliceManager.STUCK_S + 1.0).timeout
	assert_bool(pm.cars.has(cop)).is_true()


## The route ends on the road nearest the player, not at the player: from the last node, a
## straight line to someone off the road can run into a pier or a wall.
func test_the_route_ends_on_the_road_nearest_the_player() -> void:
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	pm.player.global_position = Vector3(200, 1, 30)
	var cop: VehicleBody3D = auto_free(PoliceManager.CAR_SCENE.instantiate())
	pm.holder.add_child(cop)
	cop.global_position = Vector3(0, 0.6, 0)
	pm.cars.append(cop)
	pm.call("_drive", cop, pm.player, 0.016)
	var pts: PackedVector3Array = (pm.get("_plans") as Dictionary)[cop]["points"]
	var last := pts[pts.size() - 1]
	assert_float(Vector2(last.x - 200.0, last.z).length()).is_less(0.5)


func test_running_someone_down_is_one_star_and_the_log_names_it() -> void:
	PlayLog.begin("test-map", PackedStringArray(), "clear", 12.0, Callable())
	var w: Wanted = auto_free(Wanted.new())
	add_child(w)
	assert_int(int(w.config["crimes"]["run_down"])).is_equal(1)
	assert_bool(w.report("run_down", Vector3.ZERO, true)).is_true()
	assert_int(w.stars).is_equal(1)
	var last: Dictionary = PlayLog._records[-1]
	PlayLog.end()
	assert_str(str(last["kind"])).is_equal("wanted_level")
	assert_str(str(last["fields"]["crime"])).is_equal("run_down")


## update-firefight-cover: officers fire only with a clear line, and miss more often far away
## and at a runner.

func _gritty_three_stars(pm: PoliceManager) -> void:
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	ContentMode.set_mode("gritty", false)
	pm.wanted.set_stars(3)


func _wall(pm: PoliceManager, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	pm.holder.add_child(body)
	body.global_position = at


func test_an_officer_behind_a_wall_holds_fire() -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
	var pm := _setup()
	_gritty_three_stars(pm)
	_wall(pm, pm.player.global_position + Vector3(4, 1.5, 0), Vector3(0.5, 4, 6))
	var shots := [0]
	pm.shot_at.connect(func(_d: float) -> void: shots[0] += 1)
	var o := pm._make_officer(pm.player.global_position + Vector3(8, 0, 0))
	pm.officers.append(o)
	for i in range(20):
		o.global_position = pm.player.global_position + Vector3(8, 0, 0)  # pinned behind the wall
		await get_tree().physics_frame
	assert_int(shots[0]).is_equal(0)


func test_a_chasing_officer_stops_at_a_wall_instead_of_walking_through() -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
	var pm := _setup()
	_gritty_three_stars(pm)
	var p := pm.player.global_position
	_wall(pm, p + Vector3(4, 1.5, 0), Vector3(0.5, 4, 60))  # too long to go round in time
	var o := pm._make_officer(p + Vector3(8, 0, 0))
	pm.officers.append(o)
	var closest := INF
	for i in range(240):
		await get_tree().physics_frame
		closest = minf(closest, o.global_position.x - p.x)
	assert_float(closest).override_failure_message("the officer walked into the wall").is_greater(4.25)
	assert_float(o.global_position.x - p.x).is_less(5.0)  # but did come up to it


func test_an_officer_standing_inside_a_building_holds_fire() -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
	var pm := _setup()
	_gritty_three_stars(pm)
	var p := pm.player.global_position
	_wall(pm, p + Vector3(8, 2, 0), Vector3(3, 4, 3))  # a solid block round the officer
	var shots := [0]
	pm.shot_at.connect(func(_d: float) -> void: shots[0] += 1)
	var o := pm._make_officer(p + Vector3(8, 0, 0))
	pm.officers.append(o)
	for i in range(20):
		o.global_position = p + Vector3(8, 0, 0)  # pinned inside it
		await get_tree().physics_frame
	assert_int(shots[0]).override_failure_message("the officer fired out from inside a wall").is_equal(0)


## #279: an officer near the player but behind a wall doesn't see them, so the eye closes and
## the stars can drain; in the open the same officer sees them.
func test_an_officer_behind_a_wall_does_not_see_the_player() -> void:
	var pm := _setup()
	pm.wanted.target = pm.player
	var p := pm.player.global_position
	pm.wanted.police_positions = PackedVector3Array([p + Vector3(8, 0, 0)])
	await get_tree().physics_frame
	assert_bool(pm.wanted.police_sees(p)).override_failure_message("the open line was blocked").is_true()
	_wall(pm, p + Vector3(4, 1.5, 0), Vector3(0.5, 4, 6))
	await get_tree().physics_frame
	assert_bool(pm.wanted.police_sees(p)).override_failure_message("seen through a wall").is_false()


## A building's collision as the map builds it: a hollow, two-sided mesh of wall faces, x 2..10
## and z -4..4 around the player at `p`.
func _mesh_building(pm: PoliceManager, p: Vector3) -> void:
	var faces := PackedVector3Array()
	var g := Vector3(p.x, 0.0, p.z)  # on the floor (the player spawns 1 m up)
	var c := [g + Vector3(2, 0, -4), g + Vector3(10, 0, -4), g + Vector3(10, 0, 4), g + Vector3(2, 0, 4)]
	var up := Vector3.UP * 4.0
	for k in range(4):
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 4]
		faces.append_array([a, a + up, b, b, a + up, b + up])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	pm.holder.add_child(body)


## A square building between an officer and the player: whatever angle they start at, the
## officer slides along its walls, off a corner, and keeps coming (#279). Both as a solid box
## and as the hollow mesh the map builds.
func test_an_officer_slides_round_a_square_building_from_any_angle() -> void:
	for mesh: bool in [false, true]:
		for start: Vector3 in [Vector3(12, 0, 0), Vector3(12, 0, 1.5), Vector3(12, 0, -3.0), Vector3(10, 0, 6.0)]:
			await _round_the_building(start, mesh)


## The hospital case (#279): the player just behind a long wall. Sliding alone brings an
## officer to the point of the wall nearest the player and stops there; they must follow the
## wall to its end and come round.
func test_an_officer_follows_a_long_wall_round_to_a_player_behind_it() -> void:
	for start_z: float in [0.0, 2.0, -5.0]:
		ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
		var pm := _setup()
		pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
		pm.wanted.set_stars(1)
		var p := pm.player.global_position
		_wall(pm, Vector3(p.x + 3.5, 2, p.z), Vector3(0.5, 4, 30))  # on the floor; x 3.25..3.75, z -15..15: out of arrest reach
		var o := pm._make_officer(p + Vector3(10, 0, start_z))
		pm.officers.append(o)
		var trail: Array[String] = []
		var reached := false
		var caught := [false]
		pm.busted.connect(func() -> void: caught[0] = true)
		for i in range(60 * 20):
			await get_tree().physics_frame
			if caught[0] or not is_instance_valid(o):
				reached = caught[0]
				break
			if i % 120 == 0:
				trail.append("(%.1f, %.1f)" % [o.global_position.x - p.x, o.global_position.z - p.z])
			if Vector2(o.global_position.x - p.x, o.global_position.z - p.z).length() < 3.0 and o.global_position.x - p.x < 3.25:
				reached = true
				break
		assert_bool(reached).override_failure_message("from z %.0f: stuck, trail %s" % [start_z, trail]).is_true()
		for n: Node in [pm.holder, pm.wanted, pm]:
			n.queue_free()
		await get_tree().physics_frame


func _round_the_building(start: Vector3, mesh: bool) -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
	var pm := _setup()
	pm.wanted.config["police_per_star"] = [0, 0, 0, 0]
	pm.wanted.set_stars(1)
	var p := pm.player.global_position
	if mesh:
		_mesh_building(pm, p)
	else:
		_wall(pm, Vector3(p.x + 6, 2, p.z), Vector3(8, 4, 8))  # on the floor (the player spawns 1 m up)
	var o := pm._make_officer(p + start)
	pm.officers.append(o)
	var trail: Array[String] = []
	var reached := false
	for i in range(60 * 10):
		await get_tree().physics_frame
		if i % 60 == 0:
			trail.append("(%.1f, %.1f)" % [o.global_position.x - p.x, o.global_position.z - p.z])
		if Vector2(o.global_position.x - p.x, o.global_position.z - p.z).length() < 3.0:
			reached = true
			break
	assert_bool(reached).override_failure_message("%s from %s: stuck, trail %s" % ["mesh" if mesh else "box", start, trail]).is_true()
	for n: Node in [pm.holder, pm.wanted, pm]:
		n.queue_free()  # the next angle starts on an empty floor
	await get_tree().physics_frame


func test_down_an_alley_only_the_front_officer_fires() -> void:
	ShotOdds.set_config(ShotOdds.ALWAYS_HIT)
	var pm := _setup()
	_gritty_three_stars(pm)
	var front := pm._make_officer(pm.player.global_position + Vector3(8, 0, 0))
	var back := pm._make_officer(pm.player.global_position + Vector3(12, 0, 0))
	pm.officers.append(front)
	pm.officers.append(back)
	var shooters := {}
	pm.player_hit.connect(func(h: PlayerHit) -> void: shooters[h.source_id] = true)
	for i in range(90):
		front.global_position = pm.player.global_position + Vector3(8, 0, 0)  # single file, as in an alley
		back.global_position = pm.player.global_position + Vector3(12, 0, 0)
		pm._officer_cooldown.erase(back)
		await get_tree().physics_frame
	assert_bool(shooters.has(front.get_instance_id())).is_true()
	assert_bool(shooters.has(back.get_instance_id())).override_failure_message("the officer behind fired through the one in front").is_false()


func test_shots_miss_more_far_away_and_before_the_aim_settles() -> void:
	var near := ShotOdds.hit_chance(7.0, 1.0)
	var far := ShotOdds.hit_chance(22.0, 1.0)
	var first := ShotOdds.hit_chance(7.0, 0.0)
	assert_float(near).is_greater(far)
	assert_float(near).is_greater(first)
	assert_float(far).is_greater_equal(float(ShotOdds.config().get("min", 0.05)))
	assert_float(ShotOdds.hit_chance(7.0, 1.0, ShotOdds.skill_of("member"))).is_less(near)
	# Many rolls at each: the share that hits follows the chance.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var hits := {"near": 0, "far": 0}
	for i in range(1000):
		if rng.randf() < near:
			hits["near"] += 1
		if rng.randf() < far:
			hits["far"] += 1
	assert_int(hits["near"]).is_greater(hits["far"] * 2)


func test_aim_settles_while_the_line_holds_and_starts_over_when_it_breaks() -> void:
	var shooter := RefCounted.new()
	assert_float(ShotOdds.settled(shooter, 10.0, true, 0.0)).is_equal(0.0)  # a new line
	var half := ShotOdds.settled(shooter, 10.75, true, 0.0)
	assert_float(half).is_between(0.4, 0.6)
	assert_float(ShotOdds.settled(shooter, 12.0, true, 0.0)).is_equal(1.0)
	assert_float(ShotOdds.settled(shooter, 12.0, true, 6.0)).is_less(1.0)  # a runner across the view
	assert_float(ShotOdds.settled(shooter, 12.5, false, 0.0)).is_equal(0.0)  # line lost
	assert_float(ShotOdds.settled(shooter, 12.6, true, 0.0)).is_equal(0.0)  # and it starts over
	assert_float(ShotOdds.settled(shooter, 12.6 + 0.75, true, 0.0, 2.0)).is_equal(1.0)  # a skilled shooter settles sooner


## update-firefight-cover 3.2: a miss carries on past the player and hits what is behind them.
func _strays(pm: PoliceManager) -> StrayShots:
	var s := StrayShots.new()
	s.grid = WorldOccupancy.new()
	s.police = pm
	s.weapons = WeaponSet.new()
	return s


func test_a_stray_shot_hits_a_walker_behind_the_player_and_they_go_down() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var peds: PedestrianManager = auto_free(PedestrianManager.new())
	add_child(peds)
	var s := _strays(pm)
	s.peds = peds
	var a := Pedestrian.new()
	a.state = Pedestrian.State.WALKING
	peds.agents.append(a)
	var downed := [0]
	peds.downed.connect(func(_a: Pedestrian) -> void: downed[0] += 1)
	var behind := pm.player.global_position + Vector3(-6, 0, 0)
	a.transform = Transform3D(Basis(), behind)
	# Not added to the grid: the stray finds walkers through the pedestrian manager.
	var gun := WeaponSet.resolve(pm._officer_weapon)
	var from := pm.player.global_position + Vector3(10, 1.4, 0)
	s.fire(null, StrayShots.Side.POLICE, gun, from, pm.player.global_position + Vector3(0, 1.0, 0.3))
	assert_str(s.last_hit).is_equal("pedestrian")
	assert_int(downed[0]).is_equal(1)


class DamageCar:
	extends VehicleBody3D
	var damage: VehicleDamage


func test_a_stray_shot_damages_the_players_empty_car_behind_them() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var car: DamageCar = auto_free(DamageCar.new())
	car.damage = VehicleDamage.new()
	car.add_child(car.damage)
	pm.holder.add_child(car)
	car.global_position = pm.player.global_position + Vector3(-8, 0, 0)
	var f := WorldOccupancy.ObstacleFootprint.new()
	f.centre = car.global_position
	f.half_size = Vector2(0.9, 2.2)
	f.height = Vector2(car.global_position.y, car.global_position.y + 1.5)
	f.kind = WorldOccupancy.Kind.PLAYER_CAR  # the car they just got out of
	f.source = car
	s.grid.add(f)
	var before := car.damage.health
	var gun := WeaponSet.resolve(pm._officer_weapon)
	s.fire(null, StrayShots.Side.POLICE, gun, pm.player.global_position + Vector3(10, 1.2, 0), pm.player.global_position + Vector3(0, 1.0, 0.2))
	assert_str(s.last_hit).is_equal("vehicle")
	assert_str(s.last_effect).is_equal("damage")
	assert_float(car.damage.health).is_less(before)


func test_a_gang_stray_that_hits_an_officer_turns_the_police_on_the_shooter() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var o := pm._make_officer(pm.player.global_position + Vector3(-7, 0, 0))
	pm.officers.append(o)
	s.grid.add_body(o, WorldOccupancy.Kind.OFFICER)
	var shooter: GangMember = auto_free(GangMember.new())
	pm.holder.add_child(shooter)
	shooter.global_position = pm.player.global_position + Vector3(10, 0, 0)
	var gun := WeaponSet.resolve(pm._officer_weapon)
	s.fire(shooter, StrayShots.Side.GANG, gun, shooter.global_position + Vector3.UP * 1.4, pm.player.global_position + Vector3(0, 1.0, 0.1))
	assert_str(s.last_hit).is_equal("officer")
	assert_object(pm.gang_target).is_same(shooter)


func test_a_stray_shot_stops_at_a_traffic_car_that_is_not_in_the_grid() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var tm: TrafficManager = auto_free(TrafficManager.new())
	s.traffic = tm
	var a := TrafficAgent.new()
	a.transform = Transform3D(Basis(), pm.player.global_position + Vector3(-9, 0, 0))
	tm.agents.append(a)
	var from := pm.player.global_position + Vector3(10, 1.2, 0)
	var end := s.fire(null, StrayShots.Side.POLICE, WeaponSet.resolve(pm._officer_weapon), from, pm.player.global_position + Vector3(0, 1.0, 0.1))
	assert_str(s.last_hit).is_equal("vehicle")
	assert_object(a.body).is_null()  # a bodyless agent, away from every player
	assert_str(s.last_effect).is_equal("spark")
	assert_float(end.x).is_between(pm.player.global_position.x - 9.0 - a.width_m, pm.player.global_position.x - 9.0 + a.width_m)


func test_a_wall_stops_a_live_shooters_stray_before_the_walker_behind_it() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var peds: PedestrianManager = auto_free(PedestrianManager.new())
	add_child(peds)
	var s := _strays(pm)
	s.peds = peds
	var shooter := pm._make_officer(pm.player.global_position + Vector3(10, 0, 0))
	pm.officers.append(shooter)
	_wall(pm, pm.player.global_position + Vector3(-4, 1.5, 0), Vector3(0.5, 4, 6))
	var a := Pedestrian.new()
	a.state = Pedestrian.State.WALKING
	a.transform = Transform3D(Basis(), pm.player.global_position + Vector3(-8, 0, 0))
	peds.agents.append(a)
	var downed := [0]
	peds.downed.connect(func(_a: Pedestrian) -> void: downed[0] += 1)
	await get_tree().physics_frame
	s.fire(shooter, StrayShots.Side.POLICE, WeaponSet.resolve(pm._officer_weapon), shooter.global_position + Vector3.UP * 1.4, pm.player.global_position + Vector3(0, 1.0, 0.1), pm._ray_exclude(shooter))
	assert_str(s.last_hit).is_equal("wall")
	assert_int(downed[0]).is_equal(0)


func test_a_police_stray_that_hits_a_gang_member_hits_them_as_any_shot() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var fm: FactionManager = auto_free(FactionManager.new())
	fm.holder = pm.holder
	fm.targets = [pm.player]
	add_child(fm)
	s.factions = fm
	var i := fm.add_turf_around(pm.player.global_position, 30.0, 1)
	var m: GangMember = fm.members[0]
	m.global_position = pm.player.global_position + Vector3(-7, 0, 0)
	s.grid.add_body(m, WorldOccupancy.Kind.GANG)
	var hp := m.hp
	s.fire(null, StrayShots.Side.POLICE, WeaponSet.resolve(pm._officer_weapon), pm.player.global_position + Vector3(10, 1.4, 0), pm.player.global_position + Vector3(0, 1.0, 0.1))
	assert_str(s.last_hit).is_equal("member")
	assert_float(m.hp).is_less(hp)
	assert_int(fm.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)


func test_a_runner_is_never_fully_settled_on_however_long_the_line_holds() -> void:
	var shooter := RefCounted.new()
	ShotOdds.settled(shooter, 0.0, true, 0.0)
	assert_float(ShotOdds.settled(shooter, 3.3, true, 0.0)).is_equal(1.0)
	assert_float(ShotOdds.settled(shooter, 3.3, true, 6.0)).is_less(1.0)
	assert_float(ShotOdds.settled(shooter, 30.0, true, 6.0)).is_less(1.0)


## CodeRabbit on #268: a descending shot that enters a walker's footprint above their head and
## drops to their height further in still hits them.
func test_a_descending_stray_hits_a_walker_it_reaches_inside_their_footprint() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var peds: PedestrianManager = auto_free(PedestrianManager.new())
	add_child(peds)
	var s := _strays(pm)
	s.peds = peds
	var a := Pedestrian.new()
	a.state = Pedestrian.State.WALKING
	a.transform = Transform3D(Basis(), Vector3(17.0, 0.0, 1.36))
	peds.agents.append(a)
	var gun := WeaponSet.resolve(pm._officer_weapon)
	gun["range_m"] = 17.5  # the shot ends just inside the walker's footprint, still falling
	var from := Vector3(0.0, 3.0, 0.0)
	var through := Vector3(10.0, 2.353, 0.8)
	var dir := (through - from).normalized()
	var end := from + dir * 17.5
	var entry := WorldOccupancy.segment_circle_interval(Vector2(from.x, from.z), Vector2(end.x, end.z), Vector2(17.0, 1.36), 0.75).x
	var head := s.grid.person_height_m + 0.2  # the top of a walker, with the stray's slack
	assert_float(lerpf(from.y, end.y, entry)).is_greater(head)  # above their head where it enters
	assert_float(end.y).is_less(head)  # and at head height before it ends
	s.fire(null, StrayShots.Side.POLICE, gun, from, through)
	assert_str(s.last_hit).is_equal("pedestrian")


## CodeRabbit on #268: an overturned traffic car is tested by its posed collision box, so a
## shot above where its roof used to be passes over it.
func test_a_stray_passes_over_an_overturned_traffic_car() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var tm: TrafficManager = auto_free(TrafficManager.new())
	s.traffic = tm
	var car: TrafficCar = auto_free(load("res://world/traffic/traffic_car.tscn").instantiate())
	pm.holder.add_child(car)
	var a := TrafficAgent.new()
	a.body = car
	a.transform = Transform3D(Basis(), Vector3(-9.0, 0.0, 0.0))
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, PI), Vector3(-9.0, 1.25, 0.0))  # upside down
	tm.agents.append(a)
	var gun := WeaponSet.resolve(pm._officer_weapon)
	var top: float = s.grid.vehicle_footprint(car).height.y
	var y := top + 0.4  # over the car as it lies, below its upright roof line (origin + height)
	assert_float(y).is_less(car.global_position.y + a.height_m + 0.2)
	s.fire(null, StrayShots.Side.POLICE, gun, Vector3(10.0, y, 0.0), Vector3(0.0, y, 0.05))
	assert_str(s.last_hit).is_not_equal("vehicle")


## CodeRabbit on #268: every miss still shows near the player, whatever the stray then hits.
func test_every_miss_flashes_near_the_player() -> void:
	var pm := _setup()
	_gritty_three_stars(pm)
	var s := _strays(pm)
	var fx: CombatEffects = auto_free(CombatEffects.new())
	pm.holder.add_child(fx)
	s.effects = fx
	var before := fx.get_child_count()
	s.fire(null, StrayShots.Side.POLICE, WeaponSet.resolve(pm._officer_weapon), Vector3(10.0, 1.4, 0.0), pm.player.global_position + Vector3(0, 1.0, 0.8))
	var lights := fx.get_children().filter(func(n: Node) -> bool: return n is OmniLight3D)
	assert_int(lights.size()).is_greater_equal(1)
	assert_int(fx.get_child_count()).is_greater(before)
