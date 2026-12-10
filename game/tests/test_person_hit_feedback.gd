extends GdUnitTestSuite
## Small physics fixtures exercise the actual weapon routes without loading a map pack.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const TORSO_Y := 1.23
const FINISHING_HP := 1.0
const FIXTURE_PROFILE := {"body": 0, "outfit": 0,
	"height": CharacterProfile.HEIGHT_MIN, "build": CharacterProfile.BUILD_MIN}

var _scene: Node3D
var _player: Player
var _shooter: Shooter
var _police: PoliceManager
var _factions: FactionManager
var _peds: PedestrianManager
var _pool: CharacterImpactEffects
var _hud: PlayerHitHUD
var _wanted: Wanted
var _mode: String
var _preset: String
var _kit_enabled: bool


func before_test() -> void:
	_mode = ContentMode.current
	_preset = Settings.current_preset_name
	_kit_enabled = KitCharacter.enabled
	KitCharacter.enabled = true
	ContentMode.set_mode("gritty", false)
	Settings.apply_preset("deck")
	_scene = auto_free(Node3D.new())
	add_child(_scene)
	_player = PLAYER_SCENE.instantiate()
	_player.profile = FIXTURE_PROFILE
	_scene.add_child(_player)
	_player.set_physics_process(false)
	_player.activate_camera()
	_aim_from(Vector3(0.0, TORSO_Y, 0.0))
	_wanted = Wanted.new()
	_scene.add_child(_wanted)
	_wanted.config["police_per_star"] = [0, 0, 0, 0]
	_police = PoliceManager.new()
	_police.holder = _scene
	_police.wanted = _wanted
	_police.player = _player
	_scene.add_child(_police)
	_police.set_physics_process(false)
	_factions = FactionManager.new()
	_factions.holder = _scene
	_factions.targets = [_player]
	_scene.add_child(_factions)
	_factions.set_physics_process(false)
	_peds = PedestrianManager.new()
	_scene.add_child(_peds)
	_peds.set_physics_process(false)
	var way := RoadGraph.PedestrianWay.new()
	way.id = "sidewalk"
	way.kind = "sidewalk"
	way.road_class = "footway"
	way.width_m = 2.0
	way.polyline = PackedVector3Array([Vector3.ZERO, Vector3.FORWARD * 10.0])
	_peds.config["ragdoll_pool"] = 1
	_peds.setup(WalkGraph.build([way] as Array[RoadGraph.PedestrianWay]))
	var audio := CombatEffects.new()
	_scene.add_child(audio)
	_pool = CharacterImpactEffects.new()
	_pool.combat = audio
	audio.add_child(_pool)
	_hud = PlayerHitHUD.new()
	_scene.add_child(_hud)
	_hud.fade_s = 0.25
	_shooter = Shooter.new()
	_shooter.player = _player
	_shooter.police = _police
	_shooter.factions = _factions
	_shooter.peds = _peds
	_shooter.impacts = _pool
	_shooter.effects = audio
	_shooter.hit_hud = _hud
	_scene.add_child(_shooter)
	_shooter.set_physics_process(false)
	PlayLog.begin("test-person-hit", PackedStringArray(), "clear", 12.0, Callable())


func after_test() -> void:
	PlayLog.end()
	ContentMode.set_mode(_mode, false)
	Settings.apply_preset(_preset)
	KitCharacter.enabled = _kit_enabled


func _aim_from(point: Vector3) -> void:
	_player._arm.global_basis = Basis.IDENTITY
	_player.camera().global_position = point


func _officer(at: Vector3) -> Node3D:
	return _police.place_officer(at)


func _member(at: Vector3) -> GangMember:
	if _factions.members.is_empty():
		_factions.add_turf_around(Vector3(42.0, 0.0, 0.0), 20.0, 0)
	var member: GangMember = _factions.members[0]
	member.global_position = at
	return member


func _walker(at: Vector3) -> Pedestrian:
	var walker := Pedestrian.new()
	walker.path_id = 0
	walker.transform.origin = at
	_peds.agents.append(walker)
	_peds.anchors = PackedVector3Array([Vector3.ZERO])
	_peds._assign_bodies()
	return walker


