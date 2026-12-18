extends GdUnitTestSuite
## add-hostile-gang: factions load as data with a variant per tone, a crew of five and a leader
## spawns on its turf, the threat machine warns then attacks a player it sees in turf and
## leaves them alone outside it, hits on members follow the mode data (down in gritty, tagged
## out in clean, never a lethal weapon in clean), the crew flees when outnumbered and downed
## members respawn, heat rises and drains, member gunfire is the member's crime and an officer
## who saw it fights the crew without touching the player's stars, and a guest mirrors the
## host's members from a snapshot and forwards its hits.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


func _use_mode(mode: String) -> void:
	assert_bool(ContentMode.set_mode(mode, false)).is_true()


class Rig:
	extends RefCounted
	var holder: Node3D
	var player: Player
	var wanted: Wanted
	var police: PoliceManager
	var factions: FactionManager


## A flat floor, a player at the origin, the police and a faction manager with no turf yet.
func _setup(with_police: bool = true) -> Rig:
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
	r.player.global_position = Vector3(0, 1, 0)
	r.wanted = auto_free(Wanted.new())
	r.wanted.config["police_per_star"] = [0, 0, 0, 0]
	add_child(r.wanted)
	if with_police:
		r.police = auto_free(PoliceManager.new())
		r.police.wanted = r.wanted
		r.police.player = r.player
		r.police.holder = r.holder
		add_child(r.police)
	r.factions = auto_free(FactionManager.new())
	r.factions.holder = r.holder
	r.factions.targets = [r.player]
	r.factions.police = r.police
	r.factions.wanted = r.wanted
	add_child(r.factions)
	if r.police != null:
		r.police.factions = r.factions
	return r


func _steps(r: Rig, n: int, delta: float = 1.0 / 60.0) -> void:
	for i in range(n):
		r.factions._physics_process(delta)


## A tunable the faction's own data would otherwise override.
func _tune(r: Rig, key: String, value: Variant) -> void:
	r.factions.config[key] = value
	for f in r.factions.factions:
		f[key] = value


func test_gang_pursuers_follow_their_floor_when_the_player_jumps() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.set_physics_process(false)
	r.player.global_position = Vector3(8.0, 1.5, 0.0)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.global_position = Vector3.ZERO
	member.role_ranged = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	var faction := r.factions.faction(member.faction_id)
	for i in range(30):
		r.factions._attack(member, r.player, faction, 1.0 / 60.0)
	assert_float(member.global_position.y).is_zero()
	assert_float(member.global_position.x).is_greater(1.0)


