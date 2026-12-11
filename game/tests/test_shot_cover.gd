extends GdUnitTestSuite
## add-hit-locations-and-cover 2.1-2.3: a landed NPC shot travels to its place on the body and
## cover on the way takes it. A driver is covered below the window line and exposed above it (the
## glass); crouched behind a low wall the body is covered where standing it was not.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")


func _floor() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor.add_child(shape)
	add_child(floor)
	floor.position = Vector3(0, -0.5, 0)


func _player(at: Vector3) -> Player:
	var p: Player = auto_free(PLAYER_SCENE.instantiate())
	add_child(p)
	p.global_position = at
	return p


func test_a_driver_is_covered_below_the_window_and_exposed_above() -> void:
	_floor()
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", "sedan")
	add_child(car)
	car.global_position = Vector3(0, 0.5, 0)
	car.freeze = true
	var p := _player(Vector3(0, 0.05, 0))
	p.enter_vehicle(car)
	for k in range(3):
		await get_tree().physics_frame
	var space := car.get_world_3d().direct_space_state
	var from := car.global_position + Vector3(-8.0, 1.2, 0.0)  # a shooter off the driver's side
	var belt := ShotCover.belt_of(car)
	var legs := ShotCover.blocker(space, from, p.hit_point(HitLocation.LEGS), [p.get_rid()], car, belt)
	assert_bool(legs.is_empty()).override_failure_message("the car didn't cover the driver's legs").is_false()
	assert_object(legs.get("collider")).is_same(car)
	var head := ShotCover.blocker(space, from, p.hit_point(HitLocation.HEAD), [p.get_rid()], car, belt)
	assert_bool(head.is_empty()).override_failure_message("the head was covered behind the glass").is_true()


func test_crouching_behind_a_low_wall_covers_the_body() -> void:
	_floor()
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 1.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.position = Vector3(0, 0.5, -1.0)  # a 1 m wall in front of the player
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var space := p.get_world_3d().direct_space_state
	var from := Vector3(0, 1.3, -10.0)
	var standing := ShotCover.blocker(space, from, p.hit_point(HitLocation.TORSO), [p.get_rid()])
	assert_bool(standing.is_empty()).override_failure_message("standing, the chest is above the wall").is_true()
	p.set_crouching(true)
	await get_tree().physics_frame
	assert_bool(p.crouching).is_true()
	var crouched := ShotCover.blocker(space, from, p.hit_point(HitLocation.TORSO), [p.get_rid()])
	assert_bool(crouched.is_empty()).override_failure_message("crouched, the wall should cover the chest").is_false()
	assert_float((p.get_node("Shape").shape as CapsuleShape3D).height).is_less(1.8)
	p.set_crouching(false)
	assert_float((p.get_node("Shape").shape as CapsuleShape3D).height).is_equal_approx(1.8, 0.001)


func test_a_covered_shot_marks_the_cover_and_hurts_the_car_not_the_person() -> void:
	_floor()
	var car: VehicleBody3D = auto_free(TrafficManager.DRIVABLE_CAR_SCENE.instantiate())
	car.set("vehicle_id", "sedan")
	add_child(car)
	car.freeze = true
	var dmg: VehicleDamage = car.get("damage")
	var before := dmg.health
	ShotCover.take({"position": car.global_position + Vector3(-0.9, 0.5, 0), "normal": Vector3.LEFT, "collider": car},
		{"decal": "hole", "vehicle_damage": 10.0}, "bullet", Vector3(-8, 1, 0), null)
	assert_float(dmg.health).is_less(before)