func _weapon(slot: int) -> Dictionary:
	_shooter.weapons.slot = slot
	var weapon: Dictionary = _shooter.weapons.current().duplicate()
	weapon["spread_deg"] = 0.0
	return weapon


func _contact(body: Node3D, weapon: Dictionary, at: Vector3) -> void:
	_shooter.hit(weapon, body, at, Vector3.BACK, at + Vector3.BACK * 2.0, Vector3.BACK)


func _wall(at: Vector3, size: Vector3 = Vector3(4.0, 4.0, 0.2)) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_scene.add_child(body)
	body.position = at
	return body


func _events() -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for line: String in PlayLog.report_tail().split("\n", false):
		var event: Dictionary = JSON.parse_string(line)
		if event["kind"] == "person_hit":
			hits.append(event["fields"])
	return hits


func test_hitscan_finishes_officer_on_accepted_tick_and_marks_the_wall() -> void:
	var officer: Node3D = _officer(Vector3.FORWARD * 3.0)
	var standing: CharacterRig = officer.get_meta("rig")
	var hitbox: OfficerBody = officer.get_meta("body")
	officer.set_meta("hp", FINISHING_HP)
	officer.set_meta("last_hit", 0.0)
	_wall(Vector3(0.0, TORSO_Y, -4.25)).rotation.y = 0.24
	await get_tree().physics_frame
	_shooter._shoot(_weapon(2))
	var fall: CharacterRagdoll = officer.get_meta("ragdoll", null)
	assert_object(fall).is_not_null()
	if fall == null:
		return
	assert_bool(fall.active).is_true()
	assert_bool(fall.rig.visible).is_false()
	assert_bool(standing.visible).is_true()
	assert_float(standing.hit_weight).is_greater(0.0)
	assert_bool(_police.in_fight(officer)).is_false()
	assert_int(hitbox.collision_layer).is_equal(0)
	assert_int(_wanted.stars).is_equal(2)
	assert_float(_hud.confirm_remaining_s).is_greater(0.0)
	assert_bool(_shooter.reticle == null).is_true() # unaimed confirmation belongs to the HUD
	assert_array(_events()).contains_exactly([{
		"tone": "gritty", "target_kind": "officer", "impact": "bullet", "outcome": "down", "confirmed": true, "location": "torso",
	}])
	var marks: Array[Node3D] = _pool.active_effects("world_marks")
	assert_int(marks.size()).is_equal(1)
	if not marks.is_empty():
		assert_vector(marks[0].global_basis.y).is_equal_approx(Vector3.BACK.rotated(Vector3.UP, 0.24), Vector3.ONE * 0.001)
		assert_bool(marks[0] is Decal).is_true()
	_hud.clear_confirm()
	_contact(hitbox, _weapon(2), officer.global_position + Vector3.UP * TORSO_Y)
	assert_float(_hud.confirm_remaining_s).is_equal(0.0)
	assert_int(_events().size()).is_equal(1)
	_pool._process(0.11)
	assert_bool(standing.visible).is_false()
	assert_bool(fall.rig.visible).is_true()
	var slot: CharacterImpactEffects.Slot = _pool._body[0]
	var expected: Transform3D = fall.bone_world(slot.contact.bone) * slot.contact.frame
	assert_vector(slot.node.global_position).is_equal_approx(expected.origin, Vector3.ONE * 0.001)


func test_projectile_marks_officer_and_already_consumed_ball_cannot_confirm_again() -> void:
	ContentMode.set_mode("clean", false)
	var officer: Node3D = _officer(Vector3.FORWARD * 3.0)
	await get_tree().physics_frame
	_shooter.weapons.slot = 2
	assert_bool(_shooter.pull_trigger()).is_true()
	var ball: RigidBody3D = _shooter._balls[0]
	ball.global_position = Vector3.UP * TORSO_Y + Vector3.FORWARD
	ball.linear_velocity = Vector3.FORWARD * 40.0
	ball.set_meta(&"incoming_velocity", ball.linear_velocity)
	for frame in range(15):
		if not _shooter._ball_age.has(ball):
			break
		await get_tree().physics_frame
	assert_bool(_shooter._ball_age.has(ball)).is_false()
	_shooter._on_ball_hit(officer.get_meta("body"), ball)
	assert_int(_events().size()).is_equal(1)
	assert_float(float(officer.get_meta("hp"))).is_equal(75.0)
	var stains: Array[Node3D] = _pool.active_effects("body_marks")
	assert_int(stains.size()).is_equal(1)
	if not stains.is_empty():
		assert_str(stains[0].get_meta(&"kind")).is_equal("splat")
	assert_float((officer.get_meta("rig") as CharacterRig).hit_weight).is_greater(0.0)


