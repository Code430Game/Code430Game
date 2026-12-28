class_name CarMove
extends RefCounted
## Plays a CarMoves timeline on a body and its rig (add-car-doors-and-pull-outs 2.1): blends the
## pose between keys (the rig's bone override) and moves the body between the keys' places in the
## car's frame, firing the keys' events (open_door, close_door) once each as it passes them.
## `step(delta)` returns false once the move is over; `cancel()` calls it off while that is still
## allowed (a pull-out before the hands are on the driver).

signal event(name: String)

var kind: String
var body: Node3D
var rig: CharacterRig
var car: Node3D
var facing: Node3D  # what turns to face the move's way (the body itself unless set: a player turns its mesh, not its camera)
var t: float = 0.0
var done: bool = false
var cancelled: bool = false
var _keys: Array = []
var _places: Dictionary = {}
var _fired: Dictionary = {}


## `facing_node` is given here, not set after: the first frame is applied at once, and without it
## that frame turned the mover itself to the car's basis (on a slope, a tilted player and camera).
## That first frame fires no events: nothing is connected yet, and the get-out move's open_door
## (at 0) was lost, so the door stayed shut as the body passed through it. The first `step`
## fires them.
func _init(move_kind: String, mover: Node3D, mover_rig: CharacterRig, in_car: Node3D, door_box: Dictionary, seat: Vector3, hips_m: float, facing_node: Node3D = null) -> void:
	kind = move_kind
	body = mover
	facing = facing_node
	rig = mover_rig
	car = in_car
	_keys = CarMoves.timeline(kind)
	_places = CarMoves.places(door_box, seat, hips_m)
	_apply(false)


func duration() -> float:
	return CarMoves.duration(kind)


## Moves on by `delta`; false once the move is over (or was cancelled).
func step(delta: float) -> bool:
	if done:
		return false
	t = minf(t + delta, duration())
	_apply()
	if t >= duration():
		done = true
	return not done


## Calls the move off if it is still early enough; true when it was.
func cancel() -> bool:
	if done or t >= CarMoves.cancel_until(kind):
		return false
	cancelled = true
	done = true
	return true


## The body's place now, in the car's frame: {at, yaw}.
func place_now() -> Dictionary:
	var pair := _segment()
	var a: Dictionary = _places[pair[0]["place"]]
	var b: Dictionary = _places[pair[1]["place"]]
	var f: float = pair[2]
	return {"at": (a["at"] as Vector3).lerp(b["at"], f), "yaw": lerp_angle(float(a["yaw"]), float(b["yaw"]), f)}


## The pose now: the two keys' poses blended bone by bone.
func pose_now() -> Dictionary:
	var pair := _segment()
	var a: Dictionary = pair[0]["pose"]
	var b: Dictionary = pair[1]["pose"]
	var f: float = pair[2]
	var out := {}
	for bone: String in _bones(a, b):
		var qa: Quaternion = a.get(bone, Quaternion.IDENTITY)
		var qb: Quaternion = b.get(bone, Quaternion.IDENTITY)
		out[bone] = qa.slerp(qb, f)
	return out


## The keys either side of `t` and how far between them (eased): [key, key, f].
func _segment() -> Array:
	if _keys.size() == 1 or t <= 0.0:
		return [_keys[0], _keys[0], 0.0]
	for i in range(1, _keys.size()):
		var b: Dictionary = _keys[i]
		if t <= float(b["at"]):
			var a: Dictionary = _keys[i - 1]
			var span := maxf(float(b["at"]) - float(a["at"]), 0.0001)
			return [a, b, smoothstep(0.0, 1.0, (t - float(a["at"])) / span)]
	return [_keys[-1], _keys[-1], 0.0]


func _bones(a: Dictionary, b: Dictionary) -> Array:
	var names: Array = a.keys()
	for k: String in b.keys():
		if not names.has(k):
			names.append(k)
	return names


func _apply(fire_events: bool = true) -> void:
	for key: Dictionary in _keys:
		if fire_events and float(key["at"]) <= t:
			for name: String in key.get("events", []):
				var id := "%s@%s" % [name, key["at"]]
				if not _fired.has(id):
					_fired[id] = true
					event.emit(name)
	if rig != null:
		rig.bone_override = pose_now()
		rig.override_weight = 1.0 if not rig.bone_override.is_empty() else 0.0
		rig.leg_weight = 0.0
		rig.repose()
	if body != null and car != null and body.is_inside_tree() and car.is_inside_tree():
		var p := place_now()
		body.global_position = car.to_global(p["at"])
		var turn := facing if facing != null and is_instance_valid(facing) else body
		turn.global_basis = car.global_basis * Basis(Vector3.UP, float(p["yaw"]))