func test_a_gang_member_rushing_the_player_stops_at_a_wall() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.set_physics_process(false)
	r.player.global_position = Vector3(8.0, 0.0, 0.0)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.global_position = Vector3.ZERO
	member.role_ranged = false
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 4, 60)
	shape.shape = box
	wall.add_child(shape)
	r.holder.add_child(wall)
	wall.global_position = Vector3(4, 2, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var faction := r.factions.faction(member.faction_id)
	var furthest := -INF
	for i in range(180):
		r.factions._attack(member, r.player, faction, 1.0 / 60.0)
		furthest = maxf(furthest, member.global_position.x)
	assert_float(furthest).override_failure_message("the member walked into the wall").is_less(3.75)
	assert_float(furthest).is_greater(3.0)


## #290: a stagger near a wall pushed a member into it, and from inside a walker may walk out
## the far side.
func test_a_stagger_stops_at_a_wall_behind_the_member() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.global_position = Vector3(3.2, 0, 0)  # a body (0.32 m) plus 0.23 m of room before the wall's face at 3.75
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 4, 60)
	shape.shape = box
	wall.add_child(shape)
	r.holder.add_child(wall)
	wall.global_position = Vector3(4, 2, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	r.factions._stagger(member, Vector3(0, 0, 0))  # hit from the open side, pushed toward the wall
	assert_float(member.global_position.x).override_failure_message("the stagger pushed the member into the wall: x %.2f" % member.global_position.x).is_less_equal(3.75 - 0.3)
	assert_float(member.global_position.x).override_failure_message("no rock back at all").is_greater(3.2)
	assert_float(member.stagger_t).is_greater(0.0)


func test_a_stagger_in_the_open_still_rocks_the_member_back() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.global_position = Vector3(2, 0, 0)
	await get_tree().physics_frame
	r.factions._stagger(member, Vector3(0, 0, 0))
	assert_float(member.global_position.x).is_equal_approx(2.0 + float(r.factions.config.get("stagger_push_m", 0.5)), 0.01)


# --- add-car-strikes-on-foot ---


func test_a_car_throws_a_gang_member_in_gritty_and_the_crew_attacks() -> void:
	ContentMode.set_mode("gritty", false)
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	var car: VehicleBody3D = auto_free(VehicleBody3D.new())
	r.holder.add_child(car)
	r.player.vehicle = car  # the player's own car: the crew turns on them
	var downs: Array = []
	r.factions.member_down.connect(func(at: Vector3) -> void: downs.append(at))
	var result := r.factions.strike_member(member, car, Vector3(11, 0, 0))
	r.player.vehicle = null
	assert_str(result).is_equal("down")
	assert_bool(r.factions.in_fight(member)).is_false()
	assert_object(member.ragdoll).is_not_null()
	assert_int(downs.size()).override_failure_message("a struck member can drop health like any downed one").is_equal(1)
	assert_int(int(r.factions._crews[index]["state"])).is_equal(FactionManager.Crew.ATTACK)


func test_clean_a_car_tags_a_gang_member_out_and_never_throws() -> void:
	ContentMode.set_mode("clean", false)
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	assert_str(r.factions.strike_member(member, null, Vector3(11, 0, 0))).is_equal("tagged")
	assert_object(member.ragdoll).is_null()
	ContentMode.set_mode("gritty", false)


func test_a_slow_car_only_staggers_a_gang_member() -> void:
	ContentMode.set_mode("gritty", false)
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	assert_str(r.factions.strike_member(member, null, Vector3(2, 0, 0))).is_equal("stagger")
	assert_bool(r.factions.in_fight(member)).is_true()


func test_a_guest_forwards_its_own_cars_strike() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	var car: VehicleBody3D = auto_free(VehicleBody3D.new())
	r.holder.add_child(car)
	r.player.vehicle = car
	r.factions.mirror = true
	var sent: Array = []
	r.factions.on_guest_strike = func(seed: int, vel: Vector3, closing: float) -> void: sent.append(seed)
	assert_str(r.factions.strike_member(member, car, Vector3(11, 0, 0))).is_equal("sent")
	assert_array(sent).is_equal([member.seed])
	assert_bool(r.factions.in_fight(member)).override_failure_message("a guest decides nothing").is_true()
	assert_str(r.factions.strike_member(member, null, Vector3(11, 0, 0))).override_failure_message("someone else's car is not the guest's to report").is_equal("")
	r.factions.mirror = false
	r.player.vehicle = null


func test_a_glancing_car_only_staggers_however_fast_it_goes() -> void:
	ContentMode.set_mode("gritty", false)
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	# 8.25 m/s, but closing on the member at only 2 m/s: a brush, not a strike.
	assert_str(r.factions.strike_member(member, null, Vector3(8, 0, -2), 2.0)).is_equal("stagger")
	assert_bool(r.factions.in_fight(member)).is_true()


func test_a_member_riding_the_faction_car_is_never_struck() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.in_car = true
	assert_str(r.factions.strike_member(member, null, Vector3(11, 0, 0))).is_equal("")
	member.in_car = false


func test_a_guests_strike_downs_the_member_but_does_not_send_the_crew_at_the_host() -> void:
	ContentMode.set_mode("gritty", false)
	var r := _setup(false)
	r.factions.set_physics_process(false)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	var before := int(r.factions._crews[index]["state"])
	assert_str(r.factions.strike_member(member, null, Vector3(11, 0, 0), -1.0, true)).is_equal("down")
	assert_int(int(r.factions._crews[index]["state"])).is_equal(before)


func test_a_member_sees_a_player_in_the_open_but_not_behind_a_wall() -> void:
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.set_physics_process(false)
	r.player.global_position = Vector3(8.0, 0.0, 0.0)
	var index := r.factions.add_turf_around(Vector3.ZERO, 10.0)
	var member := r.factions._crew_members(index)[0]
	member.global_position = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(r.factions._sees(member, r.player)).override_failure_message("the sight line stopped at the player's own body").is_true()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 4, 6)
	shape.shape = box
	wall.add_child(shape)
	r.holder.add_child(wall)
	wall.global_position = Vector3(4, 2, 0)
	await get_tree().physics_frame
	assert_bool(r.factions._sees(member, r.player)).is_false()
	member.global_position = Vector3(4, 0, 0)  # standing inside the wall
	assert_bool(r.factions._sees(member, r.player)).override_failure_message("seen from inside a wall").is_false()


func test_factions_load_with_a_variant_per_tone_and_five_plus_a_leader() -> void:
	var r := _setup(false)
	var f := r.factions.faction("double-cross")
	assert_str(str(f["id"])).is_equal("double-cross")
	assert_int(int(f["crew"]["members"])).is_equal(5)
	_use_mode("clean")
	assert_str(str(r.factions.variant(f)["tag"])).is_equal("Tag, you're it!")
	assert_bool(bool(r.factions.weapon("gun").get("lethal", true))).is_false()
	_use_mode("gritty")
	assert_bool(bool(r.factions.weapon("gun").get("lethal", false))).is_true()