func test_melee_tags_out_gang_and_clean_fists_keep_the_existing_walker_shove() -> void:
	ContentMode.set_mode("clean", false)
	var member: GangMember = _member(Vector3.FORWARD * 1.2)
	member.hp = FINISHING_HP
	member.last_hit = 0.0
	await get_tree().physics_frame
	_shooter._swing(_weapon(1))
	assert_int(member.state).is_equal(GangMember.State.TAGGED)
	assert_bool(member.ragdoll == null).is_true()
	assert_bool(member.rig.position.y < 0.0).is_true()
	assert_float(member.rig.hit_weight).is_equal(1.0)
	assert_str(_events()[0]["target_kind"]).is_equal("gang")
	assert_str(_events()[0]["outcome"]).is_equal("tagged")
	assert_int(_pool.active_effects("body_marks").size()).is_equal(1)

	var walker: Pedestrian = _walker(Vector3(2.0, 0.0, -2.0))
	_contact(walker.body, _shooter.fist_weapon("kick"), walker.position() + Vector3.UP)
	assert_int(walker.state).is_equal(Pedestrian.State.WALKING)
	assert_float(walker.stumble).is_greater(0.0)
	assert_str(_events()[1]["outcome"]).is_equal("shove")
	for impact: String in ["bullet", "blade", "energy"]:
		var variant: Dictionary = _pool.variant_for(impact)
		assert_array(variant["bursts"]).contains_exactly(["dust"])
		assert_bool(variant.has("mark") or variant.has("world_mark")).is_false()


func test_background_probe_stops_at_a_blocking_actor_and_retires_with_its_chunk() -> void:
	ContentMode.set_mode("clean", false)
	var target: Node3D = _officer(Vector3(0.0, 0.0, -3.0))
	var blocker: GangMember = _member(Vector3(0.0, 0.0, -4.0))
	var wall: StaticBody3D = _wall(Vector3(0.0, TORSO_Y, -4.55))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var brush: Dictionary = _weapon(1)
	var at := Vector3(0.0, TORSO_Y, -2.68)
	_contact(target.get_meta("body"), brush, at)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(1)
	assert_int(_pool.active_effects("world_marks").size()).is_equal(0)
	assert_float(blocker.hp).is_equal(blocker.toughness)
	blocker.position.x = 3.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	_contact(target.get_meta("body"), brush, at + Vector3.FORWARD * 0.5)
	assert_int(_pool.active_effects("world_marks").size()).is_equal(1)
	var decal: Node3D = _pool.active_effects("world_marks")[0]
	wall.queue_free()
	await get_tree().process_frame
	_pool._process(0.0)
	assert_bool(decal.visible).is_false()
	_contact(target.get_meta("body"), brush, at + Vector3.FORWARD)
	assert_int(_pool.active_effects("world_marks").size()).is_equal(0)
	target.queue_free()
	_pool._process(0.0)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(0)


func test_freeing_an_officer_retires_effects_and_keeps_updating_other_slots() -> void:
	var removed: Node3D = _officer(Vector3.FORWARD * 3.0)
	var survivor: Node3D = _officer(Vector3(2.0, 0.0, -3.0))
	var gun: Dictionary = _weapon(2)
	_contact(removed.get_meta("body"), gun, removed.global_position + Vector3.UP * TORSO_Y)
	_contact(survivor.get_meta("body"), gun, survivor.global_position + Vector3.UP * TORSO_Y)
	var rig: CharacterRig = survivor.get_meta("rig")
	assert_int(_pool.active_effects("body_marks").size()).is_equal(2)
	assert_int(_pool.active_effects("emitters").size()).is_equal(2)

	_police.officers.erase(removed)
	removed.free()
	_pool._process(0.05)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(1)
	assert_int(_pool.active_effects("emitters").size()).is_equal(1)
	assert_float(rig.hit_weight).is_less(1.0)
	assert_float(rig.hit_weight).is_greater(0.0)

	_pool._process(0.5)
	assert_int(_pool.active_effects("emitters").size()).is_equal(0)
	assert_float(rig.hit_weight).is_equal(0.0)


