extends GdUnitTestSuite
## add-trailer-scenarios: every trailer cast is one male and one female, picked at random per
## version (the same pair on a re-render), without the outfits or hair colours of the last two
## versions or the skin tone of the last one.

const CAST_FILE := "res://../trailer/cast.json"


func _bodies(cast: Dictionary) -> Array:
	return [int(cast["player1"]["body"]), int(cast["player2"]["body"])]


func test_a_cast_is_one_male_and_one_female() -> void:
	for v in ["0.5.0", "0.6.0", "0.7.0", "1.0.0", "1.2.3"]:
		var cast := TrailerCast.pick(v, {})
		assert_array(_bodies(cast)).contains_exactly_in_any_order([0, 1])
		assert_array(Array(TrailerCast.errors(cast))).is_empty()


func test_the_same_version_gets_the_same_pair() -> void:
	assert_dict(TrailerCast.pick("0.6.0", {})).is_equal(TrailerCast.pick("0.6.0", {}))
	assert_dict(TrailerCast.pick("0.6.0", {})).is_not_equal(TrailerCast.pick("0.7.0", {}))


func test_a_cast_without_both_sexes_is_refused() -> void:
	var male := {"body": 0}
	var e := TrailerCast.errors({"player1": male, "player2": male})
	assert_str(" ".join(e)).contains("one male")
	assert_str(" ".join(TrailerCast.errors({"player1": male}))).contains("player2 is missing")


func test_versions_sort_by_number() -> void:
	assert_bool(TrailerCast.version_less("0.9.0", "0.10.0")).is_true()
	assert_bool(TrailerCast.version_less("0.10.0", "0.9.0")).is_false()
	var casts := {"0.9.0": {"n": 9}, "0.10.0": {"n": 10}, "0.5.0": {"n": 5}, "0.11.0": {"n": 11}}
	var before := TrailerCast.earlier(casts, "0.11.0")
	assert_array(before.map(func(c: Dictionary) -> int: return c["n"])).is_equal([10, 9, 5])


func test_a_new_cast_avoids_what_viewers_remember() -> void:
	var casts := {}
	for minor in range(5, 25):
		var v := "0.%d.0" % minor
		var before := TrailerCast.earlier(casts, v)
		var cast := TrailerCast.pick(v, casts)
		for role in TrailerCast.ROLES:
			var p: Dictionary = cast[role]
			assert_bool(TrailerCast.repeats(p, before)).override_failure_message("%s %s repeats" % [v, role]).is_false()
		casts[v] = cast


func test_repeats_looks_back_two_versions_for_clothes_and_hair_one_for_skin() -> void:
	var newest := {"player1": {"body": 0, "outfit": 1, "hair_colour": 1, "skin": 1}, "player2": {"body": 1, "outfit": 1, "hair_colour": 1, "skin": 1}}
	var older := {"player1": {"body": 0, "outfit": 2, "hair_colour": 2, "skin": 2}, "player2": {"body": 1, "outfit": 2, "hair_colour": 2, "skin": 2}}
	var oldest := {"player1": {"body": 0, "outfit": 3, "hair_colour": 3, "skin": 3}, "player2": {"body": 1, "outfit": 3, "hair_colour": 3, "skin": 3}}
	var before := [newest, older, oldest]
	assert_bool(TrailerCast.repeats({"body": 0, "outfit": 2, "hair_colour": 5, "skin": 5}, before)).is_true()  # outfit, two back
	assert_bool(TrailerCast.repeats({"body": 0, "outfit": 5, "hair_colour": 1, "skin": 5}, before)).is_true()  # hair colour, last
	assert_bool(TrailerCast.repeats({"body": 0, "outfit": 5, "hair_colour": 5, "skin": 1}, before)).is_true()  # skin, last
	assert_bool(TrailerCast.repeats({"body": 0, "outfit": 5, "hair_colour": 5, "skin": 2}, before)).is_false()  # skin two back is fine
	assert_bool(TrailerCast.repeats({"body": 0, "outfit": 3, "hair_colour": 3, "skin": 3}, before)).is_false()  # three back is fine


func test_a_missing_version_is_cast_and_written_once() -> void:
	var file := ProjectSettings.globalize_path("user://test_cast_%d.json" % Time.get_ticks_usec())
	var first := TrailerCast.for_version(file, "0.6.0")
	assert_array(_bodies(first)).contains_exactly_in_any_order([0, 1])
	assert_dict(TrailerCast.load_list(file)).contains_keys(["0.6.0"])
	assert_dict(TrailerCast.for_version(file, "0.6.0")).is_equal(first)
	DirAccess.remove_absolute(file)


func test_a_list_breaking_the_rule_is_refused() -> void:
	var file := ProjectSettings.globalize_path("user://test_cast_bad_%d.json" % Time.get_ticks_usec())
	TrailerCast.save_list(file, {"0.6.0": {"player1": {"body": 1}, "player2": {"body": 1}}})
	var got := [null]
	assert_error(func() -> void: got[0] = TrailerCast.for_version(file, "0.6.0")).is_push_error("trailer cast 0.6.0: a cast needs one male (body A) and one female (body B)")
	assert_dict(got[0]).is_empty()
	DirAccess.remove_absolute(file)


func test_the_trailer_cast_list_keeps_the_rule() -> void:
	var casts := TrailerCast.load_list(ProjectSettings.globalize_path(CAST_FILE))
	for v: String in casts:
		assert_array(Array(TrailerCast.errors(casts[v]))).override_failure_message(v).is_empty()


## Review on #397: a cast list that doesn't read is reported, never overwritten.
func test_an_unreadable_cast_list_is_not_overwritten() -> void:
	var file := ProjectSettings.globalize_path("user://test_cast_broken_%d.json" % Time.get_ticks_usec())
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_string("{\"casts\": {\"0.5.0\": ")
	f.close()
	var got := [null]
	assert_error(func() -> void: got[0] = TrailerCast.for_version(file, "0.6.0")).is_push_error("trailer cast list %s does not read as JSON; fix it (git restore) before casting 0.6.0" % file)
	assert_dict(got[0]).is_empty()
	assert_str(FileAccess.get_file_as_string(file)).is_equal("{\"casts\": {\"0.5.0\": ")
	DirAccess.remove_absolute(file)


## Review on #397: a cast that can't be written is not used.
func test_a_cast_that_cant_be_saved_is_refused() -> void:
	var file := ProjectSettings.globalize_path("user://no_such_dir_%d/cast.json" % Time.get_ticks_usec())
	var got := [null]
	assert_error(func() -> void: got[0] = TrailerCast.for_version(file, "0.6.0")).is_push_error("trailer cast list %s not written (%s): 0.6.0 not recorded" % [file, "File not found"])
	assert_dict(got[0]).is_empty()
