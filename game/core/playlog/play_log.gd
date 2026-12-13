extends Node
## Local JSON Lines recording. The main thread hands off a batch at intervals; a single
## writer owns the files, so session rotation and appends cannot overtake one another.

const EVENTS_PATH := "res://core/playlog/events.json"
const SESSION_LIMIT := 30
const FLUSH_SECONDS := 10.0
const SAMPLE_SECONDS := 60.0
const MSEC_PER_SECOND := 1000.0
const FORMAT_VERSION := 1
const SESSION_ID_BYTES := 8
const ID_PATTERN := "^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,127}\\z"
const FILE_PATTERN := "^[0-9]{8}T[0-9]{6}-[0-9]{3}-[a-f0-9]{16}\\.jsonl\\z"
const REPORT_PLAY_LOG_MAX_BYTES := 16 * 1024
## Only fixed game vocabulary can go in a report's string fields. Pack and other open-ended
## identifiers stay in the local file. The relay validates the same vocabulary against its schema.
const REPORT_IDS := {
	"kind": ["auto", "clear", "overcast", "rain", "snow", "fog",
		"map", "character", "story", "system", "helicopter", "health", "armour"],
	"tone": ["clean", "gritty", "dystopia"],
	"target_kind": ["officer", "gang", "pedestrian"],
	"impact": ["paint", "bullet", "energy", "blade", "fist", "net"],
	"outcome": ["stagger", "down", "tagged", "shove", "painted"],
	"kit": ["back_room"],
	"via": ["door", "car", "walk"],
	"result": ["succeeded", "deadline", "abandoned", "caught", "failed"],  # mission_end; mission and story ids stay local
	"location": ["head", "torso", "legs"],
}

var directory: String = "user://playlog"
var _definitions: Dictionary = {}
var _id_pattern: RegEx = RegEx.new()
var _flush_timer: Timer
var _sample_timer: Timer
var _sample: Callable
var _started_ms: int = 0
var _session: String = ""
var _records: Array[Dictionary] = []
var _writer: Writer = Writer.new()
var _report_lines: PackedStringArray = []
var _report_bytes: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(EVENTS_PATH))
	if parsed is Dictionary:
		_definitions = parsed
	_id_pattern.compile(ID_PATTERN)
	_flush_timer = _timer(FLUSH_SECONDS, flush)
	_sample_timer = _timer(SAMPLE_SECONDS, _record_sample)


## Starts a file with the current world's metadata and a callable for the once-a-minute sample.
func begin(map_id: String, packs: PackedStringArray, weather: String, hour: float, sample: Callable) -> void:
	if _writer.start(ProjectSettings.globalize_path(directory)) != OK:
		push_warning("Play log could not start its writer")
		return
	flush()
	var unix_ms := int(Time.get_unix_time_from_system() * MSEC_PER_SECOND)
	var utc := Time.get_datetime_string_from_unix_time(floori(unix_ms / MSEC_PER_SECOND))
	_session = "%s-%03d-%s" % [utc.replace("-", "").replace(":", ""), unix_ms % int(MSEC_PER_SECOND), Crypto.new().generate_random_bytes(SESSION_ID_BYTES).hex_encode()]
	_started_ms = Time.get_ticks_msec()
	var ids := PackedStringArray()
	for id in packs:
		if _id_pattern.search(id) != null:
			ids.append(id)
	_sample = sample
	_records.append({
		"kind": "session", "version": FORMAT_VERSION, "session": _session, "started_at": utc + "Z",
		"map": _safe_id(map_id), "packs": ids, "preset": _safe_id(Settings.current_preset_name),
		"tone": _safe_id(ContentMode.current), "weather": _safe_id(weather), "hour": hour,
		"coop_role": Session.role,
	})
	_report_lines.clear()
	_report_bytes = 0
	_append_report_event("session", 0, {"hour": hour, "kind": weather, "tone": ContentMode.current}, Vector3.INF)
	flush()
	_flush_timer.start()
	_sample_timer.start()


## Flushes the current session and stops recording until the next world starts.
func end() -> void:
	if _session.is_empty():
		return
	flush()
	_session = ""
	_report_lines.clear()
	_report_bytes = 0
	_sample = Callable()
	_flush_timer.stop()
	_sample_timer.stop()


## Queues an event at the given place, or at the local controlled body when omitted.
func event(kind: String, fields: Dictionary = {}, at: Vector3 = Vector3.INF) -> bool:
	if not _definitions.has(kind):
		push_warning("Unknown play log event: " + kind)
		return false
	if _session.is_empty():
		return false
	var definition: Dictionary = _definitions[kind]
	if definition.get("world", false) and Session.is_client():
		return false
	var schema: Dictionary = definition["fields"]
	if fields.size() != schema.size():
		return false
	var values: Dictionary = {}
	for key: String in schema:
		var value: Variant = fields.get(key)
		if not _valid_value(value, schema[key]):
			return false
		values[key] = value
	if not at.is_finite():
		var body := Players.local_controlled_body()
		if is_instance_valid(body) and body.is_inside_tree():
			at = body.global_position
	var time_ms := Time.get_ticks_msec() - _started_ms
	_records.append({
		"kind": kind, "time_ms": time_ms,
		"x": at.x if at.is_finite() else null, "z": at.z if at.is_finite() else null,
		"fields": values,
	})
	_append_report_event(kind, time_ms, values, at)
	return true


