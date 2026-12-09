extends GdUnitTestSuite
## `--holdout`: the code-built firing range for scripted police firefights. Officers must not be
## able to climb the dock or arrest the player on it, and the scripted aim must point at them.


func _police_cfg() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://actors/police/police_config.json"))


func test_officers_cannot_jump_onto_the_dock() -> void:
	assert_float(HoldoutRange.DOCK_HEIGHT_M).is_greater(float(_police_cfg()["officer_jump_step_max_m"]))


func test_the_player_stands_on_the_dock_back_from_its_edge() -> void:
	var holdout: HoldoutRange = auto_free(HoldoutRange.new())
	add_child(holdout)
	var stand := holdout.build(Vector3(10.0, 2.0, -5.0), 0.0)
	assert_float(stand.y).is_equal_approx(2.0 + HoldoutRange.DOCK_HEIGHT_M, 0.001)
	# The corridor opens toward -Z at yaw 0: the front edge is that way, STAND_BACK_M off.
	var edge_z := -5.0 - HoldoutRange.DOCK_HALF_DEPTH_M
	assert_float(stand.z - edge_z).is_equal_approx(HoldoutRange.STAND_BACK_M, 0.001)
	assert_object(holdout.get_node("Dock")).is_instanceof(StaticBody3D)
	for wall: String in ["WallW", "WallE", "WallBack"]:
		assert_object(holdout.get_node(wall)).is_instanceof(StaticBody3D)


func test_the_range_turns_with_the_players_facing() -> void:
	var holdout: HoldoutRange = auto_free(HoldoutRange.new())
	add_child(holdout)
	var stand := holdout.build(Vector3.ZERO, PI * 0.5)  # facing -X
	assert_float(stand.x).is_equal_approx(-(HoldoutRange.DOCK_HALF_DEPTH_M - HoldoutRange.STAND_BACK_M), 0.001)
	assert_float(stand.z).is_equal_approx(0.0, 0.001)


func test_the_scripted_aim_points_at_a_target_ahead_and_below() -> void:
	var aim := HoldoutRange.aim_angles(Vector3(0.0, 3.0, 0.0), Vector3(0.0, 1.0, -10.0))
	assert_float(aim.x).is_equal_approx(0.0, 0.001)
	assert_float(aim.y).is_less(0.0)
	assert_float(HoldoutRange.aim_angles(Vector3.ZERO, Vector3(-5.0, 0.0, 0.0)).x).is_equal_approx(PI * 0.5, 0.001)


func test_the_aim_clears_the_dock_edge_for_an_officer_against_the_dock() -> void:
	# In the dock's own frame: the player's eye, the dock's front edge, an officer touching it.
	var eye := Vector3(0.0, HoldoutRange.DOCK_HEIGHT_M + HoldoutRange.EYE_HEIGHT_M, -HoldoutRange.DOCK_HALF_DEPTH_M + HoldoutRange.STAND_BACK_M)
	var edge_z := -HoldoutRange.DOCK_HALF_DEPTH_M
	var target := Vector3(0.0, HoldoutRange.AIM_HEIGHT_M, edge_z - 0.32)
	var t := (edge_z - eye.z) / (target.z - eye.z)
	assert_float(lerpf(eye.y, target.y, t)).is_greater(HoldoutRange.DOCK_HEIGHT_M + 0.05)

