extends GdUnitTestSuite
## update-gang-guards-item: while a mission item the faction guards lies in its turf, the leader
## stands sentry by it, the patrol keeps within alert_call_m of it so it can answer, the sentry's
## sighting puts the whole crew on alert, and once the item is carried everyone patrols the whole
## turf again. The mission runner reports the guarded spot from the mission's `guarded_by`.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const ITEM := Vector3(10.0, 0.0, 10.0)

var _mode_before: String
var _guard: Vector3 = ITEM


func before_test() -> void:
	_mode_before = ContentMode.current
	_guard = ITEM


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


class Rig:
	extends RefCounted
	var holder: Node3D
	var player: Player
	var factions: FactionManager
	var turf: int


## A flat floor, the player far outside the turf, and a 120 m turf whose crew guards `_guard`.
func _setup() -> Rig:
	var r := Rig.new()
	r.holder = auto_free(Node3D.new())
	add_child(r.holder)
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800, 1, 800)
	shape.shape = box
	floor.add_child(shape)
	r.holder.add_child(floor)
	floor.position = Vector3(0, -0.5, 0)
	r.player = auto_free(PLAYER_SCENE.instantiate())
	r.holder.add_child(r.player)
	r.player.set_physics_process(false)
	r.player.global_position = Vector3(300, 0, 0)
	r.factions = auto_free(FactionManager.new())
	r.factions.holder = r.holder
	r.factions.targets = [r.player]
	r.factions.guard_at = func(_id: String) -> Vector3: return _guard
	add_child(r.factions)
	r.factions.set_physics_process(false)
	r.factions.config["alert_call_m"] = 20.0
	for f in r.factions.factions:
		f.erase("alert_call_m")
		f.erase("sentry_m")
	r.turf = r.factions.add_turf_around(Vector3.ZERO, 60.0, 4)
	return r


func _steps(r: Rig, n: int, delta: float = 1.0 / 60.0) -> void:
	for i in range(n):
		r.factions._physics_process(delta)


func _leader(r: Rig) -> GangMember:
	for m in r.factions._crew_members(r.turf, false):
		if m.leader:
			return m
	return null


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func test_the_sentry_spawns_by_the_item_and_stays_there() -> void:
	var r := _setup()
	var reach := float(r.factions.config.get("sentry_m", 2.0)) + 0.3
	assert_float(_flat(_leader(r).global_position, ITEM)).is_less_equal(reach)
	_steps(r, 60 * 20)
	assert_float(_flat(_leader(r).global_position, ITEM)).is_less_equal(reach)


func test_the_patrol_keeps_within_alert_reach_of_the_item() -> void:
	var r := _setup()
	var t := r.factions.turfs[r.turf]
	for i in range(60):
		assert_float(_flat(r.factions._waypoint(t), ITEM)).is_less_equal(20.0)
	_steps(r, 60 * 30)
	for m in r.factions._crew_members(r.turf, false):
		assert_float(_flat(m.global_position, ITEM)).is_less_equal(20.0 + 2.0)


func test_without_a_guarded_item_the_patrol_ranges_over_the_whole_turf() -> void:
	_guard = Vector3.INF
	var r := _setup()
	var t := r.factions.turfs[r.turf]
	var far := 0
	for i in range(60):
		if _flat(r.factions._waypoint(t), ITEM) > 20.0:
			far += 1
	assert_int(far).is_greater(0)


func test_the_item_carried_off_sends_the_sentry_back_on_patrol() -> void:
	var r := _setup()
	_steps(r, 10)
	assert_bool(_leader(r).goal == Vector3.INF).is_true()  # standing its post
	_guard = Vector3.INF  # picked up
	_steps(r, 10)
	assert_bool(_leader(r).goal != Vector3.INF or _leader(r).pause_t > 0.0).is_true()
	assert_bool(r.factions.home(r.factions.turfs[r.turf]) == ITEM).is_false()


func test_a_sentry_takes_its_post_when_the_item_turns_up_out_of_sight() -> void:
	_guard = Vector3.INF
	var r := _setup()
	assert_float(_flat(_leader(r).global_position, ITEM)).is_greater(4.0)  # the turf's centre walk point is (0,0)
	_guard = ITEM  # the mission starts: the bone is placed
	_steps(r, 1)
	assert_float(_flat(_leader(r).global_position, ITEM)).is_less_equal(2.5)