func test_a_crew_spawns_on_its_turf_with_one_leader_and_stays_home() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.player.global_position = Vector3(300, 1, 0)  # well outside
	var i := r.factions.add_turf_around(Vector3(60, 0, 0), 30.0)
	assert_int(r.factions.members.size()).is_equal(6)
	var leaders := 0
	for m in r.factions.members:
		if m.leader:
			leaders += 1
		assert_bool(r.factions.turfs[i].contains(m.global_position, 1.0)).is_true()
		assert_bool(m.weapon.is_empty()).is_false()
	assert_int(leaders).is_equal(1)
	_steps(r, 120)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.PATROL)
	for m in r.factions.members:
		assert_bool(r.factions.turfs[i].contains(m.global_position, 3.0)).is_true()
	assert_float(r.factions.heat(i)).is_equal(0.0)


func test_a_seen_player_in_turf_is_warned_then_attacked_and_hurt_in_gritty() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	var hurt: Array[float] = []
	r.factions.hurt.connect(func(d: float) -> void: hurt.append(d))
	var warnings: Array[String] = []
	r.factions.warned.connect(func(t: String, _at: Vector3) -> void: warnings.append(t))
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.5)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(5, 1, 0)
	_steps(r, 6)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ALERT)
	assert_array(warnings).is_equal(["Wrong turf."])
	_steps(r, 60 * 3)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)
	assert_bool(hurt.size() > 0).is_true()
	assert_float(r.factions.heat(i)).is_greater(0.0)


func test_in_clean_the_crew_tags_and_never_hurts() -> void:
	_use_mode("clean")
	var r := _setup(false)
	var hurt: Array[float] = []
	var tagged: Array[int] = []
	r.factions.hurt.connect(func(d: float) -> void: hurt.append(d))
	r.factions.tagged.connect(func(n: int) -> void: tagged.append(n))
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.2)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(4, 1, 0)
	_steps(r, 60 * 4)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)
	assert_int(hurt.size()).is_equal(0)
	assert_bool(tagged.size() > 0).is_true()
	for m in r.factions.members:
		assert_bool(bool(m.weapon.get("lethal", false))).is_false()


func test_outside_the_turf_nobody_comes() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.config["sight_los"] = false
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 20.0)
	r.player.global_position = Vector3(40, 1, 0)  # 20 m past the edge, within sight
	_steps(r, 60 * 3)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.PATROL)
	for m in r.factions.members:
		assert_bool(r.factions.turfs[i].contains(m.global_position, 3.0)).is_true()


func test_a_hit_member_goes_down_in_gritty_and_tags_out_in_clean_then_respawns() -> void:
	var r := _setup(false)
	_use_mode("gritty")
	_tune(r, "respawn_s", 0.5)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var m := r.factions.members[1]
	var gun := r.factions.weapon("gun")
	var result := ""
	for k in range(6):
		if r.factions.in_fight(m):
			result = r.factions.hit_member(m, gun, m.global_position + Vector3.UP, Vector3(0, 1, 10))
	assert_str(result).is_equal("down")
	assert_int(m.state).is_equal(GangMember.State.DOWN)
	assert_int(r.factions.members.size()).is_equal(5)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)  # a hit wakes the crew
	_steps(r, 60)
	assert_int(r.factions.members.size()).is_equal(6)  # the respawn is in
	_use_mode("clean")
	var m2 := r.factions.members[1]
	var brush := r.factions.weapon("melee")
	result = ""
	for k in range(6):
		if r.factions.in_fight(m2):
			result = r.factions.hit_member(m2, brush, m2.global_position + Vector3.UP, Vector3(0, 1, 10))
	assert_str(result).is_equal("tagged")
	assert_int(m2.state).is_equal(GangMember.State.TAGGED)


func test_the_crew_flees_when_more_than_half_are_down() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.1)
	_tune(r, "respawn_s", 600.0)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(3, 1, 0)
	_steps(r, 30)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)
	var gun := r.factions.weapon("gun")
	for k in range(4):
		var m := r.factions.members[0]
		for j in range(6):
			if r.factions.in_fight(m):
				r.factions.hit_member(m, gun, m.global_position + Vector3.UP, Vector3(0, 1, 10))
	_steps(r, 2)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.FLEE)


func test_heat_drains_after_leaving_the_turf() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.config["sight_los"] = false
	r.factions.config["heat"] = {"rise_per_s": 1.0, "fall_per_s": 1.0, "out_of_turf_s": 0.5, "car_at": 2.0}
	var f := r.factions.factions[0]
	f.erase("heat")
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(5, 1, 0)
	_steps(r, 30)
	assert_float(r.factions.heat(i)).is_greater(0.3)
	r.player.global_position = Vector3(300, 1, 0)
	_steps(r, 60 * 3)
	assert_float(r.factions.heat(i)).is_equal(0.0)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.PATROL)


