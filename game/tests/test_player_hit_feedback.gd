extends GdUnitTestSuite
## Incoming hits through the testbed, including production police, gang and wreck paths.

const TESTBED := preload("res://scenes/play_testbed.tscn")
const CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")
const FIXTURE_PROFILE := {"body": 0, "outfit": 0, "height": 1.0, "build": 1.0}
const APPEARANCE_SEEDS := 16

var _bed: Node
var _player: Player
var _feedback: PlayerHitFeedback
var _police: PoliceManager
var _gang: FactionManager
var _old_tone: String
var _old_mute: bool
var _old_preset: String
var _old_kit_enabled: bool


func before() -> void:
	_old_tone = ContentMode.current
	_old_mute = AudioServer.is_bus_mute(0)
	_old_preset = Settings.current_preset_name
	_old_kit_enabled = KitCharacter.enabled
	KitCharacter.enabled = true
	Settings.apply_preset("deck")
	_bed = TESTBED.instantiate()
	_bed.set("_pack_id", "code430.proving-ground")
	_bed.set("_mute", true)
	_bed.set("_traffic_cap", 0)
	_bed.set("_peds_cap", 0)
	add_child(_bed)
	await _bed.map_ready
	_player = _bed.get("_player")
	_player.config = _player.config.duplicate()
	_feedback = _bed.get("_hit_feedback")
	_police = _bed.get("_police")
	_gang = _bed.get("_factions")
	_police.set_physics_process(false)
	_gang.set_physics_process(false)
	_player.set_physics_process(false)


func before_test() -> void:
	ContentMode.set_mode("gritty", false)
	_player.exit_vehicle()
	_player.apply_profile(FIXTURE_PROFILE)
	_player.rig().set_walk(0.0, 0.0)
	_player.health = _player.max_health
	_player.stuck_s = 0.0
	_player.reset_facing(0.0)
	_player.refresh_low_health()


func after() -> void:
	ContentMode.set_mode(_old_tone, false)
	AudioServer.set_bus_mute(0, _old_mute)
	Settings.apply_preset(_old_preset)
	KitCharacter.enabled = _old_kit_enabled
	if is_instance_valid(_bed):
		var streamer: ChunkStreamer = _bed.get("_streamer")
		if streamer != null:
			streamer.flush()
		_bed.queue_free()
		await get_tree().process_frame


func _hit(kind: String, bearing: Vector3, damage: float) -> void:
	var at: Vector3 = _player.global_position + _player.aim_transform().basis * bearing * 6.0
	_bed.call("_receive_player_hit", PlayerHit.new("police", kind, at, damage))


func test_four_directions_and_unknown_with_camera_off_and_audio_muted() -> void:
	_player.config.hit_kick_deg = 0.0
	var cases := {
		"front": Vector3.FORWARD, "rear": Vector3.BACK, "right": Vector3.RIGHT, "left": Vector3.LEFT,
	}
	for sector: String in cases:
		_hit("bullet", cases[sector], 1.0)
		assert_str(_feedback.hud.direction).is_equal(sector)
		assert_float(_feedback.hud.remaining_s).is_equal(0.65)
		assert_vector(_player.camera().global_basis.z).is_equal_approx(_player.aim_transform().basis.z, Vector3.ONE * 0.0001)
	_bed.call("_receive_player_hit", PlayerHit.new("police", "bullet", Vector3.INF, 1.0))
	assert_str(_feedback.hud.direction).is_equal("unknown")
	assert_bool(AudioServer.is_bus_mute(0)).is_true()
	_player.config.hit_kick_deg = 2.0


func test_rapid_hits_cap_kick_and_reticle_stays_on_the_logical_shot_ray() -> void:
	var shooter: Shooter = _bed.get("_shooter")
	_player.activate_camera()
	var before: Array = shooter._aim_ray(60.0, 0.0)
	for i in range(3):
		_hit("bullet", Vector3.RIGHT, 2.0)
		assert_array(shooter._aim_ray(60.0, 0.0)).is_equal(before)
		var angle: float = rad_to_deg(_player.camera().global_basis.z.angle_to(_player.aim_transform().basis.z))
		assert_float(angle).is_equal_approx(_player.config.hit_kick_deg, 0.001)
	assert_float(_player.health).is_equal(_player.max_health - 6.0)
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(2)
	shooter._show_reticle(true)
	var expected: Vector2 = _player.camera().unproject_position(before[1])
	assert_float((shooter.reticle.get_global_rect().get_center() - expected).length()).is_less(0.01)
	assert_float((expected - _player.get_viewport().get_visible_rect().get_center()).length()).is_greater(1.0)
	_player._physics_process(_player.config.hit_kick_recover_s)
	assert_vector(_player.camera().global_basis.z).is_equal_approx(_player.aim_transform().basis.z, Vector3.ONE * 0.0001)
	assert_float(_player.rig().hit_weight).is_equal(0.0)
	shooter._show_reticle(false)