func test_the_sentry_seeing_the_player_puts_the_whole_crew_on_alert() -> void:
	var r := _setup()
	_steps(r, 2)
	assert_int(r.factions.crew_state(r.turf)).is_equal(FactionManager.Crew.PATROL)
	r.player.global_position = ITEM + Vector3(5.0, 0.0, 0.0)  # slipped past the patrol
	_steps(r, 2)
	assert_int(r.factions.crew_state(r.turf)).is_equal(FactionManager.Crew.ALERT)
	for m in r.factions._crew_members(r.turf):
		assert_int(m.state).is_equal(GangMember.State.ALERT)


func test_the_mission_runner_reports_the_guarded_grab_until_the_item_is_taken() -> void:
	var runner := MissionRunner.new()
	runner.ground = func(_x: float, _z: float) -> float: return 0.0
	var m := Mission.from_dict({"id": "bone", "objectives": [
		{"id": "find", "type": "go_to", "x": 40, "z": 0, "radius_m": 20},
		{"id": "grab", "type": "grab", "x": 40, "z": 5, "radius_m": 2, "guarded_by": "alley-cats"},
		{"id": "home", "type": "go_to", "x": 0, "z": 0, "radius_m": 5}]}, "pack")
	runner.state = MissionState.new()
	runner.state.mission = m
	runner.state.start(1)
	assert_vector(runner.guarded_spot("alley-cats")).is_equal(Vector3(40, 0, 5))  # finding it: already guarded
	assert_vector(runner.guarded_spot("double-cross")).is_equal(Vector3.INF)
	runner.state.step = 1
	runner.state.item_at = Vector3(40, 0, 5)
	assert_vector(runner.guarded_spot("alley-cats")).is_equal(Vector3(40, 0, 5))
	runner.state.holder = 1  # grabbed
	assert_vector(runner.guarded_spot("alley-cats")).is_equal(Vector3.INF)
	runner.free()


func test_a_patrol_out_of_reach_moves_in_when_the_item_turns_up_out_of_sight() -> void:
	_guard = Vector3.INF
	var r := _setup()
	_guard = ITEM
	_steps(r, 1)
	for m in r.factions._crew_members(r.turf, false):
		assert_float(_flat(m.global_position, ITEM)).is_less_equal(20.0 + 0.5)


## Review (#404): a turf that names no faction belongs to the first one, and guards for it.
func test_a_turf_without_a_faction_guards_for_the_first_faction() -> void:
	var r := _setup()
	var first := str(r.factions.factions[0].get("id", ""))
	var asked: Array[String] = []
	r.factions.guard_at = func(id: String) -> Vector3:
		asked.append(id)
		return ITEM
	var t := r.factions.turfs[r.turf]
	t.faction = ""
	assert_vector(r.factions.guarded(t)).is_equal(ITEM)
	assert_bool(asked.has(first)).is_true()
	assert_bool(asked.has("")).is_false()


## Review (#404): the crew's home follows the item once it turns up or is carried away.
func test_the_crews_home_follows_the_guarded_item() -> void:
	_guard = Vector3.INF
	var r := _setup()
	var away := r.factions._home_of(r.turf)
	_guard = ITEM
	r.factions._post_sentry(r.turf)
	assert_vector(r.factions._home_of(r.turf)).is_equal(ITEM)
	_guard = Vector3.INF
	r.factions._post_sentry(r.turf)
	assert_vector(r.factions._home_of(r.turf)).is_equal(away)


## Review (#404): with two grabs, the item out belongs to the grab that placed it.
func test_a_second_grabs_item_is_guarded_by_its_own_faction() -> void:
	var runner := MissionRunner.new()
	runner.ground = func(_x: float, _z: float) -> float: return 0.0
	var m := Mission.from_dict({"id": "two", "objectives": [
		{"id": "a", "type": "grab", "x": 40, "z": 5, "radius_m": 2, "guarded_by": "faction-a"},
		{"id": "drop-a", "type": "go_to", "x": 0, "z": 0, "radius_m": 5},
		{"id": "b", "type": "grab", "x": 80, "z": 5, "radius_m": 2, "guarded_by": "faction-b"},
		{"id": "drop-b", "type": "go_to", "x": 0, "z": 0, "radius_m": 5}]}, "pack")
	runner.state = MissionState.new()
	runner.state.mission = m
	runner.state.start(1)
	runner.state.step = 2
	runner.state.item_at = Vector3(80, 0, 5)
	assert_vector(runner.guarded_spot("faction-b")).is_equal(Vector3(80, 0, 5))
	assert_vector(runner.guarded_spot("faction-a")).is_equal(Vector3.INF)
	runner.state.step = 1  # between the grabs, the item handed in: B's is next
	runner.state.item_at = Vector3.INF
	assert_vector(runner.guarded_spot("faction-b")).is_equal(Vector3(80, 0, 5))
	runner.free()
