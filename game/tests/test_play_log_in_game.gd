extends GdUnitTestSuite
## Exercise the event producers in the shipped testbed and read back what they actually logged.

const TESTBED := preload("res://scenes/play_testbed.tscn")
const CHARACTERS := "code430.characters"

var _bed: Node
var _mode: String
var _map: String
var _pinned: bool
var _pinned_ids: PackedStringArray


func before() -> void:
	_mode = ContentMode.current
	_map = PackLoader.active_map
	_pinned = PackLoader._pinned
	_pinned_ids = PackLoader.pinned.duplicate()
	ContentMode.set_mode("gritty", false)
	_bed = TESTBED.instantiate()
	_bed.set("_pack_id", "code430.proving-ground")
	_bed.set("_packs_pinned", PackedStringArray([CHARACTERS]))
	_bed.set("_start_in_car", true)
	_bed.set("_start_hour", 22.0)
	_bed.set("_weather_pin", "clear")
	_bed.set("_traffic_cap", 0)
	_bed.set("_peds_cap", 0)
	add_child(_bed)
	await _bed.map_ready
	var camera: ChaseCamera = _bed.get("_camera")
	camera.process_mode = Node.PROCESS_MODE_DISABLED
	await _settle()


func after_test() -> void:
	await _settle()


func _settle() -> void:
	var streamer: ChunkStreamer = _bed.get("_streamer")
	for i in range(1200):
		if not streamer.is_busy():
			break
		await get_tree().process_frame
	streamer.flush()
	for i in range(10):
		await get_tree().process_frame


func after() -> void:
	get_tree().paused = false
	if is_instance_valid(_bed):
		var streamer: ChunkStreamer = _bed.get("_streamer")
		if streamer != null:
			streamer.process_mode = Node.PROCESS_MODE_DISABLED
			streamer.flush()
		var radio: Radio = _bed.get("_radio")
		for i in range(1200):
			if radio == null or not radio.rendering():
				break
			await get_tree().process_frame
		_bed.queue_free()
		await get_tree().process_frame
	if FileAccess.file_exists("user://playlog-test-radio.cfg"):
		DirAccess.remove_absolute("user://playlog-test-radio.cfg")
	PackLoader._pinned = _pinned
	PackLoader.pinned = _pinned_ids
	PackLoader.reload()
	PackLoader.set_active_map(_map)
	ContentMode.set_mode(_mode, false)


## A one-step story completed where the player stands: mission_start, mission_end and
## story_complete (add-story-pack). Nothing is saved.
func _exercise_missions(player: Player) -> void:
	var runner: MissionRunner = _bed.get("_missions")
	runner.progress.saving = false
	var here := player.global_position
	var m := Mission.from_dict({"id": "log-test", "descriptors": {}, "giver": {"x": here.x, "z": here.z},
		"objectives": [{"id": "a", "type": "go_to", "x": here.x, "z": here.z, "radius_m": 50}],
		"variants": {"fallback": {"title": "Log test", "objectives": {"a": "Here"}}}}, "test.log")
	runner.missions[m.key()] = m
	runner.stories.append({"pack_id": "test.log", "id": "log-story", "kind": "side", "missions": ["log-test"], "variants": {"fallback": {"title": "Log story"}}})
	assert_bool(runner.start(m.key())).is_true()
	for i in range(4):
		await get_tree().physics_frame


