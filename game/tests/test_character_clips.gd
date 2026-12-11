extends GdUnitTestSuite
## add-character-animations: baked clips and the rig's clip layer.


func _rig() -> CharacterRig:
	var rig: CharacterRig = auto_free(CharacterRig.new())
	add_child(rig)
	return rig


func _rot(rig: CharacterRig, bone: String) -> Quaternion:
	return rig.skeleton.get_bone_pose_rotation(CharacterMesh.bone_index(bone))


## How far apart two rotations are, by component (Quaternion.angle_to reads ~0.02 rad for equal
## float32 rotations); q and -q are the same rotation.
func _diff(a: Quaternion, b: Quaternion) -> float:
	return minf((a - b).length(), (a + b).length())


func _hips_y(rig: CharacterRig) -> float:
	return rig.skeleton.get_bone_pose_position(CharacterMesh.bone_index("hips")).y


func test_the_baked_clips_load() -> void:
	for name in ["Crouch_Idle_Loop", "Crouch_Fwd_Loop", "Pistol_Idle_Loop", "Pistol_Shoot", "Hit_Chest", "Hit_Head", "OverhandThrow"]:
		assert_bool(CharacterClips.has(name)).override_failure_message(name).is_true()
	assert_bool(CharacterClips.loops("Crouch_Idle_Loop")).is_true()
	assert_bool(CharacterClips.loops("Pistol_Shoot")).is_false()
	assert_float(CharacterClips.length("OverhandThrow")).is_greater(0.3)


func test_a_lower_clip_poses_the_legs_and_leaves_the_arms() -> void:
	var rig := _rig()
	var standing := _hips_y(rig)
	rig.play_clip("Crouch_Idle_Loop", "lower", 0.0)
	rig.repose()
	var want := {}
	CharacterClips.sample("Crouch_Idle_Loop", 0.0, want)
	assert_float(_diff(_rot(rig, "thigh_l"), want["thigh_l"])).is_less(0.01)
	assert_float(_rot(rig, "thigh_l").get_angle()).is_greater(1.0)  # the knee comes up
	assert_float(_rot(rig, "upper_arm_l").get_angle()).is_less(0.01)  # the arms still walk (at rest)
	assert_float(_hips_y(rig)).is_less(standing - 0.25)  # the body drops with the legs
	assert_str(rig.clip_on("lower")).is_equal("Crouch_Idle_Loop")
	assert_str(rig.clip_on("upper")).is_equal("")


func test_clips_cross_fade() -> void:
	var rig := _rig()
	rig.play_clip("Idle_Loop", "full", 0.0)
	rig.repose()
	var idle := _rot(rig, "thigh_l")
	rig.play_clip("Crouch_Idle_Loop", "full", 0.2)
	rig.step_clips(0.1)
	rig.repose()
	var crouch := {}
	CharacterClips.sample("Crouch_Idle_Loop", 0.1, crouch)
	var mid := _rot(rig, "thigh_l")
	assert_float(_diff(mid, idle)).is_greater(0.2)
	assert_float(_diff(mid, crouch["thigh_l"])).is_greater(0.2)
	rig.step_clips(0.2)
	rig.repose()
	CharacterClips.sample("Crouch_Idle_Loop", 0.3, crouch)
	assert_float(_diff(_rot(rig, "thigh_l"), crouch["thigh_l"])).is_less(0.01)


func test_a_stopped_clip_fades_back_to_the_walk() -> void:
	var rig := _rig()
	var standing := _hips_y(rig)
	rig.play_clip("Crouch_Idle_Loop", "full", 0.0)
	rig.stop_clip("full", 0.15)
	assert_str(rig.clip_on("lower")).is_equal("")
	for i in range(10):
		rig.advance(0.02, 0.0)
	assert_float(_rot(rig, "thigh_l").get_angle()).is_less(0.01)
	assert_float(_hips_y(rig)).is_equal_approx(standing, 0.001)