## The crouch bends the legs and keeps the feet on the ground, even with a weapon held: the
## weapon clears the leg-move channel every frame, which once wiped the crouch and left the body
## sunk a foot into the ground on straight legs. The crouch is now a clip, faded in.
func test_a_crouch_bends_the_legs_with_a_weapon_held() -> void:
	_floor()
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var rig: CharacterRig = p.get("_rig")
	var shin := CharacterMesh.bone_index("shin_l")
	# The foot: the shin's length below its pivot, along the shin.
	var shin_len := CharacterMesh.BONES[shin][2].y as float
	var foot_standing := (rig.bone_world(shin) * Vector3(0, -shin_len, 0)).y - p.global_position.y
	p.set_crouching(true)
	# What HeldWeapon does every frame with a gun out.
	rig.leg_override = {}
	rig.leg_weight = 0.0
	rig.step_clips(0.5)
	rig.repose()
	var bend := rig.skeleton.get_bone_pose_rotation(shin).get_angle()
	assert_float(bend).override_failure_message("the knee should be bent, not %.2f rad" % bend).is_greater(1.2)
	var foot := (rig.bone_world(shin) * Vector3(0, -shin_len, 0)).y - p.global_position.y
	assert_float(foot).override_failure_message("crouched, the foot is %.2f m from where it stood (%.2f)" % [foot, foot_standing]).is_equal_approx(foot_standing, 0.12)
	p.set_crouching(false)
	rig.step_clips(0.5)
	rig.repose()
	assert_float(rig.skeleton.get_bone_pose_rotation(shin).get_angle()).is_less(0.6)


## Getting into a car while crouched stands the body up at once: car moves and the driver's seat
## do not step the rig's clips, so a faded stand-up would leave the crouch on through the door
## move and the drive.
func test_standing_up_for_a_car_does_not_leave_the_crouch_on() -> void:
	_floor()
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var rig: CharacterRig = p.get("_rig")
	p.set_crouching(true)
	rig.step_clips(0.5)
	assert_str(rig.clip_on("lower")).is_equal("Crouch_Idle_Loop")
	p.set_crouching(false, 0.0)
	rig.repose()
	assert_str(rig.clip_on("lower")).is_equal("")
	assert_float(rig.skeleton.get_bone_pose_rotation(CharacterMesh.bone_index("shin_l")).get_angle()).is_less(0.1)


## Standing up normally and getting in before the fade ends: the stand-up is cut short too.
func test_getting_in_mid_stand_up_clears_the_crouch() -> void:
	_floor()
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var rig: CharacterRig = p.get("_rig")
	p.set_crouching(true)
	rig.step_clips(0.5)
	p.set_crouching(false)  # a normal stand-up, fading
	rig.step_clips(0.05)
	assert_str(rig.clip_playing("lower")).is_equal("Crouch_Idle_Loop")
	p.set_crouching(false, 0.0)  # what getting in does
	assert_str(rig.clip_playing("lower")).is_equal("")
	assert_float(rig.skeleton.get_bone_pose_rotation(CharacterMesh.bone_index("shin_l")).get_angle()).is_less(0.1)


## Shooters aim at the body as it is: a crouched player's chest is lower, so misses streak past
## at that height (a fixed 1 m sent them by a crouching player's head), and the firing line is
## checked to it. Anything without a hit point is still aimed at 1 m up.
func test_shots_aim_at_a_crouched_body_not_where_it_stood() -> void:
	_floor()
	var p := _player(Vector3(0, 0.05, 0))
	await get_tree().physics_frame
	var standing := ShotOdds.aim_point(p).y - p.global_position.y
	p.set_crouching(true)
	var crouched := ShotOdds.aim_point(p).y - p.global_position.y
	assert_float(crouched).override_failure_message("crouched, aimed %.2f m up (standing %.2f)" % [crouched, standing]).is_less(standing - 0.3)
	assert_float(crouched).is_less(0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var from := Vector3(0, 1.4, -15)
	for i in range(40):
		var past := ShotOdds.miss_point(from, ShotOdds.aim_point(p), rng)
		assert_float(past.y - p.global_position.y).is_less(crouched + 0.61)
	var post: Node3D = auto_free(Node3D.new())
	add_child(post)
	post.global_position = Vector3(5, 0, 0)
	assert_vector(ShotOdds.aim_point(post)).is_equal(Vector3(5, 1, 0))
	p.set_crouching(false)