func test_member_gunfire_is_the_members_crime_and_officers_fight_the_crew() -> void:
	_use_mode("gritty")
	var r := _setup(true)
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.1)
	r.factions.config["hold_range_m"] = [1.0, 40.0]
	r.factions.config["flee_officers_m"] = 5.0  # the crew would flee the arriving officer; keep them fighting here
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	for m in r.factions.members:
		m.role_ranged = true
		m.weapon = r.factions.weapon("gun")
	r.player.global_position = Vector3(6, 1, 0)
	var officer := r.police.place_officer(Vector3(0, 0, 20))  # in sight of the turf
	r.wanted.police_positions = PackedVector3Array([officer.global_position])
	_steps(r, 60 * 2)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)
	assert_int(r.wanted.stars).is_equal(0)  # the crew's shots are theirs
	assert_object(r.police.gang_target).is_not_null()
	# The officer steps at the nearest member, not the player.
	var before := officer.global_position
	r.police._physics_process(1.0 / 60.0)
	var member := r.police._nearest_member(before)
	assert_object(member).is_not_null()
	assert_float(officer.global_position.distance_to(member.global_position)).is_less(before.distance_to(member.global_position))


func test_a_guest_mirrors_the_crew_from_a_snapshot_and_forwards_hits() -> void:
	_use_mode("gritty")
	var host := _setup(false)
	var i := host.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var guest := _setup(false)
	guest.factions.mirror = true
	var forwarded: Array = []
	guest.factions.on_guest_hit = func(turf: int, seed: int, weapon_id: String, _pos: Vector3, _from: Vector3) -> void:
		forwarded.append([turf, seed, weapon_id])
	guest.factions.setup_turfs(host.factions.turfs)
	var data := host.factions.snapshot(Vector3.ZERO, 500.0)
	assert_int(data.size()).is_equal(6 * FactionManager.SNAPSHOT_STRIDE)
	guest.factions.apply_snapshot(data)
	assert_int(guest.factions.members.size()).is_equal(6)
	var hm := host.factions.members[2]
	var gm := guest.factions.member_by_seed(hm.seed)
	assert_object(gm).is_not_null()
	assert_vector(gm.global_position).is_equal_approx(hm.global_position, Vector3.ONE * 0.01)
	assert_bool(gm.leader).is_equal(hm.leader)
	assert_str(guest.factions.hit_member(gm, host.factions.weapon("gun"), gm.global_position, Vector3.ZERO)).is_equal("sent")
	assert_array(forwarded).is_equal([[i, hm.seed, "gun"]])
	# A member the host dropped vanishes on the guest with the next snapshot.
	host.factions.members.erase(hm)
	hm.queue_free()
	guest.factions.apply_snapshot(host.factions.snapshot(Vector3.ZERO, 500.0))
	assert_int(guest.factions.members.size()).is_equal(5)


## Deck, 2026-12-07 (gritty): after one member was shot and left standing, the crew never
## swarmed again. One badly hurt member may back off, but the rest keep fighting.
func test_one_wounded_member_does_not_send_the_whole_crew_running() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	var hurt: Array[float] = []
	r.factions.hurt.connect(func(d: float) -> void: hurt.append(d))
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.1)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(3, 1, 0)
	_steps(r, 30)
	assert_int(r.factions.crew_state(i)).is_equal(FactionManager.Crew.ATTACK)
	var wounded: GangMember = r.factions.members[1]
	wounded.hp = wounded.toughness * 0.2
	hurt.clear()
	var states: Array[int] = []
	for k in range(60 * 6):
		r.factions._physics_process(1.0 / 60.0)
		var s := r.factions.crew_state(i)
		if states.is_empty() or states[-1] != s:
			states.append(s)
	assert_array(states).override_failure_message("crew states after one wound: %s" % [states]).is_equal([FactionManager.Crew.ATTACK])
	assert_bool(hurt.size() > 0).override_failure_message("the crew stopped hurting the player").is_true()
	assert_int(wounded.state).override_failure_message("the wounded member stayed in the fight").is_equal(GangMember.State.FLEE)


