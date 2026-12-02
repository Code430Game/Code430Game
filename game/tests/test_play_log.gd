extends GdUnitTestSuite
## The local writer's schema, timers, role boundaries and file lifetime.

const LOGGER := preload("res://core/playlog/play_log.gd")
const AT := Vector3(12.5, 9.0, -32.0)

var _log: Node
var _dir: String
var _role: String


func before_test() -> void:
	_role = Session.role
	Session.role = "offline"
	_dir = ProjectSettings.globalize_path("user://test_playlog_%d" % Time.get_ticks_usec())
	_log = LOGGER.new()
	_log.directory = _dir
	add_child(_log)


func after_test() -> void:
	Session.role = _role
	if is_instance_valid(_log):
		_log.free()
	for filename in DirAccess.get_files_at(_dir):
		DirAccess.remove_absolute(_dir.path_join(filename))
	DirAccess.remove_absolute(_dir)


func _begin(sample: Callable = Callable()) -> String:
	_log.begin("test.map", PackedStringArray(["test.map", "test.characters"]), "rain", 21.5, sample)
	return _dir.path_join(str(_log._session) + ".jsonl")


func _wait_for(path: String, marker: String) -> String:
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			var contents := FileAccess.get_file_as_string(path)
			if contents.contains(marker):
				return contents
		await get_tree().create_timer(0.01).timeout
	return ""


func test_session_header_is_first_and_records_use_the_schema() -> void:
	var path := _begin()
	assert_bool(_log.event("unknown_kind", {}, AT)).is_false()
	assert_bool(_log.event("weather_changed", {"kind": "arbitrary free text"}, AT)).is_false()
	assert_bool(_log.event("weather_changed", {"kind": "snow", "account": "test"}, AT)).is_false()
	assert_bool(_log.event("weather_changed", {"kind": "snow"}, AT)).is_true()
	_log.free()  # quitting drains the last batch
	var rows := FileAccess.get_file_as_string(path).split("\n", false)
	assert_int(rows.size()).is_equal(2)
	if rows.size() != 2:
		return
	var header: Dictionary = JSON.parse_string(rows[0])
	assert_str(header["kind"]).is_equal("session")
	assert_str(header["session"]).is_equal(path.get_file().get_basename())
	assert_str(header["map"]).is_equal("test.map")
	assert_array(header["packs"]).is_equal(["test.map", "test.characters"])
	assert_str(header["coop_role"]).is_equal("offline")
	assert_str(header["weather"]).is_equal("rain")
	assert_str(header["preset"]).is_equal(Settings.current_preset_name)
	assert_str(header["tone"]).is_equal(ContentMode.current)
	assert_float(header["hour"]).is_equal(21.5)
	assert_array(header["build"].keys()).contains_exactly_in_any_order(["commit", "source", "dirty"])
	var event: Dictionary = JSON.parse_string(rows[1])
	assert_str(event["kind"]).is_equal("weather_changed")
	assert_float(event["x"]).is_equal(AT.x)
	assert_float(event["z"]).is_equal(AT.z)
	assert_int(int(event["time_ms"])).is_greater_equal(0)
	assert_dict(event["fields"]).is_equal({"kind": "snow"})


func test_timers_make_a_readable_prefix_while_the_game_is_still_running() -> void:
	var path := _begin(func() -> void:
		_log.event("sample", {"frame_ms": 7.5, "physics_ms": 6.2, "fps": 60, "driving": false, "hour": 21.5, "speed_mps": 0}, AT)
		_log._sample_timer.stop())
	assert_float(_log._flush_timer.wait_time).is_equal(10.0)
	assert_float(_log._sample_timer.wait_time).is_equal(60.0)
	_log._sample_timer.start(0.02)
	_log._flush_timer.start(0.05)
	var contents := await _wait_for(path, '"kind":"sample"')
	assert_bool(contents.ends_with("\n")).is_true()
	var rows := contents.split("\n", false)
	assert_int(rows.size()).is_equal(2)
	if rows.size() == 2:
		var sample: Dictionary = JSON.parse_string(rows[1])
		assert_float(sample["fields"]["frame_ms"]).is_equal(7.5)
		assert_float(sample["x"]).is_equal(AT.x)


func test_rotation_keeps_the_newest_thirty_session_files() -> void:
	assert_int(DirAccess.make_dir_recursive_absolute(_dir)).is_equal(OK)
	for i in range(1, 31):
		var path := _dir.path_join("202601%02dT000000-000-0000000000000000.jsonl" % i)
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_line("{}")
	var other := FileAccess.open(_dir.path_join("other.jsonl"), FileAccess.WRITE)
	other.store_line("{}")
	other.close()
	var path := _begin()
	_log.free()
	var files := DirAccess.get_files_at(_dir)
	assert_int(files.size()).is_equal(31)
	assert_bool(files.has(path.get_file())).is_true()
	assert_bool(files.has("other.jsonl")).is_true()
	assert_bool(files.has("20260101T000000-000-0000000000000000.jsonl")).is_false()
	assert_bool(files.has("20260102T000000-000-0000000000000000.jsonl")).is_true()


func test_role_changes_keep_world_events_on_the_host_and_local_events_on_each_peer() -> void:
	Session.role = "host"
	var host := _begin()
	assert_bool(_log.event("ambulance_arrived", {}, AT)).is_true()
	Session.role = "client"
	var guest := _begin()
	assert_bool(_log.event("ambulance_arrived", {}, AT)).is_false()
	assert_bool(_log.event("weather_changed", {"kind": "rain"}, AT)).is_false()
	assert_bool(_log.event("vehicle_entered", {"kind": "helicopter", "helicopter": true}, AT)).is_true()
	_log.free()
	var host_log := FileAccess.get_file_as_string(host)
	var guest_log := FileAccess.get_file_as_string(guest)
	assert_str(host_log).contains('"coop_role":"host"').contains('"kind":"ambulance_arrived"')
	assert_str(guest_log).contains('"coop_role":"client"').contains('"kind":"vehicle_entered"')
	assert_bool(guest_log.contains("ambulance_arrived")).is_false()
