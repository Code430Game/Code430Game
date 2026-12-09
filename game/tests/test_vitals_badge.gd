extends GdUnitTestSuite
## update-player-hud: the vitals badge shows health and armour as rings in a tone with damage,
## hides in clean, and pulses the full meter while the player stands on a pickup it can't use.

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current
	ContentMode.set_mode("gritty", false)


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


func _badge() -> VitalsBadge:
	var b: VitalsBadge = auto_free(VitalsBadge.new())
	add_child(b)
	return b


func test_rings_follow_health_and_armour() -> void:
	var b := _badge()
	b.show_vitals(60.0, 100.0, 40.0, 100.0)
	assert_float(b.health).is_equal_approx(0.6, 0.001)
	assert_float(b.armour).is_equal_approx(0.4, 0.001)
	assert_bool(b.visible).is_true()


func test_low_health_turns_red() -> void:
	var b := _badge()
	b.show_vitals(100.0, 100.0, 0.0, 100.0)
	assert_object(b.health_color()).is_equal(VitalsBadge.WHITE)
	b.show_vitals(20.0, 100.0, 0.0, 100.0)
	assert_object(b.health_color()).is_equal(VitalsBadge.RED)


func test_hidden_in_clean() -> void:
	var b := _badge()
	ContentMode.set_mode("clean", false)
	b.show_vitals(100.0, 100.0, 0.0, 100.0)
	assert_bool(b.visible).is_false()
	ContentMode.set_mode("dystopia", false)
	b.show_vitals(100.0, 100.0, 0.0, 100.0)
	assert_bool(b.visible).is_true()


func test_a_pulse_grows_the_badge_and_strobes_the_ring_until_stopped() -> void:
	var b := _badge()
	b.show_vitals(100.0, 100.0, 77.0, 100.0)
	b.pulse("health")
	var grew := false
	var dark := false
	for i in range(30):
		b._process(1.0 / 60.0)
		grew = grew or b.scale.x > 1.01
		dark = dark or not b.strobe_on()
	assert_bool(grew).override_failure_message("the badge never grew").is_true()
	assert_bool(dark).override_failure_message("the ring never strobed").is_true()
	assert_float(b._ring_alpha("armour")).is_equal(1.0)
	b.pulse("")
	assert_object(b.scale).is_equal(Vector2.ONE)
	assert_bool(b.strobe_on()).is_true()


func test_a_flash_lights_the_filled_ring_once() -> void:
	var b := _badge()
	b.flash("armour")
	assert_str(b.flashing).is_equal("armour")
	b._process(1.0)
	assert_str(b.flashing).is_equal("")