func test_person_paint_advances_palette_once_per_hit_without_the_effects_pool() -> void:
	ContentMode.set_mode("clean", false)
	_shooter.impacts = null
	var brush: Dictionary = _weapon(1)
	var walker: Pedestrian = _walker(Vector3(2.0, 0.0, -3.0))
	var officer: Node3D = _officer(Vector3.FORWARD * 3.0)
	var member: GangMember = _member(Vector3(-2.0, 0.0, -3.0))

	_contact(walker.body, brush, walker.position() + Vector3.UP * TORSO_Y)
	assert_int(_shooter._paint_index).is_equal(1)
	assert_int(walker.paint_index).is_equal(2)
	_contact(officer.get_meta("body"), brush, officer.global_position + Vector3.UP * TORSO_Y)
	assert_int(_shooter._paint_index).is_equal(2)
	_contact(member.body, brush, member.global_position + Vector3.UP * TORSO_Y)
	assert_int(_shooter._paint_index).is_equal(3)
	_contact(walker.body, brush, walker.position() + Vector3.UP * TORSO_Y)
	assert_int(_shooter._paint_index).is_equal(0)
	assert_int(walker.paint_index).is_equal(1)
	_shooter.impacts = _pool


func test_officer_paint_finds_a_surface_when_the_side_ray_misses() -> void:
	ContentMode.set_mode("clean", false)
	var officer: Node3D = _officer(Vector3.FORWARD * 3.0)
	var rig: CharacterRig = officer.get_meta("rig")
	rig.apply_profile({"body": 1, "outfit": 0,
		"height": CharacterProfile.HEIGHT_MIN, "build": 1.0})
	var contact: Vector3 = rig.global_position + Vector3.UP * TORSO_Y * CharacterProfile.HEIGHT_MIN
	var poses: Array[Transform3D] = []
	for index in range(rig.skeleton.get_bone_count()):
		poses.append(rig.bone_world(index))
	assert_object(CharacterMark.find_surface(rig.mesh_instance.mesh, rig.profile,
		poses, contact, Vector3.LEFT)).is_null()
	_shooter.hit(_weapon(1), officer.get_meta("body"), contact, Vector3.LEFT,
		contact + Vector3.LEFT * 2.0)
	var marks: Array[Node3D] = _pool.active_effects("body_marks")
	assert_int(marks.size()).is_equal(1)
	if not marks.is_empty():
		assert_str(marks[0].get_meta(&"kind")).is_equal("splat")
		assert_float(marks[0].global_basis.z.dot(Vector3.LEFT)).is_greater(0.15)


func test_empty_patch_retries_at_the_sampled_triangle_center() -> void:
	ContentMode.set_mode("dystopia", false)
	var officer: Node3D = _officer(Vector3.FORWARD * 3.0)
	var cue := PersonHit.new()
	cue.actor = officer
	cue.rig = officer.get_meta("rig")
	cue.contact = cue.rig.global_position + Vector3.UP * TORSO_Y
	cue.initial_center = cue.contact
	cue.toward = Vector3.BACK
	cue.variant = _pool.variant_for("energy")
	_pool.sample_rig(cue)
	assert_object(cue.surface).is_not_null()
	if cue.surface == null:
		return
	var index: int = cue.surface.bone
	# Force an empty projection while keeping the sampled triangle for the retry.
	var bone_pose: Transform3D = cue.rig.bone_world(index)
	cue.surface.frame.origin += Vector3.UP * 2.0
	var displaced: Vector3 = cue.surface.frame.origin
	cue.surface.world_frame = bone_pose * cue.surface.frame
	_pool.play_person(cue, Color.WHITE, true)
	var marks: Array[Node3D] = _pool.active_effects("body_marks")
	assert_int(marks.size()).is_equal(1)
	assert_int(cue.surface.bone).is_equal(index)
	assert_float(cue.surface.frame.origin.distance_to(displaced)).is_greater(1.0)
	if not marks.is_empty():
		var patch: MeshInstance3D = marks[0]
		assert_int(patch.mesh.get_surface_count()).is_equal(1)
		var expected: Transform3D = cue.rig.bone_world(index) * cue.surface.frame
		assert_vector(patch.global_position).is_equal_approx(expected.origin, Vector3.ONE * 0.001)


