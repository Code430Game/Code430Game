extends GdUnitTestSuite
## add-weapons-and-combat 2.6: the weapon in the hand, the arm's poses, the swing and the kick.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const ANGLE_TOLERANCE_DEG := 0.5
const POSITION_TOLERANCE_M := 0.001

var _previous_tone: String


func before_test() -> void:
	_previous_tone = ContentMode.current


func after_test() -> void:
	ContentMode.set_mode(_previous_tone, false)


func _rig() -> CharacterRig:
	var rig: CharacterRig = auto_free(CharacterRig.new())
	rig.profile = CharacterProfile.random()
	add_child(rig)
	return rig


func test_every_weapon_variant_has_a_model() -> void:
	for path in ["res://actors/combat/weapons.v0.json", "res://actors/police/officer_weapon.json"]:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var defs: Array = data["weapons"] if data.has("weapons") else [data]
		for d: Dictionary in defs:
			for mode: String in d["variants"]:
				var id := str(d["variants"][mode].get("model", ""))
				assert_str(id).override_failure_message("%s %s has no model" % [d["id"], mode]).is_not_empty()
				var built := HeldWeapon.build_model(id)
				var root: Node3D = built["root"]
				assert_int(root.get_child_count()).override_failure_message("model %s is empty" % id).is_greater(1)
				var gun := str(d.get("mechanic", "")) != "melee"
				assert_bool(built["muzzle"] != null).override_failure_message("%s muzzle" % id).is_equal(gun)
				assert_bool(built["tip"] != null).override_failure_message("%s tip" % id).is_equal(not gun)
				root.free()


func test_the_model_sits_in_the_hand_and_goes_with_empty_hands() -> void:
	var held: HeldWeapon = auto_free(HeldWeapon.new())
	held.rig = _rig()
	add_child(held)
	held.set_weapon({"model": "pistol"})
	assert_bool(held.has_weapon()).is_true()
	await get_tree().process_frame
	var hand := held.rig.skeleton.get_bone_global_pose(held.rig.skeleton.find_bone(HeldWeapon.FORE))
	assert_float(held.muzzle().distance_to(held.rig.skeleton.global_transform * hand.origin)).is_less(0.8)
	held.set_weapon({})
	assert_bool(held.has_weapon()).is_false()
	assert_bool(held.muzzle() == Vector3.INF).is_true()


func test_aiming_raises_the_arm_straight_ahead() -> void:
	var held_pose := HeldWeapon.arm_pose(false, -1.0, -1.0)
	var aim_pose := HeldWeapon.arm_pose(true, -1.0, -1.0)
	var down := Vector3.DOWN
	# The upper arm hangs near the side when held, and points ahead (-Z) when aiming.
	assert_float((held_pose[HeldWeapon.UPPER] * down).y).is_less(-0.9)
	assert_float((aim_pose[HeldWeapon.UPPER] * down).z).is_less(-0.99)


func test_a_swing_cuts_from_the_right_across_to_the_left() -> void:
	var start: Quaternion = HeldWeapon.arm_pose(false, 0.05, -1.0)[HeldWeapon.UPPER]
	var finish: Quaternion = HeldWeapon.arm_pose(false, 0.95, -1.0)[HeldWeapon.UPPER]
	# +X is the body's right while facing -Z.
	assert_float((start * Vector3.DOWN).x).is_greater(0.3)
	assert_float((finish * Vector3.DOWN).x).is_less(-0.3)


func test_a_shot_kicks_the_muzzle_up_then_settles() -> void:
	var still: Quaternion = HeldWeapon.arm_pose(true, -1.0, -1.0)[HeldWeapon.FORE]
	var kicked: Quaternion = HeldWeapon.arm_pose(true, -1.0, 0.0)[HeldWeapon.FORE]
	var settled: Quaternion = HeldWeapon.arm_pose(true, -1.0, 1.0)[HeldWeapon.FORE]
	assert_float(still.angle_to(kicked)).is_greater(0.2)
	assert_float(still.angle_to(settled)).is_less(0.01)


func test_a_swing_leaves_a_trail_then_ends() -> void:
	var held: HeldWeapon = auto_free(HeldWeapon.new())
	held.rig = _rig()
	add_child(held)
	held.set_weapon({"model": "sabre"})
	held.swing()
	assert_bool(held.swinging()).is_true()
	for i in range(6):
		await get_tree().process_frame
	assert_int(held._trail_pts.size()).is_greater(1)
	await get_tree().create_timer(HeldWeapon.SWING_S + HeldWeapon.TRAIL_LIFE_S + 0.1).timeout
	assert_bool(held.swinging()).is_false()
	assert_int(held._trail_pts.size()).is_equal(0)