func test_events_from_the_existing_scene_and_systems(timeout := 30000) -> void:
	var session_path := PlayLog.directory.path_join(PlayLog._session + ".jsonl")
	var player: Player = _bed.get("_player")
	var car := player.vehicle
	var at := car.global_position
	var radio: Radio = _bed.get("_radio")
	radio.settings_path = "user://playlog-test-radio.cfg"
	radio.select(Radio.OFF)
	PackLoader.set_enabled(CHARACTERS, false)
	PackLoader.set_enabled(CHARACTERS, true)
	_exercise_garage(car)
	_exercise_weather_and_testing()
	_exercise_traffic(car)
	_exercise_responders(at)
	_exercise_map_and_catches(at)
	var doors: InteriorDoors = _bed.get("_interior_doors")
	var loader: InteriorLoader = _bed.get("_interior_loader")
	assert_bool(loader.enter(player, doors.doors[0])).is_true()
	await _exercise_missions(player)

	PlayLog.flush()
	var rows := await _read_when_flushed(session_path)
	var kinds := []
	for row in rows:
		kinds.append(row["kind"])
	var definitions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PlayLog.EVENTS_PATH))
	assert_array(kinds).contains(definitions.keys())
	assert_int(kinds.count("garage_entered")).is_equal(1)
	assert_int(kinds.count("police_helicopter_sight_lost")).is_equal(1)
	assert_int(kinds.count("police_helicopter_chase_lost")).is_equal(1)
	assert_int(kinds.count("go_to")).is_equal(1)
	assert_int(kinds.find("ambulance_dispatched")).is_less(kinds.find("ambulance_arrived"))
	_assert_fields(rows, "garage_entered", {"id": "garage-fixture", "driving": true})
	_assert_fields(rows, "interior_entered", {"bay": "w22517.0/3/0", "kit": "back_room"})
	_assert_fields(rows, "radio_station", {"station": Radio.OFF, "vehicle": car.vehicle_id})
	_assert_fields(rows, "weather_changed", {"kind": "rain"})
	_assert_fields(rows, "gang_fight_started", {"turf": "here", "tone": "gritty"})
	_assert_fields(rows, "gang_backup", {"via": "door", "tone": "gritty"})
	_assert_fields(rows, "turf_cleared", {"tone": "gritty"})
	_assert_fields(rows, "police_officer_hit", {"tone": "gritty"})
	_assert_fields(rows, "shot_covered", {"tone": "gritty", "source_kind": "police", "location": "legs"})
	_assert_fields(rows, "person_struck", {"tone": "gritty", "target_kind": "officer", "outcome": "stagger",
		"closing_mps": 2.0, "by_player": true})
	_assert_fields(rows, "person_hit", {"tone": "gritty", "target_kind": "officer",
		"impact": "fist", "outcome": "stagger", "confirmed": true})
	var police: PoliceManager = _bed.get("_police")
	var net_s := float(police.cfg("net_s", 0.0))
	_assert_fields(rows, "busted", {"netted": false, "reach_s": 0.0})
	_assert_fields(rows, "arrest_escaped", {"netted": true, "reach_s": 0.5})
	_assert_fields(rows, "player_netted", {
		"net_s": net_s, "refreshed": false,
		"officers_near": 0, "officers_in_cover": 0, "nearest_officer_m": -1.0,
	})
	_assert_fields(rows, "net_expired", {"held_s": net_s, "taps": 0})
	_assert_fields(rows, "net_escaped", {"taps": 1})
	_assert_fields(rows, "player_hit", {"tone": "gritty", "source_kind": "police", "impact": "bullet",
		"direction": "front", "severity": "light", "damage": 1.0})
	_assert_fields(rows, "player_low_health", {"tone": "gritty", "entered": true, "health_fraction": 0.29})
	_assert_fields(rows, "pickup_taken", {"kind": "health", "tone": "gritty", "amount": 40.0, "dropped": false})
	_assert_fields(rows, "vehicle_entered", {"kind": "helicopter", "helicopter": true})
	_assert_fields(rows, "traffic_night_headlights", {"count": 1.0, "driving": true})
	_assert_fields(rows, "pack_toggled", {"id": CHARACTERS, "kind": "character", "enabled": false})
	_assert_fields(rows, "pack_toggled", {"id": CHARACTERS, "kind": "character", "enabled": true})
	_assert_fields(rows, "legend_place_picked", {"kind": "helipad", "id": "test-pad"})
	_assert_fields(rows, "go_to", {"kind": "helipad", "id": "test-pad"})
	_assert_fields(rows, "tester_hour_picked", {"hour": 22.0, "auto": false})


