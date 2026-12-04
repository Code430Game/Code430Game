extends SceneTree
## A wall and raised floor give the production shooter an unobstructed, repeatable contact.

const LOAD_TIMEOUT_MS := 120000
const FRAME_SIZE := Vector2i(1280, 800)
const TORSO_Y := 1.23
const SUBJECT_DISTANCE := 2.8
const WALL_GAP := 1.1
const FLOOR_RISE := 5.0

var _bed: Node
var _player: Node3D
var _police: Node3D
var _shooter: Node
var _pool: Node
var _detail: Camera3D
var _tone: String
var _output: String
var _dry_run: bool
var _origin: Vector3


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
	var deadline: int = Time.get_ticks_msec() + LOAD_TIMEOUT_MS
	while not bool(_bed.get("map_loaded")) and Time.get_ticks_msec() < deadline:
		await process_frame
	if not bool(_bed.get("map_loaded")):
		push_error("Capture could not load the proving ground.")
		quit(1)
		return

	_player = _bed.get("_player")
	_police = _bed.get("_police")
	_shooter = _bed.get("_shooter")
	_pool = _shooter.impacts
	_police.set_physics_process(false)
	var gang: Node = _bed.get("_factions")
	gang.set_physics_process(false)
	_player.apply_profile({"body": 0, "outfit": 0, "top": 1, "height": 1.0, "build": 1.0})
	_player.set_physics_process(false)
	_shooter.set_physics_process(false)
	_origin = _player.global_position + Vector3.UP * FLOOR_RISE
	_player.global_position = _origin
	_player.global_rotation = Vector3.ZERO
	_player.reset_facing(0.0)
	_player._arm.global_basis = Basis.IDENTITY
	_player.camera().global_position = _origin + Vector3(-0.2, TORSO_Y, 0.5)
	_player.camera().global_basis = Basis.IDENTITY

	var target_at: Vector3 = _origin + Vector3.FORWARD * SUBJECT_DISTANCE
	_box(_origin + Vector3.DOWN * 0.18, Vector3(11.0, 0.35, 12.0), Color("#777b80"))
	_box(target_at + Vector3.FORWARD * WALL_GAP + Vector3.UP * 1.5,
		Vector3(5.6, 3.0, 0.22), Color("#b7b5ad"))
	_detail = Camera3D.new()
	_bed.add_child(_detail)
	var officer: Node3D = _police.place_officer(target_at)
	var rig: Node3D = officer.get_meta("rig")
	officer.look_at(_origin, Vector3.UP)
	var weapon: Dictionary = _select_gun()
	await _ticks(4)

	_player.activate_camera()
	_shooter._show_reticle(true)
	_hit(officer, weapon)
	if _shooter.hit_hud.confirm_remaining_s <= 0.0 or _pool.active_effects("world_marks").is_empty():
		_fail("The first hit did not produce confirmation and a rear stain.")
		return
	await _ticks(2)
	if not await _capture("reticle-confirmation"):
		return

	_detail_at(target_at + Vector3(1.05, 1.53, 1.45), rig.global_position + Vector3.UP * TORSO_Y)
	if _pool.active_effects("body_marks").is_empty():
		_fail("No mark on the target's body.")
		return
	if not await _capture("body-impact"):
		return

	var decal: Decal = _pool.active_effects("world_marks")[0]
	officer.global_position.x += 1.15
	_detail_at(decal.global_position + Vector3(-0.22, 0.15, 0.58), decal.global_position)
	if not await _capture("rear-surface"):
		return

	officer.global_position = target_at
	_pool.clear()
	officer.set_meta("hp", 1.0)
	officer.set_meta("last_hit", 0.0)
	await _ticks(2)
	_hit(officer, weapon)
	var outcome: String = "tagged" if _tone == "clean" else "down"
	if str(officer.get_meta("state", "")) != outcome or rig.hit_weight <= 0.0:
		_fail("Finishing hit did not retain the expected pose and gameplay outcome.")
		return
	var aim_height: float = 0.79 if outcome == "tagged" else 1.0
	_detail_at(target_at + Vector3(1.3, 1.32, 1.85), target_at + Vector3.UP * aim_height)
	if not await _capture("tag-out" if outcome == "tagged" else "stagger-before-fall"):
		return

	if _tone == "dystopia":
		_pool.clear()
		var mesh: Script = load("res://actors/character/character_mesh.gd")
		var arm: int = mesh.bone_index("upper_arm_l")
		var socket: Transform3D = _player.rig().bone_world(arm)
		var at: Vector3 = socket * Vector3(0.0, -0.11, 0.0)
		var hit_class: Script = load("res://actors/combat/player_hit.gd")
		var hit: RefCounted = hit_class.new("police", "energy", at + Vector3.RIGHT * 4.0, 9.0)
		hit.contact = at
		_bed.call("_receive_player_hit", hit)
		var stains: Array[Node3D] = _pool.active_effects("body_marks")
		if stains.is_empty() or _pool._body[0].contact.bone != arm:
			_fail("The incoming blaster shot missed the arm mesh.")
			return
		var scorch: Node3D = stains[0]
		_detail_at(scorch.global_position + scorch.global_basis.z * 0.32
			+ scorch.global_basis.x * 0.5 + Vector3.UP * 0.12, scorch.global_position)
		if not await _capture("player-arm-scorch"):
			return

	var streamer: Node = _bed.get("_streamer")
	streamer.flush()
	_bed.queue_free()
	quit()


func _select_gun() -> Dictionary:
	_shooter.weapons.slot = 2
	var weapon: Dictionary = _shooter.weapons.current().duplicate()
	weapon["spread_deg"] = 0.0
	return weapon


func _hit(officer: Node3D, weapon: Dictionary) -> void:
	var contact: Vector3 = officer.global_position + Vector3.UP * TORSO_Y + Vector3.BACK * 0.32
	_shooter.hit(weapon, officer.get_meta("body"), contact, Vector3.BACK,
		_origin + Vector3.UP * TORSO_Y, Vector3.BACK)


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


func _detail_at(at: Vector3, aim: Vector3) -> void:
	_shooter._show_reticle(false)
	_shooter.hit_hud.clear_confirm()
	_detail.global_position = at
	_detail.look_at(aim, Vector3.UP)
	_detail.make_current()


func _capture(label: String) -> bool:
	var path: String = _output.path_join("%s-%s.png" % [_tone, label])
	if _dry_run:
		print("replayed: ", path.get_file())
		return true
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("The viewport returned no image for " + path)
		return false
	if image.get_size() != FRAME_SIZE:
		image.resize(FRAME_SIZE.x, FRAME_SIZE.y, Image.INTERPOLATE_LANCZOS)
	if image.save_png(path) != OK:
		_fail("Could not save " + path)
		return false
	print("capture: ", path)
	return true


func _fail(message: String) -> void:
	push_error(message)
	quit(1)


func _ticks(count: int) -> void:
	for tick in range(count):
		await physics_frame