func test_clean_police_net_and_gang_paint_keep_their_outcomes() -> void:
	ContentMode.set_mode("clean", false)
	var raw_health: float = _player.health
	var before_tags: int = _gang.tags
	var index: int = _gang.add_turf_around(_player.global_position, 12.0, 0)
	var crew: Array[GangMember] = _gang._crew_members(index)
	var member: GangMember = crew[0]
	member.global_position = _player.global_position - _player.aim_transform().basis.x * 6.0
	_gang._fire(member, _player, _gang.faction(_gang.turfs[index].faction), _gang.weapon("gun"))
	assert_int(_gang.tags).is_equal(before_tags + 1)
	assert_str(_feedback.hud.direction).is_equal("left")
	var marks: Array[Node3D] = _feedback.effects.active_effects("body_marks")
	assert_int(marks.size()).is_equal(1)
	if not marks.is_empty():
		assert_str(marks[0].get_meta(&"kind")).is_equal("splat")
	assert_float(_player._hit_pose_duration).is_equal(0.12)
	var officer: Node3D = _police.place_officer(_player.global_position + Vector3.BACK * 6.0)
	_police._step_officer(officer, 0.0)
	var duration: float = float(_police.cfg("net_s", 3.0))
	assert_float(_player.stuck_s).is_equal(duration)
	_player.stuck_s = duration + 1.0
	_police._officer_cooldown[officer] = 0.0
	_police._step_officer(officer, 0.0)
	assert_float(_player.stuck_s).is_equal(duration + 1.0)
	assert_float(_player._hit_pose_duration).is_equal(0.28)
	assert_float(_player.health).is_equal(raw_health)
	assert_bool(_feedback.hud._injury_edge.visible).is_false()
	assert_bool(_feedback._breath.playing).is_false()
	for denied: String in ["bullet", "blade", "energy"]:
		assert_bool(_feedback.variant_for(denied).has("mark")).is_false()
	_police.reset()


func test_paint_marks_all_seeded_bodies_from_each_direction() -> void:
	ContentMode.set_mode("clean", false)
	var rng := RandomNumberGenerator.new()
	for kit_enabled: bool in [true, false]:
		KitCharacter.enabled = kit_enabled
		for body in range(CharacterProfile.BODY_COUNT):
			var outfit_count: int = maxi(1, KitCharacter.choices(body, "outfit").size())
			for height: float in [CharacterProfile.HEIGHT_MIN, CharacterProfile.HEIGHT_MAX]:
				for appearance_seed in range(maxi(APPEARANCE_SEEDS, outfit_count)):
					rng.seed = appearance_seed
					var profile: Dictionary = CharacterProfile.random(rng)
					profile["body"] = body
					profile["height"] = height
					profile["outfit"] = appearance_seed % outfit_count
					_player.apply_profile(profile)
					for bearing: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
						_player.reset_facing(0.0)
						_player.rig().set_walk(appearance_seed * TAU / APPEARANCE_SEEDS, float(appearance_seed % 2))
						_hit("paint", bearing, 0.0)
						var marks: Array[Node3D] = _feedback.effects.active_effects("body_marks")
						if marks.size() != 1:
							var context: String = "kit=%s body=%d height=%.2f outfit=%d seed=%d bearing=%s" % [
								kit_enabled, body, height, profile["outfit"], appearance_seed, bearing]
							assert_int(marks.size()).override_failure_message("Missing paint mark for " + context).is_equal(1)
							KitCharacter.enabled = true
							return
	KitCharacter.enabled = true


func test_tone_changes_and_profile_rebuild_clear_transients() -> void:
	_hit("bullet", Vector3.BACK, 14.0)
	assert_str(_feedback.effects.active_effects("body_marks")[0].get_meta(&"kind")).is_equal("blood")
	assert_float(_player._hit_pose_duration).is_equal(0.28)
	assert_float(_feedback.hud.remaining_s).is_greater(0.0)
	ContentMode.set_mode("dystopia", false)
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(0)
	assert_float(_feedback.hud.remaining_s).is_equal(0.0)
	_hit("energy", Vector3.FORWARD, 2.0)
	assert_str(_feedback.effects.active_effects("body_marks")[0].get_meta(&"kind")).is_equal("scorch")
	assert_int(_feedback.effects.active_effects("emitters").size()).is_equal(2)
	_player.apply_profile(_player.profile)
	assert_int(_feedback.effects.active_effects("emitters").size()).is_equal(0)
	_hit("energy", Vector3.BACK, 3.0)
	var mark: MeshInstance3D = _feedback.effects.active_effects("body_marks")[0]
	ContentMode.set_mode("clean", false)
	assert_bool(mark.visible).is_false()
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(0)
	assert_int(_feedback.effects.active_effects("emitters").size()).is_equal(0)
	assert_float(_player.rig().hit_weight).is_equal(0.0)
	assert_float(_player._kick_time_left).is_equal(0.0)


