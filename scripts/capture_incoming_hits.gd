extends SceneTree
## Replays the original police/gang attacks through the rendered proving-ground testbed.
## Kept outside the game so the same capture runs on both revisions.

const LOAD_TIMEOUT_S := 120.0
const CAPTURE_TICKS := 5
const DETAIL_TICKS := 8
const INJURY_TICKS := 22
const ATTACK_DISTANCE_M := 7.0
const DETAIL_CAMERA := Vector3(1.7, 1.65, -2.4)
const VIEWPORT_SIZE := Vector2i(1280, 800)

var _bed: Node
var _player: Node3D
var _police: Node3D
var _gang: Node
var _day: Node
var _officer: Node3D
var _member: Node3D
var _tone: String
var _output: String
var _baseline: bool
var _dry_run: bool


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-out="):
			_output = arg.trim_prefix("--capture-out=")
		elif arg.begins_with("--tone="):
			_tone = arg.get_slice("=", 1)
		elif arg == "--dry-run":
			_dry_run = true
		elif arg == "--capture-revision=before":
			_baseline = true
	var scene: PackedScene = load("res://scenes/play_testbed.tscn")
	_bed = scene.instantiate()
	var deadline: int = Time.get_ticks_msec() + int(LOAD_TIMEOUT_S * 1000.0)
	root.add_child(_bed)
	while not _bed.get("map_loaded") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not _bed.get("map_loaded"):
		push_error("Capture could not load the proving ground")
		quit(1)
		return
	_player = _bed.get("_player")
	_player.apply_profile({"body": 0, "outfit": 0, "top": 1, "height": 1.0, "build": 1.0})
	_player.global_rotation = Vector3.ZERO
	_player.reset_facing(0.0)
	_police = _bed.get("_police")
	_gang = _bed.get("_factions")
	_day = _bed.get("_day_night")
	_police.set_physics_process(false)
	_gang.set_physics_process(false)
	var wanted: Node = _bed.get("_wanted")
	wanted.set_stars(3)
	await _ticks(40)
	_officer = _police.place_officer(_player.global_position + Vector3.FORWARD * ATTACK_DISTANCE_M)
	if _tone == "clean":
		var index: int = _gang.add_turf_around(_player.global_position, 12.0, 0)
		_member = _gang._crew_members(index)[0]
	var impact: String = "bullet" if _tone == "gritty" else "energy"
	var shots: Array[Dictionary]
	if _tone == "clean":
		shots = [
			{"name": "paint-front-day", "impact": "paint", "direction": "front"},
			{"name": "net-rear-night", "impact": "net", "direction": "rear", "night": true},
			{"name": "paint-detail", "impact": "paint", "direction": "front", "detail": true},
		]
	else:
		var mark: String = "blood" if _tone == "gritty" else "scorch"
		shots = [
			{"name": impact + "-front-day", "impact": impact, "direction": "front"},
			{"name": impact + "-rear-night", "impact": impact, "direction": "rear", "night": true},
			{"name": mark + "-detail", "impact": impact, "direction": "front", "detail": true},
			{"name": "low-health", "impact": impact, "direction": "rear", "night": true, "injury": true},
		]
	for shot: Dictionary in shots:
		if not await _capture(shot):
			quit(1)
			return
	var streamer: Node = _bed.get("_streamer")
	streamer.call("flush")
	_bed.queue_free()
	await process_frame
	await _ticks(35)
	quit()


func _capture(shot: Dictionary) -> bool:
	var detail: bool = shot.get("detail", false)
	var injury: bool = shot.get("injury", false)
	_day.fix_hour(23.0 if shot.get("night", false) else 12.0)
	_player.stuck_s = 0.0
	_player.reset_facing(0.0)
	_player.activate_camera()
	if not _baseline:
		var tuning: Resource = _player.config
		tuning.set("hit_kick_deg", 0.0)
	_player.health = 35.0 if injury else 100.0
	_bed.call("_update_stars")
	var shooter: Node = _bed.get("_shooter")
	shooter.weapons.slot = 0 if detail else 2
	shooter.hold_aim = not detail
	await _ticks(18)
	var source: Vector3 = Vector3.FORWARD if shot["direction"] == "front" else Vector3.BACK
	var before_health: float = _player.health
	var before_tags: int = _gang.tags
	var restraint: float = 0.0
	if shot["impact"] == "paint":
		_member.global_position = _player.global_position + source * ATTACK_DISTANCE_M
		_member.look_at(_player.global_position, Vector3.UP)
		_gang._fire(_member, _player, _gang.faction(_gang.turfs[_member.turf_index].faction), _gang.weapon("gun"))
	else:
		_officer.global_position = _player.global_position + source * ATTACK_DISTANCE_M
		_police._officer_cooldown[_officer] = 0.0
		_police._step_officer(_officer, 0.0)
		if shot["impact"] == "net":
			# Police physics is off here, so land the in-flight net by hand; the baseline has no flight.
			if _police.has_method("_step_net_flight"):
				_police._step_net_flight(float(_police.cfg("net_flight_s", 0.28)))
			restraint = float(_police.cfg("net_s", 3.0))
	var damage: float = float(_police.cfg("officer_damage", 9.0)) if _tone != "clean" else 0.0
	var tags: int = 1 if shot["impact"] == "paint" else 0
	if not is_equal_approx(before_health - _player.health, damage) or _gang.tags - before_tags != tags \
			or not is_equal_approx(_player.stuck_s, restraint):
		push_error("Unexpected attack outcome for %s/%s" % [_tone, shot["name"]])
		return false

	var closeup: Camera3D
	if detail:
		# Same fixed view as the testbed's --camera, relative to the settled player position.
		closeup = Camera3D.new()
		closeup.far = _player.camera().far
		_bed.add_child(closeup)
		closeup.global_position = _player.global_position + DETAIL_CAMERA
		closeup.look_at(_player.global_position + Vector3.UP * 1.22, Vector3.UP)
		closeup.make_current()
	var capture_ticks: int = DETAIL_TICKS if detail else CAPTURE_TICKS
	await _ticks(INJURY_TICKS if injury else capture_ticks)

	var path: String = _output.path_join("%s-%s.png" % [_tone, shot["name"]])
	if not _baseline:
		var feedback: Node = _bed.get("_hit_feedback")
		var hud: Control = feedback.get("hud")
		if hud.get("direction") != shot["direction"] or (injury and not _player.call("is_low_health")):
			push_error("Unexpected feedback for " + path)
			return false
	if not _dry_run:
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		if image == null or image.is_empty():
			push_error("The window returned no rendered image for " + path)
			return false
		if image.get_size() != VIEWPORT_SIZE:
			image.resize(VIEWPORT_SIZE.x, VIEWPORT_SIZE.y, Image.INTERPOLATE_LANCZOS)
		if image.save_png(path) != OK:
			push_error("Could not save " + path)
			return false
		print("capture: ", path)
	else:
		print("replayed: ", path.get_file(), " health=", _player.health, " net=", _player.stuck_s, " tags=", _gang.tags)
	if closeup != null:
		_player.activate_camera()
		closeup.queue_free()
	return true


func _ticks(count: int) -> void:
	for tick in range(count):
		await physics_frame