func test_walker_stain_follows_the_submitted_crowd_pose() -> void:
	ContentMode.set_mode("clean", false)
	var walker: Pedestrian = _walker(Vector3(2.0, 0.0, -3.0))
	_peds._render()
	_contact(walker.body, _weapon(1), walker.position() + Vector3.UP * TORSO_Y)
	var stains: Array[Node3D] = _pool.active_effects("body_marks")
	assert_int(stains.size()).is_equal(1)
	if stains.is_empty():
		return
	var patch: Node3D = stains[0]
	var before: Transform3D = patch.global_transform
	_pool._process(0.04)
	assert_vector(patch.global_position).is_equal_approx(before.origin, Vector3.ONE * 0.001)
	_peds._render()
	_pool._process(0.0)
	assert_float(patch.global_position.distance_to(before.origin)).is_greater(0.01)


func test_walker_fall_keeps_the_same_responder_tick_and_releases_marks_on_ragdoll_reuse() -> void:
	var walker: Pedestrian = _walker(Vector3(2.0, 0.0, -3.0))
	var calls: Array[Pedestrian] = []
	_peds.downed.connect(func(a: Pedestrian) -> void: calls.append(a))
	_contact(walker.body, _weapon(2), walker.position() + Vector3.UP * TORSO_Y)
	assert_array(calls).contains_exactly([walker])
	assert_int(walker.state).is_equal(Pedestrian.State.HIT)
	assert_float(walker.timer).is_equal(float(_peds.config["hit_physics_s"]))
	assert_bool(walker.impact_before_fall).is_true()
	var fall: CharacterRagdoll = walker.ragdoll
	assert_bool(fall.active).is_true()
	assert_bool(fall.rig.visible).is_false()
	assert_str(_events()[0]["target_kind"]).is_equal("pedestrian")
	var marks: Array[Node3D] = _pool.active_effects("body_marks")
	assert_int(marks.size()).is_equal(1)
	_pool._process(0.11)
	assert_bool(walker.impact_before_fall).is_false()
	assert_bool(fall.rig.visible).is_true()
	var next: Pedestrian = _walker(Vector3(3.0, 0.0, -3.0))
	_peds.knock_down(next, Vector3.ZERO, next.position())
	assert_bool(next.ragdoll == null).is_true()  # occupied by a mid-fall walker
	walker.state = Pedestrian.State.DOWN
	var last: Pedestrian = _walker(Vector3(4.0, 0.0, -3.0))
	_peds.knock_down(last, Vector3.ZERO, last.position())
	assert_object(last.ragdoll).is_same(fall)
	assert_bool(_peds.agents.has(walker)).is_false()
	assert_int(_pool.active_effects("body_marks").size()).is_equal(0)
	if not marks.is_empty():
		assert_bool(marks[0].visible).is_false()


