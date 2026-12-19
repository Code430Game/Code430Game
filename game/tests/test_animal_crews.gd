extends GdUnitTestSuite
## add-story-pack 1.5: a faction variant with `"body": "cat"` fields cats (the clean Alley Cats).
## A cat trips the player (a tag, no damage), paint never marks one (it flinches, dodges, and
## after a few runs to the turf's edge and sits out), a car sends one leaping clear for good, a
## burst nearby (the paint balloon's hook) sends cats leaping away to pause and come back, and
## the same faction in gritty is a human crew.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const PAINT := {"id": "paint", "impact": "paint", "lethal": false}

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


class Rig:
	extends RefCounted
	var holder: Node3D
	var player: Player
	var factions: FactionManager
	var turf: int


## A flat floor, the player, and a crew of the first faction made cats in clean.
func _setup(mode: String = "clean", at: Vector3 = Vector3(40, 1, 0)) -> Rig:
	assert_bool(ContentMode.set_mode(mode, false)).is_true()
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
	r.player.global_position = at
	r.factions = auto_free(FactionManager.new())
	r.factions.holder = r.holder
	r.factions.targets = [r.player]
	add_child(r.factions)
	r.factions.config["sight_los"] = false
	var f: Dictionary = r.factions.factions[0]
	(f["variants"]["clean"] as Dictionary)["body"] = "cat"
	(f["variants"]["clean"] as Dictionary)["ranged"] = ""
	f["warning_s"] = 0.2
	r.turf = r.factions.add_turf_around(Vector3.ZERO, 30.0)
	return r


func _steps(r: Rig, n: int, delta: float = 1.0 / 60.0) -> void:
	for i in range(n):
		r.factions._physics_process(delta)


func test_in_clean_the_crew_are_cats_with_nothing_in_their_paws() -> void:
	var r := _setup()
	assert_bool(r.factions.members.is_empty()).is_false()
	for m in r.factions.members:
		assert_object(m.animal).is_not_null()
		assert_bool(m.rig.visible).is_false()
		assert_bool(m.weapon.is_empty()).is_true()
		assert_bool(m.role_ranged).is_false()


func test_in_gritty_the_same_faction_is_people() -> void:
	var r := _setup("gritty")
	for m in r.factions.members:
		assert_object(m.animal).is_null()
		assert_bool(m.rig.visible).is_true()


func test_a_cat_trips_the_player_for_a_tag_and_no_damage() -> void:
	var r := _setup("clean", Vector3(4, 1, 0))
	var hurt: Array[float] = []
	var tagged: Array[int] = []
	var trips: Array[Vector3] = []
	r.factions.hurt.connect(func(d: float) -> void: hurt.append(d))
	r.factions.tagged.connect(func(n: int) -> void: tagged.append(n))
	r.factions.tripped.connect(func(at: Vector3) -> void: trips.append(at))
	_steps(r, 60 * 6)
	assert_int(r.factions.crew_state(r.turf)).is_equal(FactionManager.Crew.ATTACK)
	assert_bool(trips.size() > 0).is_true()
	assert_int(tagged.size()).is_greater_equal(trips.size())
	assert_int(hurt.size()).is_equal(0)


func test_a_crew_of_cats_cannot_keep_the_player_down() -> void:
	var r := _setup("clean", Vector3(4, 1, 0))
	var trips: Array[float] = []
	r.factions.tripped.connect(func(_at: Vector3) -> void: trips.append(r.factions._clock))
	_steps(r, 60 * 10)
	assert_int(trips.size()).is_greater_equal(2)  # tripped again once the immunity ran out
	var gap := float((r.factions.config.get("cat", {}) as Dictionary).get("trip_immunity_s", 3.0))
	for k in range(1, trips.size()):
		assert_float(trips[k] - trips[k - 1]).is_greater_equal(gap - 0.001)  # back on their feet between trips