func _aiming_shooter(tone: String = "gritty") -> Shooter:
	ContentMode.set_mode(tone, false)
	var fixture: Node3D = auto_free(Node3D.new())
	add_child(fixture)
	var player: Player = PLAYER_SCENE.instantiate()
	player.profile = {"body": 1, "height": 1.08, "build": 0.92}
	fixture.add_child(player)
	player.position = Vector3(12.0, 20.0, 30.0)
	player.rotation.y = 0.37
	player.set_physics_process(false)
	player._arm.process_mode = Node.PROCESS_MODE_DISABLED
	player.aiming = true
	player._orbit(1.0)
	player.camera().position.z = player._arm.spring_length
	player.reset_facing(0.0)
	var shooter := Shooter.new()
	shooter.player = player
	shooter.reticle = ColorRect.new()
	fixture.add_child(shooter.reticle)
	fixture.add_child(shooter)
	shooter.set_physics_process(false)
	shooter.hold_aim = true
	shooter.weapons.slot = 2
	shooter._ensure_held()
	shooter.held.set_process(false)
	return shooter


func _point_camera(player: Player, pitch_deg: float, yaw_deg: float) -> void:
	player._pitch = deg_to_rad(-pitch_deg)
	player._yaw = deg_to_rad(yaw_deg)
	player._apply_camera_angles()


func _pose_from_reticle(shooter: Shooter) -> void:
	shooter._physics_process(0.0)
	shooter.held._process(1.0 / HeldWeapon.BLEND_RATE)
	await get_tree().process_frame


func _direction(pitch_deg: float, yaw_deg: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(pitch_deg)).rotated(Vector3.UP, deg_to_rad(yaw_deg))


func test_visible_barrel_tracks_camera_pitch_and_yaw() -> void:
	var s := _aiming_shooter()
	var config := s.player.config
	var pitches: Array[float] = [-config.camera_pitch_max_deg, -25.0, 0.0, 30.0, -config.camera_pitch_min_deg]
	var yaws: Array[float] = [-40.0, 0.0, 40.0]
	for pitch: float in pitches:
		for yaw: float in yaws:
			_point_camera(s.player, pitch, yaw)
			await _pose_from_reticle(s)
			var ray: Array = s._aim_ray(float(s.weapons.current()["range_m"]), 0.0)
			assert_vector(s.held.aim_target).is_equal_approx(ray[1], Vector3.ONE * POSITION_TOLERANCE_M)
			var to_target := s.held.muzzle().direction_to(s.held.aim_target)
			var barrel := s.held.muzzle_direction()
			var label := "pitch %s°, yaw %s°" % [pitch, yaw]
			assert_float(rad_to_deg(barrel.angle_to(to_target))).override_failure_message(label).is_less(ANGLE_TOLERANCE_DEG)
			var aim := s.player.aim_transform()
			assert_float(rad_to_deg(barrel.angle_to(-aim.basis.z))).override_failure_message(label).is_less(2.0)


func test_visible_barrel_converges_on_the_near_reticle_contact() -> void:
	var s := _aiming_shooter("dystopia")
	_point_camera(s.player, 15.0, 35.0)
	var aim := s.player.aim_transform()
	var center := aim.origin - aim.basis.z * 4.0
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	shape.shape = sphere
	wall.add_child(shape)
	s.player.get_parent().add_child(wall)
	wall.global_position = center
	await get_tree().physics_frame
	await _pose_from_reticle(s)
	var contact := center + aim.basis.z * sphere.radius
	assert_vector(s.held.aim_target).is_equal_approx(contact, Vector3.ONE * POSITION_TOLERANCE_M)
	assert_float(rad_to_deg(s.held.muzzle_direction().angle_to(s.held.muzzle().direction_to(contact)))).is_less(ANGLE_TOLERANCE_DEG)
	assert_bool(s.reticle.visible).is_true()
	assert_vector(s.reticle.global_position + s.reticle.size * 0.5).is_equal_approx(
		s.player.camera().unproject_position(contact), Vector2.ONE * POSITION_TOLERANCE_M)


