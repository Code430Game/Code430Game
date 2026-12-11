extends Node3D
## People side by side for screenshots (add-character-features): each outfit twice, body A then
## body B beside it, so the bodies compare like for like. `--tone=` sets
## the content mode, `--angle=front|side` the camera, `--screenshot=path` saves a frame and quits.
##
## Run: Godot --path game res://scenes/character_lineup.tscn -- --screenshot=/tmp/people.png
##
## `--clips=A,B,...` (add-character-animations) instead shows one person per baked clip, posed
## at `--clip-t=` (a share of the clip's length, default 0.3), with the clip's name above them;
## `--clips=all` shows every clip.

const SPACING_M := 0.85
const COLUMNS := 5

var _screenshot := ""
var _angle := "front"
var _frames := 0
var _clips: Array = []
var _clip_t := 0.3


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_screenshot = arg.get_slice("=", 1)
		elif arg.begins_with("--angle="):
			_angle = arg.get_slice("=", 1)
		elif arg.begins_with("--clips="):
			var v := arg.get_slice("=", 1)
			_clips = CharacterClips.names() if v == "all" else Array(v.split(","))
		elif arg.begins_with("--clip-t="):
			_clip_t = float(arg.get_slice("=", 1))
		elif arg.begins_with("--tone="):
			ContentMode.set_mode(arg.get_slice("=", 1), false)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.74, 0.86)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.58, 0.62)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 20)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.33, 0.34)
	plane.material = mat
	ground.mesh = plane
	add_child(ground)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	if not _clips.is_empty():
		_clip_lineup(rng)
		return
	var x0 := -SPACING_M * (COLUMNS * 2 - 1) * 0.5
	for i in range(COLUMNS):
		var outfit := CharacterProfile.random(rng)
		for body in [0, 1]:
			var p := outfit.duplicate()
			p["body"] = body
			var rig := CharacterRig.new()
			rig.profile = CharacterProfile.normalise(p)
			rig.position = Vector3(x0 + (i * 2 + body) * SPACING_M + i * 0.35, 0.0, 0.0)
			rig.rotation.y = PI  # face the camera (bodies face -Z)
			add_child(rig)
	var cam := Camera3D.new()
	add_child(cam)
	if _angle == "side":
		cam.position = Vector3(-6.5, 1.6, 0.8)
		cam.look_at(Vector3(0, 1.0, 0.8))
	else:
		cam.position = Vector3(0.0, 1.3, 7.6)
		cam.look_at(Vector3(0, 0.9, 0.0))
	cam.fov = 50.0
	cam.current = true


## One person per clip, in rows of COLUMNS * 2, each posed at `_clip_t` of its clip.
func _clip_lineup(rng: RandomNumberGenerator) -> void:
	var per_row := COLUMNS * 2
	var rows := ceili(_clips.size() / float(per_row))
	var across := mini(_clips.size(), per_row)
	var x0 := -SPACING_M * 1.2 * (across - 1) * 0.5
	for i in range(_clips.size()):
		var name: String = _clips[i]
		var rig := CharacterRig.new()
		rig.profile = CharacterProfile.random(rng)
		rig.position = Vector3(x0 + (i % per_row) * SPACING_M * 1.2, 0.0, -(i / per_row) * 2.2)
		rig.rotation.y = PI
		add_child(rig)
		rig.play_clip(name, "full", 0.0)
		rig.step_clips(CharacterClips.length(name) * _clip_t)
		rig.repose()
		var label := Label3D.new()
		label.text = name.replace("_Loop", "")
		label.font_size = 28
		label.pixel_size = 0.004
		label.position = rig.position + Vector3(0, 2.0, 0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color.BLACK
		add_child(label)
	var cam := Camera3D.new()
	add_child(cam)
	var back := 1.6 + across * 0.55 + rows * 1.2
	if _angle == "side":
		cam.position = Vector3(-back * 0.8, 1.5 + rows * 0.4, back * 0.6)
	else:
		cam.position = Vector3(0.0, 1.5 + rows * 0.5, back)
	cam.look_at(Vector3(0, 0.8, -(rows - 1) * 1.1))
	cam.fov = 55.0
	cam.current = true


func _process(_delta: float) -> void:
	_frames += 1
	if _screenshot != "" and _frames == 8:
		await RenderingServer.frame_post_draw
		var err := get_viewport().get_texture().get_image().save_png(_screenshot)
		print("screenshot: %s (%s)" % [_screenshot, error_string(err)])
		get_tree().quit()