func test_paint_never_marks_a_cat_it_dodges_and_after_three_sits_out_at_the_edge() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	var hp := m.hp
	var from := m.global_position + Vector3(0, 0, 6)
	for k in range(2):
		var before := m.global_position
		assert_str(r.factions.hit_member(m, PAINT, m.global_position + Vector3.UP * 0.2, from)).is_equal("dodged")
		assert_float(m.global_position.distance_to(before)).is_greater(1.0)  # a hop sideways
		assert_bool(r.factions.in_fight(m)).is_true()
	assert_float(m.hp).is_equal(hp)
	assert_str(r.factions.hit_member(m, PAINT, m.global_position, from)).is_equal("dodged")
	assert_bool(r.factions.in_fight(m)).is_false()  # three: it's had enough
	assert_bool(m.sit_at.is_finite()).is_true()
	var t := r.factions.turfs[r.turf]
	assert_float(t.distance_to_edge(Vector2(m.sit_at.x, m.sit_at.z))).is_less(9.0)
	_steps(r, 60 * 15)
	assert_float(Vector2(m.global_position.x, m.global_position.z).distance_to(Vector2(m.sit_at.x, m.sit_at.z))).is_less(1.0)
	assert_str(m.animal.clip).is_equal("Sit")
	assert_str(r.factions.hit_member(m, PAINT, m.global_position, from)).is_equal("")  # out of it


func test_a_car_sends_a_cat_leaping_clear_for_good() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	assert_str(r.factions.strike_member(m, null, Vector3(12, 0, 0))).is_equal("leapt")
	assert_bool(r.factions.in_fight(m)).is_false()
	assert_str(m.animal.clip).is_equal("Leap")


func test_a_burst_sends_nearby_cats_leaping_away_to_pause_and_come_back() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	var near := 0
	for o in r.factions.members:
		if o.global_position.distance_to(m.global_position) <= 6.0:
			near += 1
	assert_int(r.factions.startle(m.global_position + Vector3(1, 0, 0))).is_equal(near)
	assert_bool(m.sit_at.is_finite()).is_true()
	assert_float(m.sit_at.distance_to(m.global_position + Vector3(1, 0, 0))).is_greater(8.0 * 0.75 - 1.01)  # leaps vary, 6 to 10 m
	assert_bool(r.factions.in_fight(m)).is_false()
	_steps(r, 60 * 12)  # there, a 4 s pause, and back
	assert_bool(m.sit_at.is_finite()).is_false()
	assert_bool(r.factions.in_fight(m)).is_true()


func test_a_burst_startles_no_people() -> void:
	var r := _setup("gritty")
	assert_int(r.factions.startle(r.factions.members[0].global_position)).is_equal(0)


