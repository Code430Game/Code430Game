extends SceneTree
## Replays a clean police net through the production effects, HUD and arrest pose.

const LOAD_TIMEOUT_MS := 120000
const FRAME_SIZE := Vector2i(1280, 800)
const FLOOR_RISE_M := 5.0
const SETTLE_TICKS := 14
const ESCAPE_TAP_LIMIT := 8
const STRUGGLE_ACTION: StringName = &"jump"

var _bed: Node3D
var _player: Node3D
var _police: Node3D
var _output: String
var _dry_run: bool
var _officer_reach: bool


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-out="):
			_output = arg.trim_prefix("--capture-out=")
		elif arg == "--dry-run":
			_dry_run = true
		elif arg == "--officer-reach":
			_officer_reach = true
	var scene: PackedScene = load("res://scenes/play_testbed.tscn")
	_bed = scene.instantiate()
	root.add_child(_bed)
	var deadline := Time.get_ticks_msec() + LOAD_TIMEOUT_MS
	while not bool(_bed.get("map_loaded")) and Time.get_ticks_msec() < deadline:
		await process_frame
	if not bool(_bed.get("map_loaded")):
		push_error("Capture could not load the proving ground.")
		quit(1)
		return

	_player = _bed.get("_player")
	_police = _bed.get("_police")
	var factions: Node = _bed.get("_factions")
	factions.set_physics_process(false)
	_police.set_physics_process(false)
	_player.set_physics_process(false)
	_player.apply_profile({"body": 0, "outfit": 0, "top": 1, "height": 1.0, "build": 1.0})
	_player.global_position += Vector3.UP * FLOOR_RISE_M
	_player.global_rotation = Vector3.ZERO
	_player.reset_facing(0.0)
	var origin := _player.global_position
	_build_floor(origin)

	var camera := Camera3D.new()
	_bed.add_child(camera)
	camera.global_position = origin + Vector3(2.6, 2.2, 4.5)
	camera.look_at(origin + Vector3(-0.7, 0.95, -1.4))
	camera.make_current()
	_bed.set("_fixed_cam", camera)

	var officer: Node3D = _police.place_officer(origin + Vector3(-1.7, 0.0, -4.6))
	officer.look_at(origin)
	var held: Node = officer.get_meta("held")
	held.aiming = true
	for tick in range(SETTLE_TICKS):
		await process_frame

	var success := await _capture_sequence(officer)
	var streamer: Node = _bed.get("_streamer")
	streamer.flush()
	_bed.queue_free()
	await process_frame
	quit(0 if success else 1)


func _capture_sequence(officer: Node3D) -> bool:
	_police._step_officer(officer, 0.0)
	var flight_s := float(_police.cfg("net_flight_s", 0.0))
	_police._step_net_flight(flight_s * 0.5)
	if _police._net_projectile == null or _player.stuck_s > 0.0:
		push_error("The net did not open in flight.")
		return false
	if not _officer_reach and not await _capture("in-flight"):
		return false

	_police._step_net_flight(flight_s * 0.5)
	_bed.call("_update_action_prompt")
	var bar: ProgressBar = _bed.get_node("HUD/NetTimer")
	if _player._net_wrap == null or not _player._net_wrap.visible or not bar.visible:
		push_error("The wrap and time bar did not appear.")
		return false
	if _officer_reach:
		return await _capture_reach(officer)
	if not await _capture("wrapped"):
		return false

	var delta := 1.0 / Engine.physics_ticks_per_second
	for tap in range(ESCAPE_TAP_LIMIT):
		await process_frame
		Input.action_press(STRUGGLE_ACTION)
		_player._move(delta)
		Input.action_release(STRUGGLE_ACTION)
		if _player.stuck_s <= 0.0:
			break
	_bed.call("_update_action_prompt")
	if _player._net_wrap.visible or bar.visible:
		push_error("The wrap and time bar did not clear after escape.")
		return false
	return await _capture("after-escape")


func _capture_reach(officer: Node3D) -> bool:
	var origin := _player.global_position
	var facing := (origin - officer.global_position).normalized()
	var stop := float(_police.cfg("busted_m", 3.0)) * 0.6
	officer.global_position = origin - facing * stop
	var reach: Dictionary = _police.cfg("arrest_reach", {})
	_police._check_busted(float(reach["blend_s"]))
	var held: Node = officer.get_meta("held")
	held._process(0.0)
	if _player.stuck_s <= 0.0 or held.rig.leg_weight < 1.0 or not held.rig.leg_override.has("spine"):
		push_error("The officer did not reach for the netted player.")
		return false

	var camera: Camera3D = _bed.get("_fixed_cam")
	var center := (origin + officer.global_position) * 0.5 + Vector3.UP * 0.95
	var views := {"front-three-quarter": 55.0, "side": 90.0}
	for label: String in views:
		var direction := facing.rotated(Vector3.UP, deg_to_rad(float(views[label])))
		camera.global_position = center + direction * 3.9 + Vector3.UP * 0.55
		camera.look_at(center)
		if not await _capture(label):
			return false
	return true


func _capture(label: String) -> bool:
	var path := _output.path_join("clean-%s.png" % label)
	if _dry_run:
		print("replayed: ", path.get_file())
		return true
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		push_error("The viewport returned no image for " + path)
		return false
	if image.get_size() != FRAME_SIZE:
		image.resize(FRAME_SIZE.x, FRAME_SIZE.y, Image.INTERPOLATE_LANCZOS)
	if image.save_png(path) != OK:
		push_error("Could not save " + path)
		return false
	print("capture: ", path)
	return true


func _build_floor(origin: Vector3) -> void:
	const FLOOR_SIZE := Vector3(25.0, 0.35, 25.0)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = FLOOR_SIZE
	shape.shape = bounds
	body.add_child(shape)
	var visual := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = FLOOR_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#777b80")
	material.roughness = 0.85
	box.material = material
	visual.mesh = box
	body.add_child(visual)
	_bed.add_child(body)
	body.global_position = origin - Vector3.UP * FLOOR_SIZE.y * 0.5