func _exercise_garage(car: VehicleBody3D) -> void:
	var map: Minimap = _bed.get("_minimap")
	var original := map.garages
	var garage := GarageBuilder.Garage.new()
	garage.id = "garage-fixture"
	garage.tier = "garage"
	garage.floor_y = car.global_position.y
	garage.ceiling_y = garage.floor_y + 4.0
	var at := Vector2(car.global_position.x, car.global_position.z)
	garage.outer = PackedVector2Array([
		at + Vector2(-5, -5), at + Vector2(5, -5), at + Vector2(5, 5), at + Vector2(-5, 5),
	])
	map.garages = [garage]
	map._process(0.0)
	map._process(0.0)
	map.garages = original


func _exercise_weather_and_testing() -> void:
	var weather: WeatherController = _bed.get("_weather")
	var menu: PauseMenu = _bed.get("_pause_menu")
	var choices := menu.weather_choices()
	menu._step_weather(choices.find("rain") - choices.find("clear"))
	weather.step(float(weather.states["rain"]["transition_s"]))
	menu._step_hour(PauseMenu.TEST_HOURS.find(22.0))
	menu._step_day_minutes(1)


func _exercise_traffic(car: VehicleBody3D) -> void:
	var traffic: TrafficManager = _bed.get("_traffic")
	traffic.night = 1.0
	for offset in [Vector3(10, 0, 0), Vector3(1000, 0, 0)]:
		var agent := TrafficAgent.new()
		agent.path_id = -1
		agent.transform.origin = car.global_position + offset
		traffic.agents.append(agent)
	_bed.call("_sample_play_log")
	traffic.agents.clear()


func _exercise_responders(at: Vector3) -> void:
	var ambulance: AmbulanceManager = _bed.get("_ambulances")
	var callout := AmbulanceManager.Call.new()
	callout.at = at
	assert_bool(ambulance._dispatch(callout)).is_true()
	if callout.run != null:
		ambulance._arrive(callout.run)
	var factions: FactionManager = _bed.get("_factions")
	var turf := factions.add_turf_around(at, 30.0, 1)
	factions._set_crew(turf, FactionManager.Crew.ATTACK)
	factions._join(turf, factions._crew_members(turf, false)[0], "door")  # backup out of a door
	var beaten := factions.add_turf_around(at + Vector3(300, 0, 0), 10.0, 0)
	factions._crews[beaten]["reserve"] = 0
	for m in factions._crew_members(beaten, false):
		factions.members.erase(m)
		m.queue_free()
	factions._step_backup(beaten, false, 0.1)  # everyone gone, no reserve: cleared
	var player: Player = _bed.get("_player")
	var police: PoliceManager = _bed.get("_police")
	var officer := police.place_officer(at + Vector3.RIGHT * 3.0)
	var shooter: Shooter = _bed.get("_shooter")
	var contact: Vector3 = officer.global_position + Vector3.UP * PlayerHit.CONTACT_HEIGHT_M
	shooter.hit(shooter.fist_weapon("punch"), officer.get_meta("body"), contact, Vector3.LEFT, at)
	# A shot at the driver's legs from beside the car: the car takes it (add-hit-locations-and-cover).
	var beside := player.vehicle.global_position + player.vehicle.global_basis.x * -8.0 + Vector3.UP * 1.2
	assert_bool(police._covered(officer, beside, {"impact": "bullet"}, HitLocation.LEGS)).is_true()
	var struck := police.place_officer(at + Vector3.LEFT * 3.0)
	assert_str(police.strike_officer(struck, player.vehicle, Vector3.LEFT * 2.0, 2.0)).is_equal("stagger")
	police.park_helicopter()
	police.wanted.set_stars(3)
	police._step_helicopter(player.vehicle)
	var helicopter := police.helicopter
	assert_object(helicopter).is_not_null()
	if helicopter != null:
		helicopter.state = PoliceHelicopter.State.CHASE
		helicopter._sees = true  # it had visual contact before the target moved out of range
		helicopter.global_position = at + Vector3.UP * (helicopter.tun("sight_m") + 100.0)
		helicopter._physics_process(0.01)
		helicopter._physics_process(0.01)
	police.wanted.set_stars(2)
	police._step_helicopter(player.vehicle)
	police._step_helicopter(player.vehicle)