func test_warm_pool_saturation_priority_and_tone_swap() -> void:
	ContentMode.set_mode("dystopia", false)
	var target: Node3D = _officer(Vector3.FORWARD)
	var rig: CharacterRig = target.get_meta("rig")
	var cue := PersonHit.new()
	cue.actor = target
	cue.rig = rig
	cue.contact = rig.global_position + Vector3.UP * TORSO_Y
	cue.initial_center = cue.contact
	cue.toward = Vector3.BACK
	cue.variant = _pool.variant_for("energy")
	_pool.sample_rig(cue)
	for i in range(10):
		_pool.play_person(cue, Color.WHITE, false)
	var warm: Array[Node3D] = _pool.active_effects("emitters")
	var warm_mark: MeshInstance3D = _pool.active_effects("body_marks")[0]
	var warm_mesh: Mesh = warm_mark.mesh
	assert_int(warm.size()).is_equal(6)
	assert_int(int(_pool.limits["emitters"]) + int(_pool.limits["body_marks"]) + int(_pool.limits["world_marks"]) + 2).is_equal(20)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(2)
	_pool.play_person(cue, Color.WHITE, true)
	_pool.play_victim(_player, Vector3.UP * TORSO_Y, Vector3.BACK, "energy", Color.WHITE)
	for i in range(10):
		_pool.play_person(cue, Color.WHITE, false)
	assert_array(_pool.active_effects("emitters")).is_equal(warm)
	var priorities: Array[int] = []
	var particles: int = 0
	for slot: CharacterImpactEffects.Slot in _pool._emitters:
		priorities.append(slot.priority)
		particles += (slot.node as GPUParticles3D).amount
	assert_int(priorities.count(CharacterImpactEffects.Priority.VICTIM)).is_equal(2)
	assert_int(priorities.count(CharacterImpactEffects.Priority.SHOOTER)).is_equal(2)
	assert_int(particles).is_less_equal(96)
	_pool._process(0.5)
	assert_int(_pool.active_effects("emitters").size()).is_equal(0)
	_pool.play_victim(_player, Vector3.UP * TORSO_Y, Vector3.BACK, "energy", Color.WHITE)
	assert_object(_pool.active_effects("emitters")[0]).is_same(warm[0])
	ContentMode.set_mode("clean", false)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(0)
	assert_int(_pool.active_effects("emitters").size()).is_equal(0)
	_pool.play_person(cue, Color.WHITE, true)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(0)
	assert_int(_pool.active_effects("emitters").size()).is_equal(0)
	ContentMode.set_mode("dystopia", false)
	_pool.play_person(cue, Color.WHITE, true)
	assert_object(_pool.active_effects("body_marks")[0]).is_same(warm_mark)
	assert_object(warm_mark.mesh).is_same(warm_mesh)
	Settings.apply_preset("high")
	assert_int(int(_pool.limits["emitters"]) * int(_pool.data["particles_per_emitter"])).is_equal(192)
	assert_int(int(_pool.limits["world_marks"])).is_equal(12)
	assert_int(int(_pool.limits["body_marks"])).is_equal(12)


func test_scorch_patch_uses_real_limb_normal_and_remains_on_bone_as_it_moves() -> void:
	ContentMode.set_mode("dystopia", false)
	var rig: CharacterRig = _player.rig()
	var arm: int = CharacterMesh.bone_index("upper_arm_l")
	var socket: Transform3D = rig.bone_world(arm)
	var at: Vector3 = socket * Vector3(0.0, -0.11, 0.0)
	_pool.play_victim(_player, at, Vector3.RIGHT, "energy", Color.WHITE)
	assert_int(_pool.active_effects("body_marks").size()).is_equal(1)
	if _pool.active_effects("body_marks").is_empty():
		return
	var slot: CharacterImpactEffects.Slot = _pool._body[0]
	assert_int(slot.contact.bone).is_equal(arm)
	var patch: MeshInstance3D = slot.node
	assert_vector(patch.global_basis.z).is_equal_approx(slot.contact.world_frame.basis.z, Vector3.ONE * 0.001)
	var bounds: AABB = patch.mesh.get_aabb()
	assert_float(bounds.size.x).is_less(0.22)
	assert_float(bounds.position.z).is_less_equal(0.001)
	rig.hit_pose = {"upper_arm_l": Vector3(0.3, 0.1, -0.2)}
	rig.hit_weight = 1.0
	rig.repose()
	_pool._process(0.0)
	var expected: Transform3D = rig.bone_world(arm) * slot.contact.frame
	assert_vector(patch.global_position).is_equal_approx(expected.origin, Vector3.ONE * 0.001)
	assert_vector(patch.global_basis.z).is_equal_approx(expected.basis.z, Vector3.ONE * 0.001)