func test_a_one_shot_fades_out_at_its_end() -> void:
	var rig := _rig()
	rig.play_clip("Hit_Chest", "upper", 0.05, true)
	var length := CharacterClips.length("Hit_Chest")
	rig.step_clips(length * 0.5)
	assert_str(rig.clip_on("upper")).is_equal("Hit_Chest")
	for i in range(ceili(length / 0.05) + 4):
		rig.step_clips(0.05)
	rig.repose()
	assert_str(rig.clip_on("upper")).is_equal("")
	assert_float(_rot(rig, "spine").get_angle()).is_less(0.01)


func test_a_playing_loop_is_not_restarted() -> void:
	var rig := _rig()
	rig.play_clip("Crouch_Fwd_Loop", "lower", 0.0)
	rig.step_clips(0.4)
	rig.repose()
	var before := _rot(rig, "thigh_l")
	rig.play_clip("Crouch_Fwd_Loop", "lower")  # every frame, as a player script would
	rig.repose()
	assert_float(_diff(_rot(rig, "thigh_l"), before)).is_less(0.001)


func test_layers_above_the_clip_still_win() -> void:
	## A weapon's arm pose sits over the upper clip, as it sits over the walk.
	var rig := _rig()
	rig.play_clip("Pistol_Idle_Loop", "upper", 0.0)
	var aim := Quaternion(Vector3.RIGHT, -1.4)
	rig.bone_override = {"upper_arm_l": aim}
	rig.override_weight = 1.0
	rig.repose()
	assert_float(_diff(_rot(rig, "upper_arm_l"), aim)).is_less(0.001)


func test_crouch_clips_keep_the_lowest_foot_on_the_ground() -> void:
	## The clip plants our own lowest foot where the library's is, whatever our legs' lengths
	## (our shin runs to the sole; the library has a foot under its ankle).
	for body in [0, 1]:
		var rig: CharacterRig = auto_free(CharacterRig.new())
		rig.profile = CharacterProfile.normalise({"body": body, "height": 1.08})
		add_child(rig)
		for clip in ["Crouch_Idle_Loop", "Crouch_Fwd_Loop"]:
			rig.play_clip(clip, "full", 0.0, false, true)
			for k in range(6):
				rig.step_clips(CharacterClips.length(clip) / 6.0)
				rig.repose()
				var lowest := INF
				for shin in ["shin_l", "shin_r"]:
					var i := CharacterMesh.bone_index(shin)
					var sole := rig.skeleton.get_bone_global_pose(i) * Vector3(0, -CharacterMesh.bone_pivot(i, rig.profile).y, 0)
					lowest = minf(lowest, sole.y)
				assert_float(lowest).override_failure_message("%s body %d: the lowest foot is at %.3f m" % [clip, body, lowest]).is_equal_approx(0.0, 0.02)


func test_the_feet_stay_on_the_ground_through_a_crouch_fade() -> void:
	## Mid-fade the legs are part walk, part clip; the hips are solved for that blend, not lerped
	## between two plantings (which floated the feet about 9 cm halfway).
	var rig := _rig()
	rig.play_clip("Crouch_Idle_Loop", "full", 0.2)
	for k in range(10):
		rig.step_clips(0.02)
		rig.repose()
		assert_float(_lowest_sole(rig)).override_failure_message("fading in, step %d: the lowest foot is at %.3f m" % [k, _lowest_sole(rig)]).is_equal_approx(0.0, 0.02)
	rig.stop_clip("full", 0.2)
	for k in range(9):
		rig.step_clips(0.02)
		rig.repose()
		assert_float(_lowest_sole(rig)).override_failure_message("fading out, step %d: the lowest foot is at %.3f m" % [k, _lowest_sole(rig)]).is_equal_approx(0.0, 0.02)


func _lowest_sole(rig: CharacterRig) -> float:
	var lowest := INF
	for shin in ["shin_l", "shin_r"]:
		var i := CharacterMesh.bone_index(shin)
		lowest = minf(lowest, (rig.skeleton.get_bone_global_pose(i) * Vector3(0, -CharacterMesh.bone_pivot(i, rig.profile).y, 0)).y)
	return lowest