## Records a local vehicle entry using the catalogue id or the helicopter type.
func vehicle_entered(car: VehicleBody3D) -> void:
	event("vehicle_entered", {"kind": vehicle_kind(car), "helicopter": car is FlyableHelicopter}, car.global_position)


## Returns the identifier used in the log for a vehicle.
func vehicle_kind(car: Node) -> String:
	if car is FlyableHelicopter:
		return "helicopter"
	return _safe_id(str(car.get("vehicle_id"))) if "vehicle_id" in car else "unknown"


## Hands pending records to the writer without waiting for disk.
func flush() -> void:
	if _records.is_empty():
		return
	_writer.enqueue(_session, _records)
	_records = []


## Returns the shareable tail of this session, including events still waiting for the disk writer.
func report_tail() -> String:
	return "".join(_report_lines)


func _append_report_event(kind: String, time_ms: int, fields: Dictionary, at: Vector3) -> void:
	var shared: Dictionary = {}
	for key: String in fields:
		var value: Variant = fields[key]
		if (
			value is bool or value is int or (value is float and is_finite(value))
			or (value is String and value in REPORT_IDS.get(key, []))
		):
			shared[key] = value
	var row := {"kind": kind, "time_ms": time_ms, "fields": shared}
	if at.is_finite():
		row["x"] = at.x
		row["z"] = at.z
	var line := JSON.stringify(row) + "\n"
	var bytes := line.to_utf8_buffer().size()
	if bytes > REPORT_PLAY_LOG_MAX_BYTES:
		return
	while _report_bytes + bytes > REPORT_PLAY_LOG_MAX_BYTES:
		_report_bytes -= _report_lines[0].to_utf8_buffer().size()
		_report_lines.remove_at(0)
	_report_lines.append(line)
	_report_bytes += bytes


func _timer(seconds: float, callback: Callable) -> Timer:
	var timer := Timer.new()
	timer.wait_time = seconds
	timer.ignore_time_scale = true
	timer.timeout.connect(callback)
	add_child(timer)
	return timer


func _record_sample() -> void:
	if _sample.is_valid():
		_sample.call()


func _safe_id(value: String) -> String:
	return value if _id_pattern.search(value) != null else "unknown"


func _valid_value(value: Variant, type: String) -> bool:
	match type:
		"id": return value is String and _id_pattern.search(value) != null
		"bay_id": return value is String and not value.is_empty()
		"number": return (value is int or value is float) and is_finite(float(value))
		"bool": return value is bool
	return false


func _exit_tree() -> void:
	flush()
	_writer.stop()


class Writer:
	extends RefCounted
	var _thread: Thread = Thread.new()
	var _wake: Semaphore = Semaphore.new()
	var _mutex: Mutex = Mutex.new()
	var _jobs: Array[Dictionary] = []
	var _stopping: bool = false

	## Starts the writer on the first session.
	func start(path: String) -> Error:
		if _thread.is_started():
			return OK
		return _thread.start(_write_batches.bind(path))

	## Transfers ownership of the records to the writer.
	func enqueue(session: String, records: Array[Dictionary]) -> void:
		_mutex.lock()
		var wake := _jobs.is_empty()
		_jobs.append({"session": session, "records": records})
		_mutex.unlock()
		if wake:
			_wake.post()

	## Completes pending writes before the game exits.
	func stop() -> void:
		if not _thread.is_started():
			return
		_mutex.lock()
		_stopping = true
		_mutex.unlock()
		_wake.post()
		_thread.wait_to_finish()

	func _write_batches(path: String) -> void:
		var pattern := RegEx.create_from_string(FILE_PATTERN)
		var build: Dictionary = BuildInfo.read(BuildInfo.DEFAULT_PATH, false)
		# Commit and build type suffice to identify the build. Branch names can be personal text.
		var build_id := {"commit": str(build["commit"]), "source": str(build["source"]), "dirty": bool(build["dirty"])}
		while true:
			_wake.wait()
			_mutex.lock()
			var jobs := _jobs
			_jobs = []
			var stopping := _stopping
			_mutex.unlock()
			for job in jobs:
				_write_batch(path, job, pattern, build_id)
			if stopping:
				return


	func _write_batch(path: String, job: Dictionary, pattern: RegEx, build: Dictionary) -> void:
		var records: Array[Dictionary] = job["records"]
		var first: bool = records[0]["kind"] == "session"
		var filename := path.path_join(job["session"] + ".jsonl")
		if first:
			if DirAccess.make_dir_recursive_absolute(path) != OK:
				push_warning("Play log could not create its directory")
				return
			records[0]["build"] = build
		var file := FileAccess.open(filename, FileAccess.WRITE if first else FileAccess.READ_WRITE)
		if file == null:
			push_warning("Play log could not open the session file")
			return
		file.seek_end()
		var lines := PackedStringArray()
		for record in records:
			lines.append(JSON.stringify(record) + "\n")
		file.store_buffer("".join(lines).to_utf8_buffer())
		file.flush()
		file.close()
		if first:
			_prune(path, pattern)


	func _prune(path: String, pattern: RegEx) -> void:
		var sessions := PackedStringArray()
		for filename in DirAccess.get_files_at(path):
			if pattern.search(filename) != null:
				sessions.append(filename)
		sessions.sort()
		for i in range(sessions.size() - SESSION_LIMIT):
			if DirAccess.remove_absolute(path.path_join(sessions[i])) != OK:
				push_warning("Play log could not remove an old session")