func test_arm_and_head_obey_the_configured_limits() -> void:
	var s := _aiming_shooter()
	for offset: Vector2 in [Vector2(105.0, 80.0), Vector2(-105.0, -80.0)]:
		_point_camera(s.player, offset.y, offset.x)
		await _pose_from_reticle(s)
		var config := s.player.config
		var yaw := signf(offset.x) * config.aim_pose_yaw_deg
		var pitch := config.aim_pose_pitch_max_deg if offset.y > 0.0 else config.aim_pose_pitch_min_deg
		var local := s.player.rig().global_basis.inverse() * s.held.muzzle_direction()
		assert_float(rad_to_deg(local.angle_to(_direction(pitch, yaw)))).is_less(ANGLE_TOLERANCE_DEG)
		var head := s.player.rig().bone_world(CharacterMesh.bone_index("head"))
		var head_dir := s.player.rig().global_basis.inverse() * -head.basis.z
		var share := config.aim_head_turn_share
		assert_float(rad_to_deg(head_dir.angle_to(_direction(pitch * share, yaw * share)))).is_less(ANGLE_TOLERANCE_DEG)


func test_body_turns_toward_aim_while_strafing() -> void:
	var s := _aiming_shooter()
	_point_camera(s.player, 0.0, 105.0)
	Input.action_press("move_left")
	for tick: int in range(30):
		s.player._orbit(1.0 / 60.0)
		s.player._move(1.0 / 60.0)
	Input.action_release("move_left")
	var facing := s.player._body_mesh.rotation.y
	assert_float(rad_to_deg(absf(angle_difference(facing, s.player._yaw)))).is_less(ANGLE_TOLERANCE_DEG)


func test_recoil_and_swing_layer_over_directional_aim_then_lower_normally() -> void:
	var s := _aiming_shooter()
	_point_camera(s.player, 30.0, 40.0)
	await _pose_from_reticle(s)
	var held := s.held
	var aimed := held.muzzle_direction()
	held.recoil()
	held._process(0.0)
	await get_tree().process_frame
	assert_float(held.muzzle_direction().y).is_greater(aimed.y)
	held._process(HeldWeapon.RECOIL_S)
	await get_tree().process_frame
	assert_float(rad_to_deg(held.muzzle_direction().angle_to(aimed))).is_less(ANGLE_TOLERANCE_DEG)

	held.swing()
	held._process(HeldWeapon.SWING_S * 0.5)
	var swing_pose := HeldWeapon.arm_pose(true, 0.5, 1.0)
	assert_float((held.rig.bone_override[HeldWeapon.UPPER] as Quaternion).angle_to(swing_pose[HeldWeapon.UPPER])).is_less(deg_to_rad(ANGLE_TOLERANCE_DEG))
	s.hold_aim = false
	s._physics_process(0.0)
	held._process(HeldWeapon.SWING_S)
	assert_dict(held.rig.bone_override).is_equal({
		HeldWeapon.UPPER: Quaternion(Vector3.RIGHT, 0.15),
		HeldWeapon.FORE: Quaternion(Vector3.RIGHT, 1.3),
	})


func test_directional_pose_preserves_shot_ray_and_paintball_launch() -> void:
	var s := _aiming_shooter("clean")
	_point_camera(s.player, 30.0, -40.0)
	await _pose_from_reticle(s)
	var target := s.held.aim_target
	s.held.aim_target = Vector3.INF
	s.held.rig.set_walk(0.9, 0.8)
	s.held.recoil()
	s.held._process(0.0)
	await get_tree().process_frame
	var original_muzzle := s.held.muzzle()
	var w := s.weapons.current()
	var range_m := float(w["range_m"])
	var original_ray := s._aim_ray(range_m, 0.0)
	var aim := s.player.aim_transform()
	s.held.aim_target = target
	s.held._process(0.0)
	await get_tree().process_frame
	assert_float(s.held.muzzle().distance_to(original_muzzle)).is_greater(0.1)
	assert_vector(s._muzzle()).is_equal_approx(original_muzzle, Vector3.ONE * POSITION_TOLERANCE_M)
	assert_array(s._aim_ray(range_m, 0.0)).is_equal(original_ray)
	assert_vector(original_ray[0]).is_equal_approx(aim.origin, Vector3.ONE * POSITION_TOLERANCE_M)
	assert_vector(original_ray[1]).is_equal_approx(aim.origin - aim.basis.z * range_m, Vector3.ONE * POSITION_TOLERANCE_M)
	w["spread_deg"] = 0.0
	s._launch(w)
	var ball: RigidBody3D = s._balls[0]
	var launch_velocity := original_muzzle.direction_to(original_ray[1]) * float(w["speed_mps"])
	assert_vector(ball.global_position).is_equal_approx(original_muzzle, Vector3.ONE * POSITION_TOLERANCE_M)
	assert_vector(ball.linear_velocity).is_equal_approx(launch_velocity, Vector3.ONE * POSITION_TOLERANCE_M)