## Deck, 2026-12-07 (gritty): fights after the first started only when the player shot first.
## A crew that has fought and regrouped still warns and attacks a player it sees in its turf.
func test_after_a_fight_and_regroup_the_crew_attacks_on_sight_again() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.config["sight_los"] = false
	_tune(r, "warning_s", 0.1)
	_tune(r, "respawn_s", 2.0)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	r.player.global_position = Vector3(3, 1, 0)
	_steps(r, 30)
	var gun := r.factions.weapon("gun")
	var m := r.factions.members[2]
	for j in range(8):
		if r.factions.in_fight(m):
			r.factions.hit_member(m, gun, m.global_position + Vector3.UP, Vector3(0, 1, 10))
	var attacks := 0
	var last := r.factions.crew_state(i)
	for k in range(60 * 40):
		r.factions._physics_process(1.0 / 60.0)
		var s := r.factions.crew_state(i)
		if s != last and s == FactionManager.Crew.ATTACK:
			attacks += 1
		last = s
	assert_int(last).override_failure_message("crew ended in state %d with the player standing in its turf" % last).is_equal(FactionManager.Crew.ATTACK)


## Deck, 2026-12-10: the gang's own car drove through its crew at home and pushed two members
## down the street, staggering them ten times a second. Their own car only ever makes them step
## aside (never a throw), a slow car's nudge pushes them out of its path rather than ahead of it,
## and a car leaning on a member still reeling doesn't stack staggers.
func test_a_gangs_own_car_only_nudges_its_members_aside_and_staggers_do_not_stack() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var m := r.factions.members[1]
	m.global_position = Vector3(0.6, 0, -2)
	var own: VehicleBody3D = auto_free(VehicleBody3D.new())
	own.set_meta("faction", m.faction_id)
	r.holder.add_child(own)
	own.global_position = Vector3(0, 0, 0)
	var fast := Vector3.FORWARD * 12.0  # well past strike_mps: would throw anyone else
	assert_str(r.factions.strike_member(m, own, fast, 12.0)).is_equal("stagger")
	assert_bool(r.factions.downed.has(m)).is_false()
	assert_float(m.global_position.x).is_greater(0.6)  # stepped aside, to its side of the car
	assert_float(m.global_position.z).is_equal_approx(-2.0, 0.05)  # not pushed ahead
	assert_str(r.factions.strike_member(m, own, fast, 12.0)).is_equal("")  # still reeling
	var rival: VehicleBody3D = auto_free(VehicleBody3D.new())
	rival.set_meta("faction", "someone-else")
	assert_bool(m.body.sensor.ignore.is_valid() and bool(m.body.sensor.ignore.call(rival))).is_false()


## ---- update-gang-backup ----


func _down(r: Rig, m: GangMember) -> void:
	var gun := r.factions.weapon("gun")
	for k in range(8):
		if r.factions.in_fight(m):
			r.factions.hit_member(m, gun, m.global_position + Vector3.UP, m.global_position + Vector3(0, 1, 10))


func _backup_tune(r: Rig, key: String, value: Variant) -> void:
	(r.factions.config["backup"] as Dictionary)[key] = value


## A camera at the player's eyes looking down -Z, so +Z is behind them.
func _camera(r: Rig) -> Camera3D:
	var cam: Camera3D = auto_free(Camera3D.new())
	r.holder.add_child(cam)
	cam.global_position = Vector3(0, 1.6, 0)
	cam.look_at(Vector3(0, 1.6, -10), Vector3.UP)
	cam.make_current()
	return cam


func test_backup_runs_out_with_the_reserve() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	(r.factions.factions[0]["crew"] as Dictionary)["reserve"] = 1
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	assert_int(r.factions.reserve(i)).is_equal(1)
	_down(r, r.factions.members[1])
	_down(r, r.factions.members[1])
	assert_int(r.factions.members.size()).is_equal(4)
	_steps(r, 30)
	assert_int(r.factions.members.size()).is_equal(5)  # one replacement: the reserve had one
	assert_int(r.factions.reserve(i)).is_equal(0)
	_steps(r, 120)
	assert_int(r.factions.members.size()).is_equal(5)


func test_backup_comes_out_of_a_door_out_of_sight() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	_camera(r)
	r.factions.doors = [Vector3(0, 0, -40), Vector3(0, 0, 40)]  # in view ahead; behind the player
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var before := r.factions.members.duplicate()
	_down(r, r.factions.members[1])
	_steps(r, 30)
	var arrived: GangMember = null
	for m in r.factions.members:
		if not before.has(m):
			arrived = m
	assert_object(arrived).is_not_null()
	assert_float(arrived.global_position.distance_to(Vector3(0, 0, 40))).is_less(4.0)  # out of the door behind (it may have set off)
	assert_int(arrived.state).is_equal(FactionManager._member_state_for(r.factions.crew_state(i)))


func test_nobody_appears_in_view_or_beside_the_player() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	_camera(r)
	r.factions.doors = [Vector3(0, 0, -40), Vector3(0, 0, 10)]  # in view; behind but too close
	r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var before := r.factions.members.duplicate()
	_down(r, r.factions.members[1])
	_steps(r, 30)
	for m in r.factions.members:
		if not before.has(m):
			assert_bool(PlayerSight.sees(r.holder.get_world_3d().direct_space_state, m.global_position, r.holder.get_viewport().get_camera_3d(), [], 220.0)).is_false()
			assert_float(m.global_position.distance_to(r.player.global_position)).is_greater_equal(25.0)