func test_a_dodge_stops_at_a_wall() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	if m.seed % 2 != 0:
		m = r.factions.members[1]  # an even seed hops to +X when the paint comes from +Z
	var at := m.global_position
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 3, 6)
	shape.shape = box
	wall.add_child(shape)
	r.holder.add_child(wall)
	wall.global_position = at + Vector3(0.6, 1.5, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	r.factions.hit_member(m, PAINT, at, at + Vector3(0, 0, 6))
	assert_float(m.global_position.x).is_less(at.x + 0.6)  # short of the wall, not through it


func test_a_startled_cat_comes_back_into_the_fight_the_crew_started() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	r.factions.startle(m.global_position)
	assert_bool(r.factions.in_fight(m)).is_false()
	r.factions._set_crew(r.turf, FactionManager.Crew.ATTACK)  # a fight starts while it's away
	assert_int(m.state).is_not_equal(GangMember.State.ATTACK)
	for k in range(60 * 12):  # there, a 4 s pause, and back: look the moment it returns
		_steps(r, 1)
		if not m.sit_at.is_finite():
			break
	assert_bool(r.factions.in_fight(m)).is_true()
	assert_int(m.state).is_equal(FactionManager._member_state_for(r.factions.crew_state(r.turf)))
	assert_int(m.state).is_not_equal(GangMember.State.PATROL)


func test_nobody_trips_over_a_car() -> void:
	var r := _setup("clean", Vector3(4, 1, 0))
	var trips: Array[Vector3] = []
	r.factions.tripped.connect(func(at: Vector3) -> void: trips.append(at))
	var car := StubDriver.new()
	r.holder.add_child(car)
	car.global_position = Vector3(1, 0, 0)
	r.factions._trip(r.factions.members[0], car)  # not the target: nothing
	r.factions.targets = [car]
	r.factions._trip(r.factions.members[0], car)
	assert_int(trips.size()).is_equal(0)
	car.queue_free()


class StubDriver:
	extends Node3D
	func is_driving() -> bool:
		return true


func test_a_guest_sees_a_sitting_cat_sit() -> void:
	var r := _setup()
	var m: GangMember = r.factions.members[0]
	r.factions.strike_member(m, null, Vector3(12, 0, 0))  # off to sit out
	m.global_position = m.sit_at  # already there
	var data := r.factions.snapshot(Vector3.ZERO, 500.0)
	var guest: FactionManager = auto_free(FactionManager.new())
	guest.holder = r.holder
	guest.mirror = true
	add_child(guest)
	guest.factions = r.factions.factions
	guest.setup_turfs(r.factions.turfs)
	guest.apply_snapshot(data)
	var replica: GangMember = null
	for g in guest.members:
		if g.seed == m.seed:
			replica = g
	assert_object(replica).is_not_null()
	assert_object(replica.animal).is_not_null()
	assert_bool(replica.sit_at.is_finite()).is_true()
	assert_str(replica.animal.clip).is_equal("Sit")


func test_a_tumble_holds_the_player_but_is_no_net() -> void:
	var r := _setup()
	r.player.tumble(1.0)
	assert_float(r.player.stuck_s).is_equal(0.0)  # the police see no net
	assert_bool(r.player.can_be_netted()).is_true()
	assert_float(r.player.tumble_s).is_equal(1.0)


## Review of the clean playtest (2026-12-18): a crew of cats rings the player instead of
## piling into one spot.
func test_a_crew_of_cats_spreads_round_the_player() -> void:
	var r := _setup("clean", Vector3(4, 1, 0))
	_steps(r, 60 * 6)
	var crew: Array[GangMember] = r.factions._crew_members(r.turf, false)
	var close: Array[GangMember] = []
	for m in crew:
		if m.in_fight() and m.global_position.distance_to(r.player.global_position) < 3.0:
			close.append(m)
	assert_int(close.size()).is_greater_equal(2)
	for a in range(close.size()):
		for b in range(a + 1, close.size()):
			assert_float(close[a].global_position.distance_to(close[b].global_position)).is_greater(0.35)


## Each cat's dodge is its own: the same shot from the same place sends cats different ways.
func test_cats_dodge_in_different_directions() -> void:
	var r := _setup()
	var hops: Array[Vector3] = []
	for m: GangMember in r.factions.members.slice(0, 4):
		var before := m.global_position
		r.factions.hit_member(m, PAINT, before + Vector3.UP * 0.2, before + Vector3(0, 0, 6))
		hops.append(m.global_position - before)
	var distinct := 0
	for a in range(hops.size()):
		for b in range(a + 1, hops.size()):
			if hops[a].normalized().dot(hops[b].normalized()) < 0.97 or absf(hops[a].length() - hops[b].length()) > 0.05:
				distinct += 1
	assert_int(distinct).is_greater_equal(5)


## Review of the clean playtest (2026-12-18): a paint shot a cat dodges splats on the ground
## where it stood, so the player sees the shot land and the cat hop out of it.
func test_a_dodged_paint_shot_splats_where_the_cat_stood() -> void:
	var r := _setup()
	var s: Shooter = auto_free(Shooter.new())
	s.player = r.player
	add_child(s)
	var fx: CombatEffects = auto_free(CombatEffects.new())
	add_child(fx)
	s.effects = fx
	s.factions = r.factions
	var m: GangMember = r.factions.members[0]
	var at := m.global_position + Vector3.UP * 0.2
	s.hit(PAINT, m.body, at, Vector3.BACK, at + Vector3(0, 0, 6))
	assert_int(m.dodges).is_equal(1)
	assert_int(fx.marks_shown()).is_equal(1)


## Cats walk at their own pace and from their own point in the stride, so a crew isn't in step.
func test_cats_keep_their_own_pace_and_stride() -> void:
	var r := _setup()
	var paces := {}
	for m: GangMember in r.factions.members:
		if m.animal != null:
			paces[snappedf(m.animal.pace, 0.001)] = true
	assert_int(paces.size()).is_greater_equal(3)


## Review (#411): a paintball reaches gang members (a cat dodges it), not only walls and walkers.
func test_a_paintball_collides_with_gang_members() -> void:
	var r := _setup()
	var s: Shooter = auto_free(Shooter.new())
	s.player = r.player
	add_child(s)
	var ball: RigidBody3D = s._make_ball()
	assert_int(ball.collision_mask & FactionBody.LAYER).is_equal(FactionBody.LAYER)


## Review (#411): the splat lands where the cat stood, even when the hit point is off to one side.
func test_the_dodge_splat_marks_where_the_cat_stood() -> void:
	var r := _setup()
	var s: Shooter = auto_free(Shooter.new())
	s.player = r.player
	add_child(s)
	var fx: CombatEffects = auto_free(CombatEffects.new())
	add_child(fx)
	s.effects = fx
	s.factions = r.factions
	var m: GangMember = r.factions.members[0]
	var stood := m.global_position
	s.hit(PAINT, m.body, stood + Vector3(0.9, 0.2, 0), Vector3.BACK, stood + Vector3(0, 0, 6))
	var marks := fx.get_children().filter(func(c: Node) -> bool: return c is Node3D and (c as Node3D).visible)
	assert_int(marks.size()).is_greater(0)
	var mark: Node3D = marks[marks.size() - 1]
	assert_float(Vector2(mark.global_position.x - stood.x, mark.global_position.z - stood.z).length()).is_less(0.1)


## Review (#411): a cat rings a target standing a metre higher and still gets in range to pounce.
func test_a_cat_still_reaches_a_target_standing_higher() -> void:
	var r := _setup("clean", Vector3(4, 1, 0))
	var m: GangMember = r.factions.members[0]
	var reach := float(r.factions.config.get("melee_range_m", 1.6))
	var target := Node3D.new()
	r.holder.add_child(target)
	target.global_position = m.global_position + Vector3(0, 1.0, 0)
	var dy := 1.0
	var flat := sqrt(reach * reach - dy * dy)
	var slot := r.factions._ring_slot(m, target, minf(reach * 0.8, flat * 0.8))
	var at := Vector3(slot.x, m.global_position.y, slot.z)
	assert_float(at.distance_to(target.global_position)).is_less_equal(reach)


## Review of the clean playtest (2026-12-18): the trip shows on the body: a stumble back, a
## crouch while the player catches themselves, then standing again.
func test_a_tumble_stumbles_crouches_and_stands() -> void:
	var r := _setup()
	var rig: CharacterRig = r.player.get("_rig")
	assert_object(rig).is_not_null()
	r.player.set_physics_process(true)
	r.player.tumble(1.4)
	assert_str(rig._slots["lower"].clip).is_equal(Player.TUMBLE_STUMBLE_CLIP)
	for i in range(int(0.9 * 60)):
		r.player._physics_process(1.0 / 60.0)
	assert_str(rig._slots["lower"].clip).is_equal(Player.CROUCH_IDLE_CLIP)
	for i in range(int(0.7 * 60)):
		r.player._physics_process(1.0 / 60.0)
	assert_float(r.player.tumble_s).is_equal(0.0)
	assert_float(rig._slots["lower"].target).is_equal(0.0)  # standing: the clip fades out
