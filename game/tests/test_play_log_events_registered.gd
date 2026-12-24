extends GdUnitTestSuite
## Every PlayLog.event name in the game's code is in events.json: an unlisted event is dropped
## without a word (fell_out and fire_stuck were, until this test).

const SCHEMA := "res://core/playlog/events.json"


func _scripts(dir: String, out: PackedStringArray) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with(".") or d == "addons" or d == "tests":
			continue
		_scripts(dir.path_join(d), out)


func test_every_logged_event_is_in_the_schema() -> void:
	var schema: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA))
	var re := RegEx.create_from_string("PlayLog\\.event\\(\\s*\"([a-z_]+)\"")
	var files := PackedStringArray()
	_scripts("res://", files)
	var missing := PackedStringArray()
	for path in files:
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			if not schema.has(m.get_string(1)):
				missing.append("%s in %s" % [m.get_string(1), path])
	assert_int(files.size()).is_greater(50)
	assert_array(Array(missing)).is_empty()