func test_a_body_goes_only_once_nobody_sees_it() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 600.0)
	_backup_tune(r, "body_clear_s", 0.1)
	var cam := _camera(r)
	r.factions.add_turf_around(Vector3(0, 0, -15), 10.0)
	var m := r.factions.members[1]
	m.global_position = Vector3(0, 0, -12)
	_down(r, m)
	_steps(r, 30)
	assert_bool(r.factions.downed.has(m)).override_failure_message("a body in view vanished").is_true()
	cam.look_at(Vector3(0, 1.6, 10), Vector3.UP)  # the player turns away
	_steps(r, 5)
	assert_bool(r.factions.downed.has(m)).is_false()


func test_a_beaten_crew_leaves_the_turf_cleared_then_returns() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	(r.factions.factions[0]["crew"] as Dictionary)["reserve"] = 0
	_backup_tune(r, "cleared_s", 1.0)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	for m in r.factions.members.duplicate():
		_down(r, m)
	_steps(r, 2)
	assert_bool(r.factions.cleared(i)).is_true()
	assert_float(r.factions.heat(i)).is_equal(0.0)
	_steps(r, 30)
	assert_int(r.factions.members.size()).is_equal(0)  # still cleared
	_steps(r, 60)
	assert_bool(r.factions.cleared(i)).is_false()
	assert_int(r.factions.members.size()).is_equal(6)  # back after cleared_s, from out of sight
	assert_int(r.factions.reserve(i)).is_equal(0)


func test_the_reserve_refills_while_nobody_is_in_the_turf() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 600.0)
	_backup_tune(r, "refill_s", 0.5)
	(r.factions.factions[0]["crew"] as Dictionary)["reserve"] = 2
	var i := r.factions.add_turf_around(Vector3(200, 0, 0), 20.0)  # the player stands outside it
	r.factions._crews[i]["reserve"] = 0
	_steps(r, 40)
	assert_int(r.factions.reserve(i)).is_equal(1)
	_steps(r, 40)
	assert_int(r.factions.reserve(i)).is_equal(2)
	_steps(r, 40)
	assert_int(r.factions.reserve(i)).is_equal(2)  # never past the faction's reserve


func test_the_car_approach_follows_the_tone() -> void:
	_use_mode("gritty")
	assert_bool(PursuitApproach.stops_short(false)).is_true()  # on foot: stop short
	assert_bool(PursuitApproach.stops_short(true)).is_false()  # driving: ram
	_use_mode("clean")
	assert_bool(PursuitApproach.stops_short(false)).is_true()
	_use_mode("dystopia")
	assert_bool(PursuitApproach.stops_short(false)).is_false()  # runs them down
	assert_bool(PursuitApproach.stops_short(true)).is_false()
	var aim := PursuitApproach.beside(Vector3(0, 0, -50), Vector3.ZERO, 9.0, 3.0)
	assert_float(aim.distance_to(Vector3.ZERO)).is_between(9.0, 10.0)  # short of them, to the side
	assert_float(absf(aim.x)).is_equal_approx(3.0, 0.01)
	assert_float(PursuitApproach.stop_short_limit(9.0, 9.0, 60.0)).is_equal(0.0)
	assert_float(PursuitApproach.stop_short_limit(40.0, 9.0, 60.0)).is_equal(60.0)


func _road() -> RoadGraph:
	var nodes := {}
	var edges := []
	for i in range(21):
		nodes["n%d" % i] = {"id": "n%d" % i, "position": [i * 20.0, 0.0, 0.0], "ground_y": 0.0, "junction_type": "junction", "control": "none", "osm_node_ids": [i]}
	for i in range(20):
		edges.append({"id": "w%d" % i, "from": "n%d" % i, "to": "n%d" % (i + 1), "class": "residential", "polyline": [[i * 20.0, 0.0, 0.0], [(i + 1) * 20.0, 0.0, 0.0]], "length_m": 20.0, "lanes_forward": 1, "lanes_backward": 1, "oneway": false, "speed_kph": 40, "width_m": 7.0, "layer": 0, "bridge": false, "tunnel": false, "name": null, "osm_way_id": i, "control_from": "none", "control_to": "none"})
	return RoadGraph.from_dict({"nodes": nodes.values(), "edges": edges, "pedestrian_ways": [], "bus_stops": []})


