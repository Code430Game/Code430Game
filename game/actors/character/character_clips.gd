class_name CharacterClips
extends RefCounted
## Baked animation clips (add-character-animations): library clips retargeted onto the 11 bones
## offline by tools/anim_kit into res://assets/people/clips.json. Per clip, per bone, one local
## rotation a frame (the rig's rests are identity, so they drop in where the walk's go), and how
## high the lowest foot is (0 planted) for a body whose hips stand REF_HIPS_M high: the rig sets
## the hips so its own lowest foot lands there, whatever its legs' proportions.

const PATH := "res://assets/people/clips.json"
const REF_HIPS_M := 0.88

static var _fps: float = 30.0
static var _loaded := false  # tried once, whether or not it worked: a bad file is reported once
static var _clips: Dictionary = {}  # name -> {"loop", "length", "frames", "feet": PackedFloat32Array, "rot": {bone: Array[Quaternion]}}


## Loads the clips (once). Call it under a loading screen so the first clip played does not
## parse the file mid-game.
static func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary:
		push_error("CharacterClips: %s did not parse" % PATH)
		return
	_fps = float(parsed.get("fps", 30.0))
	for name: String in parsed["clips"]:
		var c: Dictionary = parsed["clips"][name]
		var rot := {}
		for bone: String in c["rotations"]:
			var keys: Array[Quaternion] = []
			for k: Array in c["rotations"][bone]:
				keys.append(Quaternion(k[0], k[1], k[2], k[3]))
			rot[bone] = keys
		_clips[name] = {
			"loop": bool(c["loop"]),
			"length": float(c["length_s"]),
			"frames": (c["feet_y"] as Array).size(),
			"feet": PackedFloat32Array(c["feet_y"]),
			"rot": rot,
		}


static func has(name: String) -> bool:
	load_all()
	return _clips.has(name)


static func names() -> Array:
	load_all()
	return _clips.keys()


static func length(name: String) -> float:
	load_all()
	return float(_clips[name]["length"]) if _clips.has(name) else 0.0


static func loops(name: String) -> bool:
	load_all()
	return _clips.has(name) and bool(_clips[name]["loop"])


## Fills `out` (bone -> Quaternion) with clip `name` at `t` seconds (wrapping a loop, holding a
## one-shot's last frame) and returns the lowest foot's height at REF_HIPS_M.
static func sample(name: String, t: float, out: Dictionary) -> float:
	load_all()
	var c: Dictionary = _clips[name]
	var frames: int = c["frames"]
	var f := maxf(t, 0.0) * _fps
	var i0: int
	var i1: int
	if c["loop"]:
		f = fmod(f, float(frames))
		i0 = int(f) % frames
		i1 = (i0 + 1) % frames
	else:
		f = minf(f, float(frames - 1))
		i0 = int(f)
		i1 = mini(i0 + 1, frames - 1)
	var u := f - floorf(f)
	var rot: Dictionary = c["rot"]
	for bone: String in rot:
		var keys: Array[Quaternion] = rot[bone]
		out[bone] = keys[i0].slerp(keys[i1], u)
	var feet: PackedFloat32Array = c["feet"]
	return lerpf(feet[i0], feet[i1], u)
