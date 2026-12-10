extends GdUnitTestSuite
## The pure parts of the synthesiser: pitch, gains, noise, and that voices fill their buffers.


func test_engine_pitch_rises_with_speed_and_throttle() -> void:
	var idle := Synth.engine_hz(0.0, 0.0)
	assert_float(idle).is_between(50.0, 60.0)
	assert_float(Synth.engine_hz(4.0, 0.0)).is_greater(idle)
	assert_float(Synth.engine_hz(4.0, 1.0)).is_greater(Synth.engine_hz(4.0, 0.0))
	assert_float(Synth.engine_hz(30.0, 0.0)).is_greater(Synth.engine_hz(12.0, 0.0))


func test_impact_and_tyre_gains_are_clamped() -> void:
	assert_float(Synth.impact_gain(0.5)).is_equal(0.0)
	assert_float(Synth.impact_gain(8.5)).is_equal_approx(0.5, 1e-6)
	assert_float(Synth.impact_gain(50.0)).is_equal(1.0)
	assert_float(Synth.tyre_gain(0.0)).is_equal(0.0)
	assert_float(Synth.tyre_gain(100.0)).is_equal(1.0)
	assert_float(AmbienceAudio.level_for(0)).is_equal_approx(0.25, 1e-6)
	assert_float(AmbienceAudio.level_for(100)).is_equal(1.0)


func test_noise_stays_in_range_and_varies() -> void:
	var state: Array = [12345]
	var lo := 1.0
	var hi := -1.0
	for i in range(1000):
		var n := Synth.noise(state)
		lo = minf(lo, n)
		hi = maxf(hi, n)
	assert_float(lo).is_between(-1.0, -0.5)
	assert_float(hi).is_between(0.5, 1.0)


func test_ambience_voice_fills_its_buffer() -> void:
	var amb: AmbienceAudio = auto_free(AmbienceAudio.new())
	add_child(amb)
	await get_tree().process_frame
	await get_tree().process_frame
	var pb: AudioStreamGeneratorPlayback = amb._player.get_stream_playback()
	assert_object(pb).is_not_null()
	assert_int(pb.get_frames_available()).is_less(int(Synth.MIX_RATE * Synth.BUFFER_S))


func test_engine_voice_is_silent_when_nobody_drives() -> void:
	# The idle note used to follow the player on foot across the city.
	var car: VehicleBody3D = auto_free(load("res://actors/vehicles/placeholder_car.tscn").instantiate())
	add_child(car)
	var va := VehicleAudio.new()
	va.car = car
	car.add_child(va)
	car.driver_peer_id = 0
	assert_bool(va.engine_running()).is_false()
	car.driver_peer_id = Players.LOCAL_PEER_ID
	assert_bool(va.engine_running()).is_true()


func test_generator_outlives_its_freed_player() -> void:
	# The generator playback reads its stream on the audio thread a mix after the player stops;
	# freeing both at once crashed the mixer (signal 11 after the testbed teardown in CI).
	var p := Synth.make_player("Master")
	add_child(p)
	p.play()
	var gen: WeakRef = weakref(p.stream)
	p.free()
	await get_tree().process_frame
	assert_bool(gen.get_ref() != null).is_true()  # a bool: an object assert would hold the stream
	await get_tree().create_timer(Synth.KEEP_AFTER_EXIT_S + 0.2).timeout
	await get_tree().process_frame
	assert_bool(gen.get_ref() == null).is_true()


## The exit-134 race (2026-12-10): the stream used to go on a 0.5 s frame-time timer, which a
## long teardown frame could run out before the mixer's last mix. Now it stays until nothing
## but the retired list holds its playback (the audio server has let go), or the cap.
func test_a_retired_generator_waits_for_its_playback_to_be_released() -> void:
	var gen := AudioStreamGenerator.new()
	var held := gen.instantiate_playback()  # stands in for the audio server still holding it
	var entry: Array = [gen, held, 0, 1_000_000]
	assert_bool(Synth._releasable(entry, 10)).is_false()  # past the earliest, still held elsewhere
	assert_bool(Synth._releasable(entry, 1_000_001)).is_true()  # the cap
	held = null  # the server let go: only the entry holds it now
	assert_bool(Synth._releasable(entry, 10)).is_true()
	assert_bool(Synth._releasable([gen, null, 500, 1_000_000], 10)).is_false()  # not before the earliest