## Without a door near the turf, backup rides the crew's car in from a road out of sight (it is
## seen arriving, not appearing); riders join a car on its way; once it has let them out the crew
## can send the next one.
func test_without_a_door_backup_drives_in_and_a_second_car_can_follow() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	r.factions.graph = _road()
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	_down(r, r.factions.members[1])
	_down(r, r.factions.members[1])
	_steps(r, 12)
	var car: VehicleBody3D = r.factions._crews[i]["car"]
	assert_object(car).is_not_null()
	assert_bool(bool(car.get_meta("backup", false))).is_true()
	assert_int((car.get_meta("riders") as Array).size()).is_equal(2)
	assert_float(car.global_position.distance_to(r.player.global_position)).is_greater_equal(89.0)
	r.factions._car_arrives(i, car)
	assert_object(r.factions._crews[i]["car"]).is_null()  # parked: the slot is free
	_down(r, r.factions.members[1])
	_steps(r, 12)
	var next: VehicleBody3D = r.factions._crews[i]["car"]
	assert_object(next).is_not_null()
	assert_bool(next != car).is_true()


## Review (#303): a co-op guest inside the turf stops the reserve refilling even when the host's
## player is outside.
func test_a_guest_in_the_turf_stops_the_refill() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 600.0)
	_backup_tune(r, "refill_s", 0.2)
	var i := r.factions.add_turf_around(Vector3(200, 0, 0), 20.0)  # the host's player is outside
	r.factions._crews[i]["reserve"] = 0
	var guest: Node3D = auto_free(Node3D.new())
	r.holder.add_child(guest)
	guest.global_position = Vector3(200, 0, 0)
	PlayerSight.remote_source = func() -> Array: return [guest]
	_steps(r, 40)
	PlayerSight.remote_source = Callable()
	assert_int(r.factions.reserve(i)).is_equal(0)


## Review (#303): two crews' cars each follow their own route plan.
func test_each_backup_car_keeps_its_own_route() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.graph = _road()
	var a := r.factions.add_turf_around(Vector3(0, 0, 0), 20.0)
	var b := r.factions.add_turf_around(Vector3(380, 0, 0), 20.0)
	var car_a: VehicleBody3D = r.factions._send_car(a, r.player)
	var car_b: VehicleBody3D = r.factions._send_car(b, r.player)
	assert_object(car_a).is_not_null()
	assert_object(car_b).is_not_null()
	r.factions._drive(car_a, Vector3(400, 0, 0), 1.0 / 60.0)
	r.factions._drive(car_b, Vector3(0, 0, 0), 1.0 / 60.0)
	var plan_a: Dictionary = car_a.get_meta("plan")
	var plan_b: Dictionary = car_b.get_meta("plan")
	assert_bool(plan_a.has("points") and plan_b.has("points")).is_true()
	assert_bool(plan_a["points"] == plan_b["points"]).is_false()


## Review (#303): with nowhere out of sight and away from the players, no car start is offered
## (it used to fall back to the road nearest the turf, unchecked).
func test_no_car_start_when_nowhere_is_out_of_sight() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.graph = _road()
	_backup_tune(r, "car_start_min_m", 5000.0)
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 20.0)
	assert_bool(r.factions._car_start(i) == Vector3.INF).is_true()


## add-hit-locations-and-cover: a shot to the head downs an ordinary member at once (three body
## shots otherwise); the leader takes two; a punch isn't scaled by where it lands.
func test_a_headshot_downs_a_member_at_once() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	var gun := r.factions.weapon("gun")
	var m := r.factions.members[1]
	var head := m.global_position + Vector3.UP * 1.7
	assert_str(r.factions.hit_member(m, gun, head, head + Vector3(0, 0, 10))).is_equal("down")
	var leader: GangMember = r.factions.members[0]
	assert_bool(leader.leader).is_true()
	var lhead := leader.global_position + Vector3.UP * 1.7
	assert_str(r.factions.hit_member(leader, gun, lhead, lhead + Vector3(0, 0, 10))).is_equal("stagger")
	assert_str(r.factions.hit_member(leader, gun, lhead, lhead + Vector3(0, 0, 10))).is_equal("down")
	var other := r.factions.members[1]
	var chest := other.global_position + Vector3.UP * 1.2
	assert_str(r.factions.hit_member(other, gun, chest, chest + Vector3(0, 0, 10))).is_equal("stagger")
	assert_str(HitLocation.of(Vector3.ZERO, Vector3(0, 0.4, 0), 1.8)).is_equal("legs")
	assert_bool(HitLocation.scales({"impact": "fist"})).is_false()
	assert_bool(HitLocation.scales({"impact": "bullet", "mechanic": "hitscan"})).is_true()


func _leader_of(r: Rig, index: int) -> GangMember:
	for m in r.factions._crew_members(index, false):
		if m.leader:
			return m
	return null