func _exercise_map_and_catches(at: Vector3) -> void:
	var player: Player = _bed.get("_player")
	var police: PoliceManager = _bed.get("_police")
	var overview: OverviewMap = _bed.get("_overview")
	var place := Services.Place.new()
	place.id = "test-pad"
	place.kind = "helipad"
	place.at = at
	overview.legend.places = [place]
	overview.legend.level = MapLegend.Level.PLACES
	overview.legend.kind = place.kind
	overview.legend.go_to_enabled = true
	overview.legend.rebuild()
	overview.legend.accept()
	overview.legend.go_to()  # refused while wanted
	police.busted.emit()
	overview.legend.go_to()  # accepted after clearing the chase
	# A fall out of the world (the safety net puts the player back), and a fire action left
	# pressed with no button held (released and logged).
	var under := player.global_position
	var ground := (_bed.get("_pack") as MapPack).ground_height(under.x, under.z)
	player.global_position = Vector3(under.x, ground - 40.0, under.z)
	_bed.call("_catch_fallen_player")
	assert_float(player.global_position.y).is_greater(ground - 5.0)
	Input.action_press("fire")
	assert_bool((_bed.get("_shooter") as Shooter).fire_held()).is_false()
	_exercise_net_events(player, police)
	player.health = player.max_health * player.config.low_health_fraction
	var attacker: Vector3 = player.global_position - player.aim_transform().basis.z * 5.0
	police.player_hit.emit(PlayerHit.new("police", "bullet", attacker, 1.0))
	var pickups: PickupManager = _bed.get("_pickups")
	assert_int(pickups.placed.size()).override_failure_message("the proving ground's pickups did not load").is_greater_equal(4)
	pickups.place("health", player.global_position, 60.0, "test-kit")
	pickups.step(0.016)
	var heli := FlyableHelicopter.new()
	_bed.add_child(heli)
	heli.global_position = at
	player.enter_vehicle(heli)
	_bed.call("_receive_player_hit", PlayerHit.new("wreck", "blast", at, player.health))


func _exercise_net_events(player: Player, police: PoliceManager) -> void:
	ContentMode.set_mode("clean", false)
	var seconds := float(police.cfg("net_s", 0.0))
	var attacker := player.global_position + Vector3.BACK * 5.0
	police.player_hit.emit(PlayerHit.new("police", "net", attacker, 0.0, seconds))
	player._step_police_net(seconds, false)
	player._step_police_net(float(police.cfg("net_immunity_s", 0.0)), false)
	police.player_hit.emit(PlayerHit.new("police", "net", attacker, 0.0, seconds))
	var officer := police.place_officer(player.global_position + Vector3.RIGHT)
	police._check_busted(0.5)
	var tap_cut := float(police.cfg("net_tap_cut_s", 0.0))
	player._step_police_net(seconds - tap_cut * 0.5, true)
	officer.global_position = attacker
	police._check_busted(0.1)
	police.reset()
	ContentMode.set_mode("gritty", false)


func _assert_fields(rows: Array[Dictionary], kind: String, fields: Dictionary) -> void:
	for row in rows:
		if row["kind"] == kind and fields.keys().all(func(key: String) -> bool: return row["fields"].get(key) == fields[key]):
			return
	assert_bool(false).override_failure_message("Missing %s with fields %s" % [kind, fields]).is_true()


func _read_when_flushed(path: String) -> Array[Dictionary]:
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			var contents := FileAccess.get_file_as_string(path)
			if contents.contains('"kind":"wasted"') and contents.ends_with("\n"):
				var rows: Array[Dictionary] = []
				for line in contents.split("\n", false):
					rows.append(JSON.parse_string(line))
				return rows
		await get_tree().create_timer(0.01).timeout
	return []
