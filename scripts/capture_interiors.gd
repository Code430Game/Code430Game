extends SceneTree
## Captures the proving ground's first street door, its room and the matching exit.

const LOAD_TIMEOUT_MS := 120000
const FRONT_DISTANCE_M := 8.0
const FRONT_SIDE_M := 2.8
const FRONT_HEIGHT_M := 2.4
const FRONT_FOCUS_HEIGHT_M := 1.4
const ROOM_CAMERA_HEIGHT_M := 1.65
const ROOM_CAMERA_OFFSET_M := 0.4
const EXIT_DISTANCE_M := 3.0
const EXIT_SIDE_M := 0.6
const EXIT_FOCUS_HEIGHT_M := 1.1

var _output: String


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-out="):
			_output = arg.trim_prefix("--capture-out=")
	var scene: PackedScene = load("res://scenes/play_testbed.tscn")
	var bed: Node3D = scene.instantiate()
	root.add_child(bed)
	var deadline: int = Time.get_ticks_msec() + LOAD_TIMEOUT_MS
	while not bool(bed.get("map_loaded")) and Time.get_ticks_msec() < deadline:
		await process_frame
	if not bool(bed.get("map_loaded")):
		push_error("Capture could not load the proving ground.")
		quit(1)
		return

	var doors: RefCounted = bed.get("_interior_doors")
	var player: Node3D = bed.get("_player")
	var loader: Node = bed.get("_interior_loader")
	var prompt: Label = bed.get("_prompt")
	var door: RefCounted = (doors.get("doors") as Array)[0]
	var door_position: Vector3 = door.get("position")
	var door_outward: Vector3 = door.get("outward")
	var camera := Camera3D.new()
	bed.add_child(camera)
	camera.global_position = door_position + door_outward * FRONT_DISTANCE_M \
		+ Vector3.UP.cross(door_outward) * FRONT_SIDE_M + Vector3.UP * FRONT_HEIGHT_M
	camera.look_at(door_position + Vector3.UP * FRONT_FOCUS_HEIGHT_M)
	camera.make_current()
	bed.set("_fixed_cam", camera)
	await process_frame
	if prompt.text not in ["Y  enter", "E  enter"] or not await _capture("for-lease-front.png"):
		push_error("Capture could not see the enter prompt at the For Lease front.")
		quit(1)
		return

	Input.action_press("interact")
	await physics_frame
	await physics_frame
	Input.action_release("interact")
	while bool(player.get("input_locked")):
		await process_frame
	if not bool(loader.call("is_inside")):
		push_error("Capture could not enter the room.")
		quit(1)
		return

	var room: Node3D = loader.get_node("BackRoom")
	var exit_position: Vector3 = room.get("exit_position")
	var exit_facing: Vector3 = room.get("exit_facing")
	var bounds: AABB = room.get("bounds")
	var body_mesh: Node3D = player.get_node("Mesh")
	body_mesh.hide()
	camera.global_position = room.to_global(exit_position + exit_facing * ROOM_CAMERA_OFFSET_M) \
		+ Vector3.UP * ROOM_CAMERA_HEIGHT_M
	camera.look_at(room.to_global(bounds.get_center()))
	var success: bool = await _capture("back-room-from-door.png")
	camera.global_position = room.to_global(exit_position + exit_facing * EXIT_DISTANCE_M
		+ Vector3.UP.cross(exit_facing) * EXIT_SIDE_M + Vector3.UP * ROOM_CAMERA_HEIGHT_M)
	camera.look_at(room.to_global(exit_position + Vector3.UP * EXIT_FOCUS_HEIGHT_M))
	if not await _capture("back-room-exit.png"):
		success = false
	var streamer: Object = bed.get("_streamer")
	streamer.call("flush")
	# Quit without awaiting a frame: a windowed run that is covered can stop ticking.
	bed.queue_free()
	quit(0 if success else 1)


func _capture(filename: String) -> bool:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var path: String = _output.path_join(filename)
	if image == null or image.is_empty() or image.save_png(path) != OK:
		push_error("Could not save " + path)
		return false
	print("capture: ", path)
	return true