func test_bursts_have_small_meshes_and_only_puffs_use_particle_billboards() -> void:
	_hit("bullet", Vector3.FORWARD, 2.0)
	var blood: GPUParticles3D = _feedback.effects.active_effects("emitters")[0]
	_assert_droplets(blood)
	assert_float((blood.process_material as ParticleProcessMaterial).color.r).is_less(0.4)

	ContentMode.set_mode("clean", false)
	_hit("paint", Vector3.FORWARD, 0.0)
	var paint: GPUParticles3D = _feedback.effects.active_effects("emitters")[0]
	_assert_droplets(paint)
	var contact_y: float = paint.global_position.y
	var net_origin: Vector3 = _player.global_position - _player.aim_transform().basis.z * 6.0
	_police.player_hit.emit(PlayerHit.new("police", "net", net_origin, 0.0, float(_police.cfg("net_s", 3.0))))
	var dust: GPUParticles3D = _feedback.effects.active_effects("emitters")[0]
	_assert_puff(dust)
	assert_float(dust.global_position.y).is_less(contact_y - 0.4)

	ContentMode.set_mode("dystopia", false)
	_hit("energy", Vector3.FORWARD, 2.0)
	var sparks: GPUParticles3D = _feedback.effects.active_effects("emitters")[0]
	var spark_size: Vector3 = sparks.draw_pass_1.get_aabb().size
	var material: StandardMaterial3D = (sparks.draw_pass_1 as PrimitiveMesh).material
	assert_float(spark_size.x).is_less(0.02)
	assert_float(spark_size.y).is_greater(spark_size.x * 4.0)
	assert_int(material.billboard_mode).is_equal(BaseMaterial3D.BILLBOARD_DISABLED)
	assert_int(material.shading_mode).is_equal(BaseMaterial3D.SHADING_MODE_UNSHADED)
	assert_bool((sparks.process_material as ParticleProcessMaterial).get_particle_flag(ParticleProcessMaterial.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY)).is_true()
	assert_float((sparks.process_material as ParticleProcessMaterial).gravity.y).is_less(0.0)
	assert_float(sparks.lifetime).is_less(0.23)
	var smoke: GPUParticles3D = _feedback.effects.active_effects("emitters")[1]
	_assert_puff(smoke)
	assert_vector((smoke.process_material as ParticleProcessMaterial).direction).is_equal(Vector3.UP)
	assert_float((smoke.process_material as ParticleProcessMaterial).gravity.y).is_greater(0.0)
	assert_float((smoke.process_material as ParticleProcessMaterial).color.a).is_less(0.23)


func _assert_droplets(burst: GPUParticles3D) -> void:
	var material: StandardMaterial3D = (burst.draw_pass_1 as PrimitiveMesh).material
	assert_bool(burst.draw_pass_1 is SphereMesh).is_true()
	assert_float(burst.draw_pass_1.get_aabb().size.y).is_less(0.04)
	assert_int(material.billboard_mode).is_equal(BaseMaterial3D.BILLBOARD_DISABLED)
	assert_float((burst.process_material as ParticleProcessMaterial).color.a).is_equal(1.0)
	# The attacker is in front of the camera. The spray travels back along the shot.
	assert_float((burst.process_material as ParticleProcessMaterial).direction.dot(_player.aim_transform().basis.z)).is_greater(0.9)
	assert_float((burst.process_material as ParticleProcessMaterial).gravity.y).is_less(0.0)


func _assert_puff(burst: GPUParticles3D) -> void:
	var material: StandardMaterial3D = (burst.draw_pass_1 as PrimitiveMesh).material
	assert_float(burst.draw_pass_1.get_aabb().size.x).is_less(0.2)
	assert_int(burst.amount).is_less_equal(2)
	assert_int(material.billboard_mode).is_equal(BaseMaterial3D.BILLBOARD_PARTICLES)
	assert_bool(material.billboard_keep_scale).is_true()
	assert_int(material.blend_mode).is_equal(BaseMaterial3D.BLEND_MODE_MIX)
	assert_float((burst.process_material as ParticleProcessMaterial).color_ramp.gradient.sample(1.0).a).is_equal(0.0)


func test_contact_expiry_survives_an_early_clear_and_a_new_hit() -> void:
	var spec: Dictionary = _feedback.data["marks"]["blood"]
	var original: float = float(spec["seconds"])
	spec["seconds"] = 0.04
	_hit("bullet", Vector3.BACK, 2.0)
	_player.reset_facing(0.0)
	spec["seconds"] = 0.35
	_hit("bullet", Vector3.FORWARD, 2.0)
	_feedback.effects._process(0.12)
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(1)
	_feedback.effects._process(0.3)
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(0)
	assert_int(_feedback.effects.active_effects("emitters").size()).is_equal(0)
	spec["seconds"] = original


