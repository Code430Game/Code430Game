extends GdUnitTestSuite
## Backlog 2026-10-06 (human: "ideally a shadow would be wicked too"): a soft blob under the
## police helicopter by day, on the ground straight below, fading with height and gone at night.
## The searchlight lens glows while the spotlight is active.


func _helicopter() -> PoliceHelicopter:
	var h: PoliceHelicopter = auto_free(PoliceHelicopter.new())
	h.config = {}
	add_child(h)
	h.set_physics_process(false)  # placed by hand; no flying
	return h


func test_the_blob_fades_with_height_and_is_gone_at_night() -> void:
	var h := _helicopter()
	var full := h.tun("shadow_alpha")
	assert_float(h.shadow_alpha_at(10.0, 0.0)).is_equal_approx(full, 0.001)
	var mid := h.shadow_alpha_at(80.0, 0.0)
	assert_float(mid).is_between(0.01, full - 0.01)
	assert_float(h.shadow_alpha_at(h.tun("shadow_fade_to_m") + 1.0, 0.0)).is_equal(0.0)
	assert_float(h.shadow_alpha_at(10.0, h.tun("shadow_night_off"))).is_equal(0.0)
	assert_float(h.shadow_alpha_at(10.0, 1.0)).is_equal(0.0)
	assert_float(h.shadow_alpha_at(10.0, h.tun("shadow_night_off") * 0.5)).is_equal_approx(full * 0.5, 0.001)
	assert_float(h.shadow_size_at(60.0)).is_greater(h.shadow_size_at(0.0))


func test_the_blob_lies_on_the_ground_straight_below() -> void:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor.add_child(shape)
	add_child(floor)
	floor.global_position = Vector3(0, 4.5, 0)  # top at y 5
	var h := _helicopter()
	h.global_position = Vector3(3, 60, -2)
	await get_tree().physics_frame
	h.night = 0.0
	h.update_shadow()
	var blob: MeshInstance3D = h.get_node("Shadow")
	assert_bool(blob.visible).is_true()
	assert_float(blob.global_position.y).is_equal_approx(5.06, 0.02)
	assert_float(Vector2(blob.global_position.x - 3.0, blob.global_position.z + 2.0).length()).is_less(0.01)
	h.night = 1.0
	h.update_shadow()
	assert_bool(blob.visible).is_false()


func test_searchlight_lens_glows_only_while_the_spotlight_is_on() -> void:
	var h := _helicopter()
	var target: Node3D = auto_free(Node3D.new())
	add_child(target)
	h.position.y = 55.0
	h.target = target
	h.last_seen = target.position
	h.state = PoliceHelicopter.State.CHASE
	h.night = 1.0
	h._update_light()
	assert_bool(h._light.visible and h._beam.visible and h._lamp_material.emission_enabled).is_true()
	assert_bool(h._lamp_material.emission == h._light.light_color).is_true()

	h.night = 0.0
	h._update_light()
	assert_bool(h._light.visible or h._beam.visible or h._lamp_material.emission_enabled).is_false()

	h.night = 1.0
	h.state = PoliceHelicopter.State.TAKEOFF
	h._update_light()
	assert_bool(h._lamp_material.emission_enabled).is_false()


func test_the_police_helicopter_is_heard_from_the_ground() -> void:
	# fix/helicopter-heard-by-everyone: it had no sound at all.
	var h := _helicopter()
	assert_object(h.voice).is_not_null()
	assert_float(h.voice.level).is_equal(1.0)


## #387: under a tunnel or garage roof, the searchlight lit the road through the roof. The beam
## stops on the roof; without shadows (deck) the spotlight goes out, with them (high) it stays.
func test_the_searchlight_stops_at_a_roof_over_the_player() -> void:
	var roof: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	roof.add_child(shape)
	add_child(roof)
	roof.global_position = Vector3(0, 7.5, 0)  # top at y 8, the player under it at y 0
	var h := _helicopter()
	var target: Node3D = auto_free(Node3D.new())
	add_child(target)
	h.global_position = Vector3(10, 55, 0)
	h.target = target
	h.last_seen = target.position
	h.state = PoliceHelicopter.State.CHASE
	h._sees = true
	h.night = 1.0
	await get_tree().physics_frame
	h._light.shadow_enabled = false
	h._update_light()
	assert_bool(h._beam.visible).is_true()
	var cone := h._beam.mesh as CylinderMesh
	var lowest := h._beam.global_position.y - cone.height * 0.5 * h._beam.global_basis.y.normalized().y
	assert_float(lowest).override_failure_message("the beam reaches y %.2f, under the roof" % lowest).is_greater(7.5)
	assert_bool(h._light.visible).override_failure_message("lit past the roof with no shadows").is_false()
	h._light.shadow_enabled = true
	h._update_light()
	assert_bool(h._light.visible).is_true()
	# In the open the light is on either way.
	roof.global_position.y = -50.0
	await get_tree().physics_frame
	h._light.shadow_enabled = false
	h._update_light()
	assert_bool(h._light.visible).is_true()


## #261: seen from inside, the beam cone was a dome over the road around the player, and from
## 150 m away a 120 m spotlight left no pool on the ground. The cone fades out near the camera,
## and the light reaches past its aim at any distance.
func test_the_beam_fades_near_the_camera_and_the_light_reaches_its_aim() -> void:
	var h := _helicopter()
	var target: Node3D = auto_free(Node3D.new())
	add_child(target)
	h.global_position = Vector3(140, 60, 0)
	h.target = target
	h.last_seen = target.position
	h.state = PoliceHelicopter.State.CHASE
	h._sees = true
	h.night = 1.0
	await get_tree().physics_frame
	h._update_light()
	var bm := h._beam.material_override as StandardMaterial3D
	assert_int(bm.distance_fade_mode).is_equal(BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA)
	assert_float(bm.distance_fade_min_distance).is_greater(0.0)
	assert_float(bm.distance_fade_max_distance).is_greater(bm.distance_fade_min_distance)
	var reach := h._searchlight.global_position.distance_to(target.global_position)
	assert_float(reach).is_greater(120.0)
	assert_float(h._light.spot_range).is_equal_approx(reach * h.tun("light_reach_scale"), 0.01)
	# Close in, the light still reaches its minimum.
	h.global_position = Vector3(2, 6, 0)
	h._update_light()
	assert_float(h._light.spot_range).is_equal_approx(PoliceHelicopter.MIN_LIGHT_RANGE_M, 0.01)
