extends Node
## Renders one scenario (add-trailer-scenarios). Run it as the main scene, with Godot's Movie
## Maker for video:
##   godot --path game --write-movie out.avi --fixed-fps 60 res://scenes/scenario_player.tscn -- \
##     --scenario=../trailer/scenarios/bust.json --style=gritty --stills=out/stills
## It loads the world with the scenario's arguments, lets it stream in around the first camera
## key, plays the scenario and quits. `--sidecar=path.json` records the frame the scenario starts
## on, so the edit can skip the loading frames. `--cast-version=0.5.0` dresses the player as
## that version's player 1 or 2 (the scenario's `plays_as`) from trailer/cast.json (`--cast=`),
## picking the cast first when the version has none. `--dry-run` skips the settle wait (tests).

const TESTBED := preload("res://scenes/play_testbed.tscn")
const LOAD_TIMEOUT_MS := 180000
const SETTLE_MAX_S := 20.0  # stream in at most this long before playing anyway
const QUIT_GRACE_S := 15.0

var scenario: Scenario
var runner: ScenarioRunner
var bed: Node
var _style: String = ""
var _stills: String = ""
var _sidecar: String = ""
var _dry_run: bool = false
var _cast_version: String = ""
var _trace: float = 0.0
var _sidecar_data: Dictionary = {}
var _cast: Dictionary = {}
var _watchdog: Thread
var _cast_file: String = ""


func _ready() -> void:
	var file := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			file = arg.get_slice("=", 1)
		elif arg.begins_with("--style="):
			_style = arg.get_slice("=", 1)
		elif arg.begins_with("--stills="):
			_stills = arg.get_slice("=", 1)
		elif arg.begins_with("--sidecar="):
			_sidecar = arg.get_slice("=", 1)
		elif arg == "--dry-run":
			_dry_run = true
		elif arg.begins_with("--cast-version="):
			_cast_version = arg.get_slice("=", 1)
		elif arg.begins_with("--trace="):
			_trace = float(arg.get_slice("=", 1))
		elif arg.begins_with("--size="):
			var wh := arg.get_slice("=", 1).split("x")
			if wh.size() == 2:
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif arg.begins_with("--cast="):
			_cast_file = arg.get_slice("=", 1)
	if file == "":
		_fail("no --scenario=path given")
		return
	if file.is_relative_path() and not file.begins_with("res://"):
		file = ProjectSettings.globalize_path("res://").path_join(file).simplify_path()
	scenario = Scenario.load_file(file)
	var errors := scenario.errors()
	if not errors.is_empty():
		_fail("%s: %s" % [file, "; ".join(errors)])
		return
	_play.call_deferred()


func _play() -> void:
	bed = TESTBED.instantiate()
	var extra := scenario.args()
	if _style != "":
		extra.append("--tone=" + _style)
	bed.set("extra_args", extra)  # parsed in the testbed's _ready, once its nodes exist
	add_child(bed)
	var deadline := Time.get_ticks_msec() + LOAD_TIMEOUT_MS
	while not bool(bed.get("map_loaded")) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not bool(bed.get("map_loaded")):
		_fail("the map did not load")
		return
	if _cast_version != "":
		var file := _cast_file if _cast_file != "" else ProjectSettings.globalize_path("res://../trailer/cast.json")
		_cast = TrailerCast.for_version(file, _cast_version)
		if _cast.is_empty():
			_fail("no valid cast for %s in %s" % [_cast_version, file])
			return
		var player: Node = bed.get("_player")
		player.apply_profile(_cast[scenario.plays_as()])
	runner = ScenarioRunner.new()
	runner.name = "ScenarioRunner"
	runner.stills_dir = _stills
	runner.cast = _cast
	runner.trace_every_s = _trace
	runner.setup(bed, scenario)
	add_child(runner)
	runner.prepare()
	var streamer: Node = bed.get("_streamer")
	var settle := 0.0
	var limit := 0.0 if _dry_run else float(scenario.data.get("settle_s", 3.0))
	while settle < SETTLE_MAX_S and (settle < limit or (not _dry_run and streamer != null and streamer.is_busy())):
		await get_tree().process_frame
		settle += get_process_delta_time()
	if not _write_sidecar({"scenario": scenario.id(), "style": _style, "cast_version": _cast_version, "start_frame": Engine.get_frames_drawn(), "fps": 60}):
		return
	runner.finished.connect(_done)
	runner.start()
	print("scenario: %s (%s) playing from frame %d" % [scenario.id(), _style if _style != "" else "live", Engine.get_frames_drawn()])


func _done() -> void:
	print("scenario: %s done at %.1f s, %d stills" % [scenario.id(), runner.t, runner.stills().size()])
	if _write_sidecar({"end_frame": Engine.get_frames_drawn()}):
		_quit(0)


## Quits; if the engine has not exited after QUIT_GRACE_S (it can hang mid-bust, with the
## arrest screen up), a watchdog thread ends the process. Movie Maker's frames are all written
## by then: only the AVI's index is missing, which ffmpeg does not need.
func _quit(code: int) -> void:
	_watchdog = Thread.new()
	_watchdog.start(func() -> void:
		OS.delay_msec(int(QUIT_GRACE_S * 1000.0))
		printerr("scenario: the engine did not quit; ending the process")
		OS.kill(OS.get_process_id()))
	get_tree().quit(code)


## Writes the sidecar when one was asked for; false (and the run fails) when it can't be: the
## clip step finds renders by their sidecars.
func _write_sidecar(extra: Dictionary) -> bool:
	if _sidecar == "":
		return true
	_sidecar_data.merge(extra, true)
	var f := FileAccess.open(_sidecar, FileAccess.WRITE)
	if f == null:
		_fail("can't write the sidecar %s (%s)" % [_sidecar, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(JSON.stringify(_sidecar_data))
	f.close()
	return true


func _fail(why: String) -> void:
	push_error("scenario: " + why)
	_quit(2)
