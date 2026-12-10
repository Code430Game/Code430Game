extends Node3D
## Every catalogue vehicle side by side: LOD0 in front, LOD1 behind, each in a palette colour,
## for screenshots. `--night` darkens the sky and lights the lamps; `--screenshot=path` saves
## a frame and quits; `--angle=front|side|rear|close|close_side` picks the camera; `--at=<id>` centres it on
## that vehicle. `--drivable` lines up the drivable cars (PlaceholderCar, frozen) instead of the
## meshes, `--doors-open` swings their front doors open (add-car-doors-and-pull-outs 1.2) and
## `--seated` puts the tallest driver in each seat (2.1).
##
## Run: Godot --path game res://scenes/vehicle_lineup.tscn -- --screenshot=/tmp/lineup.png

const SPACING_M := 3.4

var _screenshot := ""
var _night := false
var _angle := "front"
var _frames := 0
var _at := ""
var _drivable := false
var _doors_open := false
var _seated := false
var _move_at := -1.0  # --move-at=<s>: the get-in move frozen at that moment (2.2 screenshots)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot = arg.get_slice("=", 1)
		elif arg == "--night":
			_night = true
		elif arg.begins_with("--angle="):
			_angle = arg.get_slice("=", 1)
		elif arg.begins_with("--at="):
			_at = arg.get_slice("=", 1)
		elif arg == "--drivable":
			_drivable = true
		elif arg.begins_with("--move-at="):
			_drivable = true
			_seated = true
			_move_at = float(arg.get_slice("=", 1))
		elif arg == "--seated":
			_drivable = true
			_seated = true
		elif arg == "--doors-open":
			_drivable = true
			_doors_open = true
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.04, 0.05, 0.08) if _night else Color(0.62, 0.74, 0.86)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.12, 0.13, 0.18) if _night else Color(0.55, 0.58, 0.62)
	env.environment.glow_enabled = _night
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 0.08 if _night else 1.0
	sun.shadow_enabled = true
	add_child(sun)
	VehicleMesh.light_material().emission_energy_multiplier = VehicleMesh.LIGHT_NIGHT_ENERGY if _night else 0.0
	VehicleMesh.tail_material().emission_energy_multiplier = VehicleMesh.LIGHT_NIGHT_ENERGY * 0.6 if _night else 0.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 60)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.22, 0.24)
	plane.material = mat
	ground.mesh = plane
	add_child(ground)
	var ids: PackedStringArray = VehicleCatalogue.ids()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var step_m := SPACING_M * (1.7 if _drivable else 1.0)  # room for open doors
	var x0 := -step_m * (ids.size() - 1) * 0.5
	var focus_x := 0.0
	for i in range(ids.size()):
		var id := ids[i]
		var e: Dictionary = VehicleCatalogue.entry(id)
		var spacing := SPACING_M * (1.6 if e["body_class"] == "bus" else 1.0)
		var colour := VehicleCatalogue.pick_color(id, rng)
		if _drivable:
			var car: VehicleBody3D = TrafficManager.DRIVABLE_CAR_SCENE.instantiate()
			car.set("vehicle_id", id)
			car.freeze = true
			car.position = Vector3(x0 + i * step_m, 0.0, 0.0)
			add_child(car)
			car.call("set_body_color", colour)
			if _doors_open:
				for d: CarDoor in car.get("doors"):
					d.open()
					d.amount = 1.0
					d.step(0.0)
			var seat: Vector3 = car.get("driver_seat")
			if _seated and seat != Vector3.INF:
				var rig := CharacterRig.new()
				rig.profile = {"height": CharacterProfile.HEIGHT_MAX}
				var person := Node3D.new()
				car.add_child(person)
				person.add_child(rig)
				rig.bone_override = CarMoves.seated()
				rig.override_weight = 1.0
				rig.repose()
				var hips := rig.skeleton.get_bone_rest(CharacterMesh.bone_index("hips")).origin.y
				person.position = Vector3(seat.x, seat.y - hips, seat.z)
				var door: CarDoor = car.call("door", -1.0)
				if _move_at >= 0.0 and door != null:
					var move := CarMove.new(CarMoves.GET_IN, person, rig, car, door.box, seat, hips)
					move.event.connect(func(n: String) -> void:
						if n == "open_door":
							door.open()
						elif n == "close_door":
							door.close())
					var dt := 1.0 / 60.0
					while move.t < _move_at - 0.0001 and move.step(minf(dt, _move_at - move.t)):
						door.step(minf(dt, _move_at - move.t))
			if id == _at:
				focus_x = x0 + i * step_m
			continue
		for lod in [VehicleMesh.Lod.LOD0, VehicleMesh.Lod.LOD1]:
			var mi := MeshInstance3D.new()
			mi.mesh = VehicleMesh.build(e, lod, true, VehicleCatalogue.livery(id))
			mi.set_surface_override_material(0, VehicleMesh.body_material(colour))
			mi.position = Vector3(x0 + i * SPACING_M + (spacing - SPACING_M) * 0.5, 0, 0.0 if lod == VehicleMesh.Lod.LOD0 else 14.0)
			add_child(mi)
		if id == _at:
			focus_x = x0 + i * SPACING_M
	var cam := Camera3D.new()
	add_child(cam)
	match _angle:
		"side":
			cam.position = Vector3(-22, 4.0, -9)
			cam.look_at(Vector3(-2, 1.0, 3))
		"rear":
			cam.position = Vector3(4, 4.5, 32)
			cam.look_at(Vector3(0, 1.0, 7))
		"close_top":  # straight down on the --at car's cabin
			cam.position = Vector3(-0.3, 5.0, -0.2)
			cam.look_at(Vector3(-0.3, 0.0, -0.25))
		"close_side":  # straight at the driver's door of the --at car
			cam.position = Vector3(-3.4, 0.9, -0.4)
			cam.look_at(Vector3(0.0, 0.7, -0.4))
		"close":  # the driver's side of the --at car, close up
			cam.position = Vector3(-3.6, 1.5, 1.2)
			cam.look_at(Vector3(-0.5, 0.75, -0.4))
		_:
			cam.position = Vector3(4, 5.0, -17)
			cam.look_at(Vector3(0, 1.0, 4))
	cam.position.x += focus_x  # after look_at: slides the view sideways, same angle
	cam.fov = 55.0
	cam.current = true


func _process(_delta: float) -> void:
	_frames += 1
	if _screenshot != "" and _frames == 8:
		await RenderingServer.frame_post_draw
		var err := get_viewport().get_texture().get_image().save_png(_screenshot)
		print("screenshot: %s (%s)" % [_screenshot, error_string(err)])
		get_tree().quit()
