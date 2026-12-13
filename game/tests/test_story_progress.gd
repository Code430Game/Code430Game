extends GdUnitTestSuite
## add-story-pack 2.3b: gates open when what they name is complete, a story's missions are
## offered in order, completing the last one completes the story once (with its signal), and the
## save keeps it all across sessions.

const PATH := "user://test_progress.json"


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func after_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _stories() -> Array:
	return [
		{"pack_id": "p", "id": "main", "kind": "main", "missions": ["one", "two"]},
		{"pack_id": "p", "id": "side", "kind": "side", "missions": ["extra"], "gates": {"requires": ["main"]}},
	]


func _progress() -> StoryProgress:
	var p := StoryProgress.new()
	p.path = PATH
	p.load_saved()
	return p


func _ids(list: Array[Dictionary]) -> PackedStringArray:
	var out := PackedStringArray()
	for o in list:
		out.append(str(o["mission_id"]))
	return out


func test_a_gated_side_story_waits_for_the_main_one() -> void:
	var p := _progress()
	assert_array(_ids(p.offered(_stories()))).contains_exactly(["one"])
	assert_str(p.complete_mission("p", "one", _stories())).is_equal("")
	assert_array(_ids(p.offered(_stories()))).contains_exactly(["two"])


func test_completing_the_last_mission_completes_the_story_and_opens_the_gate() -> void:
	var p := _progress()
	var got: Array = []
	p.story_completed.connect(func(pack: String, sid: String) -> void: got.append("%s:%s" % [pack, sid]))
	p.complete_mission("p", "one", _stories())
	assert_str(p.complete_mission("p", "two", _stories())).is_equal("main")
	assert_array(got).contains_exactly(["p:main"])
	assert_array(_ids(p.offered(_stories()))).contains_exactly(["extra"])
	# Completing again doesn't raise it twice
	p.complete_mission("p", "two", _stories())
	assert_int(got.size()).is_equal(1)


func test_progress_is_saved() -> void:
	var p := _progress()
	p.complete_mission("p", "one", _stories())
	p.complete_mission("p", "two", _stories())
	var again := _progress()
	assert_bool(again.story_done("p", "main")).is_true()
	assert_array(_ids(again.offered(_stories()))).contains_exactly(["extra"])


func test_a_guest_does_not_write_the_save() -> void:
	var p := _progress()
	p.saving = false
	p.complete_mission("p", "one", _stories())
	assert_bool(FileAccess.file_exists(PATH)).is_false()


func test_a_gate_counts_only_its_own_pack_and_declared_dependencies() -> void:
	var p := _progress()
	p.saving = false
	var stories := [{"pack_id": "q", "id": "side", "kind": "side", "missions": ["x"], "gates": {"requires": ["main"]}}]
	p._entry("other")["stories"]["main"] = true  # an unrelated pack's "main"
	assert_int(p.offered(stories).size()).is_equal(0)
	assert_int(p.offered(stories, func(_pack: String) -> Array: return ["other"]).size()).is_equal(1)



func test_no_save_while_the_save_is_not_allowed() -> void:
	var p := _progress()
	var guest := [true]
	p.may_save = func() -> bool: return not guest[0]
	p.complete_mission("p", "one", _stories())
	assert_bool(FileAccess.file_exists(PATH)).is_false()
	p.load_saved()  # leaving the session: back to what's on disk
	assert_bool(p.mission_done("p", "one")).is_false()
	guest[0] = false
	p.complete_mission("p", "one", _stories())
	assert_bool(FileAccess.file_exists(PATH)).is_true()



func test_a_local_gate_id_is_not_met_by_a_dependency_of_the_same_name() -> void:
	var p := _progress()
	p.saving = false
	var stories := [
		{"pack_id": "q", "id": "main", "kind": "main", "missions": ["m1"]},
		{"pack_id": "q", "id": "side", "kind": "side", "missions": ["x"], "gates": {"requires": ["main"]}},
	]
	p._entry("base")["stories"]["main"] = true  # the dependency's own "main" is done; q's isn't
	var deps := func(_pack: String) -> Array: return ["base"]
	assert_array(_ids(p.offered(stories, deps))).contains_exactly(["m1"])
	p._entry("q")["stories"]["main"] = true
	assert_array(_ids(p.offered(stories, deps))).contains_exactly(["x"])
