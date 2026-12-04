extends SceneTree
## Holds the player in place and uses the production shoulder camera, aim pose and reticle.

const LOAD_TIMEOUT_MS := 120000
const FRAME_SIZE := Vector2i(1280, 800)
const FLOOR_RISE := 5.0
const SETTLE_TICKS := 14
const AIM_TOLERANCE_DEG := 2.0

var _bed: Node
var _player: Node3D
var _shooter: Node
var _tone: String
var _output: String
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
	_shooter = _bed.get("_shooter")
	var police: Node = _bed.get("_police")
	var factions: Node = _bed.get("_factions")
	police.set_physics_process(false)
	factions.set_physics_process(false)
	_player.set_physics_process(false)
	_player.apply_profile({"body": 0, "outfit": 0, "top": 1, "height": 1.0, "build": 1.0})
	_player.global_position += Vector3.UP * FLOOR_RISE
	_player.global_rotation = Vector3.ZERO
	_player.reset_facing(0.0)
	_player.aiming = true
	_player._orbit(1.0)
	_player.activate_camera()
	_shooter.weapons.slot = 2
	_shooter.hold_aim = true

	var origin := _player.global_position
	_box(origin + Vector3.DOWN * 0.18, Vector3(22.0, 0.35, 24.0), Color("#777b80"))
	_box(origin + Vector3(0.0, 3.5, -7.0), Vector3(15.0, 7.0, 0.22), Color("#b7b5ad"))
	var shots := [
		["level", 0.0, 0.0],
		["up-30", 30.0, 0.0],
		["down-25", -25.0, 0.0],
		["off-body-40", 0.0, -40.0],
	]
	var status := 0
	for shot: Array in shots:
		if not await _capture(shot[0], shot[1], shot[2]):
			status = 1
			break
	var streamer: Node = _bed.get("_streamer")
	streamer.flush()
	_bed.queue_free()
	quit(status)


func _capture(label: String, pitch_deg: float, yaw_deg: float) -> bool:
	_player._pitch = deg_to_rad(-pitch_deg)
	_player._yaw = deg_to_rad(yaw_deg)
	_player._apply_camera_angles()
	for tick: int in range(SETTLE_TICKS):
		await physics_frame
	await process_frame
	var held: Node3D = _shooter.held
	var to_target: Vector3 = held.muzzle().direction_to(held.aim_target)
	if not _shooter.reticle.is_visible_in_tree() or not to_target.is_finite() \
			or rad_to_deg(held.muzzle_direction().angle_to(to_target)) > AIM_TOLERANCE_DEG:
		push_error("The reticle or visible aim pose did not settle for " + label)
		return false

	var path := _output.path_join("%s-%s.png" % [_tone, label])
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


func _box(at: Vector3, size: Vector3, tint: Color) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = size
	shape.shape = bounds
	body.add_child(shape)
	var visual := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.85
	box.material = mat
	visual.mesh = box
	body.add_child(visual)
	_bed.add_child(body)
	body.global_position = at