func test_lethal_hit_uses_normal_respawn_and_keeps_only_final_cue() -> void:
	_hit("bullet", Vector3.FORWARD, 80.0)
	assert_bool(_player.is_low_health()).is_true()
	_hit("bullet", Vector3.BACK, 20.0)
	var wanted: Wanted = _bed.get("_wanted")
	var banner: Label = _bed.get("_banner")
	assert_float(_player.health).is_equal(_player.max_health)
	assert_int(wanted.stars).is_equal(0)
	assert_bool(banner.visible).is_true()
	assert_str(banner.text).starts_with("WASTED")
	assert_str(_feedback.hud.direction).is_equal("rear")
	assert_float(_feedback.hud.remaining_s).is_equal(0.65)
	assert_int(_feedback.effects.active_effects("body_marks").size()).is_equal(0)
	assert_bool(_feedback.hud._injury_edge.visible).is_false()
	assert_bool(_feedback._breath.playing).is_false()
	assert_float(_player._kick_time_left).is_equal(0.0)


func test_low_health_scales_walk_and_sprint_only_while_on_foot_and_lethal() -> void:
	var threshold: float = _player.config.low_health_fraction * _player.max_health
	_player.health = threshold
	_player.refresh_low_health()
	assert_bool(_player.is_low_health()).is_false()
	_player.health -= 1.0
	_player.refresh_low_health()
	assert_bool(_player.is_low_health()).is_true()
	assert_bool(_feedback.hud._injury_edge.visible).is_true()
	assert_bool(_feedback._breath.playing).is_true()
	_assert_speed(false, _player.config.walk_speed_mps * 0.85)
	_assert_speed(true, _player.config.run_speed_mps * 0.85)
	var car: VehicleBody3D = auto_free(CAR_SCENE.instantiate())
	add_child(car)
	_player.enter_vehicle(car)
	assert_bool(_player.is_low_health()).is_false()
	assert_bool(_feedback._breath.playing).is_false()
	_player.exit_vehicle()
	assert_bool(_player.is_low_health()).is_true()
	_player.health = threshold
	_player.refresh_low_health()
	assert_bool(_player.is_low_health()).is_false()
	_assert_speed(true, _player.config.run_speed_mps)
	_player.health = 1.0
	_player.refresh_low_health()
	ContentMode.set_mode("clean", false)
	assert_bool(_player.is_low_health()).is_false()
	assert_bool(_feedback.hud._injury_edge.visible).is_false()
	assert_bool(_feedback._breath.playing).is_false()
	_assert_speed(false, _player.config.walk_speed_mps)


func _assert_speed(sprint: bool, expected: float) -> void:
	_player.velocity = Vector3.ZERO
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	_player._move(0.3)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	assert_float(Vector2(_player.velocity.x, _player.velocity.z).length()).is_equal_approx(expected, 0.01)


func test_wreck_applies_one_hit_and_retains_its_impulse() -> void:
	var before: float = _player.health
	var at: Vector3 = _player.global_position + Vector3.RIGHT * 4.0
	_player.velocity = Vector3.ZERO
	_bed.call("on_blast", at, 8.0, null)
	assert_float(_player.health).is_equal_approx(before - VehicleDamage.tun("blast_player_damage") * 0.5, 0.001)
	assert_vector(_player.velocity).is_equal_approx(Vector3(-4.5, 2.5, 0.0), Vector3.ONE * 0.001)


func test_play_log_records_hit_and_low_health_transitions_once() -> void:
	ContentMode.set_mode("dystopia", false)
	PlayLog.flush()
	_player.health = 31.0
	_hit("energy", Vector3.FORWARD, 2.0)
	_hit("energy", Vector3.BACK, 1.0)
	_player.health = _player.max_health
	_player.refresh_low_health()
	var rows: Array = PlayLog._records.filter(func(row: Dictionary) -> bool:
		return row["kind"] in ["player_hit", "player_low_health"])
	assert_int(rows.size()).is_equal(4)
	if rows.size() != 4:
		return
	assert_dict(rows[0]["fields"]).is_equal({
		"tone": "dystopia", "source_kind": "police", "impact": "energy",
		"direction": "front", "severity": "light", "damage": 2.0,
	})
	assert_dict(rows[1]["fields"]).is_equal({"tone": "dystopia", "entered": true, "health_fraction": 0.29})
	assert_str(rows[2]["fields"]["direction"]).is_equal("rear")
	assert_dict(rows[3]["fields"]).is_equal({"tone": "dystopia", "entered": false, "health_fraction": 1.0})