## A tone change rebuilds each member where it stands with the new tone's weapon.
func test_a_tone_change_rearms_the_crew_where_it_stands() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.global_position = Vector3(300, 1, 0)
	var index := r.factions.add_turf_around(Vector3.ZERO, 30.0, 3)
	var before := _leader_of(r, index)
	var at := before.global_position
	assert_bool(bool(before.weapon.get("lethal", false))).is_true()  # the leader carries the gun
	_use_mode("clean")
	var after := _leader_of(r, index)
	assert_object(after).is_not_same(before)
	assert_bool(bool(after.weapon.get("lethal", false))).is_false()
	assert_vector(after.global_position).is_equal_approx(at, Vector3.ONE * 0.01)
	assert_int(r.factions._crew_members(index, false).size()).is_equal(4)


## A crew whose clean variant is cats turns into cats with nothing in their paws.
func test_a_crew_whose_clean_variant_is_cats_turns_into_cats() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.global_position = Vector3(300, 1, 0)
	r.factions.factions.push_front({"id": "test-cats", "crew": {"members": 2},
		"variants": {"fallback": {"melee": "melee", "ranged": ""}, "clean": {"melee": "melee", "ranged": "", "body": "cat"}}})
	var index := r.factions.add_turf_around(Vector3.ZERO, 30.0, 2)
	for m in r.factions._crew_members(index, false):
		assert_object(m.animal).is_null()
	_use_mode("clean")
	for m in r.factions._crew_members(index, false):
		assert_object(m.animal).is_not_null()
		assert_bool(m.weapon.is_empty()).is_true()


func test_a_story_packs_crew_merged_before_the_manager_enters_the_tree_is_kept() -> void:
	var fm: FactionManager = auto_free(FactionManager.new())
	fm.load_data()
	var path := "user://test_story_factions.v0.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"factions": [{"id": "test-story-crew", "variants": {"fallback": {"melee": "melee"}}}]}))
	f.close()
	fm.merge_factions_file(path)
	add_child(fm)  # _ready must not reload the base factions over the merge
	assert_str(str(fm.faction("test-story-crew").get("id", ""))).is_equal("test-story-crew")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## A member riding the crew's car is rebuilt aboard: the car carries the new body, which is
## hidden and out of reach until the car lets it out.
func test_a_tone_change_keeps_a_rider_aboard_the_car() -> void:
	_use_mode("gritty")
	var r := _setup(false)
	_tune(r, "respawn_s", 0.1)
	r.factions.graph = _road()
	var i := r.factions.add_turf_around(Vector3(0, 0, 0), 30.0)
	_down(r, r.factions.members[1])
	_down(r, r.factions.members[1])
	_steps(r, 12)
	var car: VehicleBody3D = r.factions._crews[i]["car"]
	var before: Array = (car.get_meta("riders") as Array).duplicate()
	assert_int(before.size()).is_greater(0)
	_use_mode("clean")
	var riders: Array = car.get_meta("riders")
	assert_int(riders.size()).is_equal(before.size())
	for k in riders.size():
		var n: GangMember = riders[k]
		assert_object(n).is_not_same(before[k])
		assert_bool(n.in_car).is_true()
		assert_bool(n.visible).is_false()
		assert_int(n.body.collision_layer).is_equal(0)
	r.factions._car_arrives(i, car)
	for n in riders:
		assert_bool((n as GangMember).in_car).is_false()
		assert_bool((n as GangMember).visible).is_true()


## A tone change keeps a recent wound's recovery deadline and a member sitting out stays out.
func test_a_tone_change_keeps_wounds_and_sitting_out() -> void:
	_use_mode("clean")
	var r := _setup(false)
	r.factions.set_physics_process(false)
	r.player.global_position = Vector3(300, 1, 0)
	r.factions.factions.push_front({"id": "test-cats", "crew": {"members": 2},
		"variants": {"fallback": {"melee": "melee", "ranged": ""}, "clean": {"melee": "melee", "ranged": "", "body": "cat"}}})
	var index := r.factions.add_turf_around(Vector3.ZERO, 30.0, 2)
	var crew := r.factions._crew_members(index, false)
	var hurt: GangMember = crew[0]
	var sitting: GangMember = crew[1]
	hurt.last_hit = r.factions._clock - 0.5
	var wounded_at := hurt.last_hit
	var hurt_seed := hurt.seed
	sitting.dodges = 3
	r.factions._sit_out(sitting)
	var edge := sitting.sit_at
	_use_mode("gritty")
	var after := r.factions._crew_members(index, false)
	var out_of_it := 0
	for n in after:
		if n.sit_at == edge:
			out_of_it += 1
			assert_int(n.dodges).is_equal(3)
			assert_bool(n.in_fight()).is_false()
		elif n.seed == hurt_seed:
			assert_float(n.last_hit).is_equal(wounded_at)
	assert_int(out_of_it).is_equal(1)
