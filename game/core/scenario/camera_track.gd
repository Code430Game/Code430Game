class_name CameraTrack
extends RefCounted
## A scenario's camera (add-trailer-scenarios): keys in time order, each placing the camera at a
## world point (`pos`) or behind an actor (`follow` + `offset`, in the actor's heading frame), and
## aiming it at a point (`look`) or an actor (`look_at` + `look_offset`). Between two keys the
## camera eases from one to the next (`ease`: "smooth", the default, or "linear"). An `orbit`
## key circles an actor instead.

const DEFAULT_FOV := 60.0


## {pos, look, fov} at time `t`. `resolve` maps an actor name to its Node3D, or null.
static func sample(keys: Array, t: float, resolve: Callable) -> Dictionary:
	if keys.is_empty():
		return {}
	if keys.size() == 1 or t <= float(keys[0].get("t", 0.0)):
		return _key(keys[0], resolve, t)
	for i in range(keys.size() - 1):
		var a: Dictionary = keys[i]
		var b: Dictionary = keys[i + 1]
		var ta := float(a.get("t", 0.0))
		var tb := float(b.get("t", 0.0))
		if t < tb:
			var u := clampf((t - ta) / maxf(tb - ta, 0.0001), 0.0, 1.0)
			if str(b.get("ease", "smooth")) == "smooth":
				u = smoothstep(0.0, 1.0, u)
			var ka := _key(a, resolve, t)
			var kb := _key(b, resolve, t)
			return {
				"pos": (ka["pos"] as Vector3).lerp(kb["pos"], u),
				"look": (ka["look"] as Vector3).lerp(kb["look"], u),
				"fov": lerpf(float(ka["fov"]), float(kb["fov"]), u),
			}
	return _key(keys[keys.size() - 1], resolve, t)


## One key's camera, its actors resolved where they stand now.
static func _key(k: Dictionary, resolve: Callable, t: float = 0.0) -> Dictionary:
	var pos := Scenario.vec3(k.get("pos"))
	if k.has("orbit"):
		# Circles the actor: `radius` out, `height` up, at `start_deg` + `deg_per_s` x time
		# (0 degrees is due south of it, +z), looking at it unless the key says otherwise.
		var n: Node3D = resolve.call(str(k["orbit"]))
		if n != null:
			var a := deg_to_rad(float(k.get("start_deg", 0.0)) + float(k.get("deg_per_s", 10.0)) * t)
			var r := float(k.get("radius", 6.0))
			pos = n.global_position + Vector3(sin(a) * r, float(k.get("height", 2.0)), cos(a) * r)
			if not k.has("look") and not k.has("look_at"):
				k = k.duplicate()
				k["look_at"] = k["orbit"]
	if k.has("follow"):
		var n: Node3D = resolve.call(str(k["follow"]))
		if n != null:
			# A player on foot turns its body, not its root; vehicles and the stand-in turn their root.
			var heading: float = n.call("facing_yaw") if n.has_method("facing_yaw") else n.global_rotation.y
			var yaw := Basis(Vector3.UP, heading)
			pos = n.global_position + yaw * Scenario.vec3(k.get("offset"), Vector3(0.0, 3.0, 8.0))
	var look := Scenario.vec3(k.get("look"))
	if k.has("look_at"):
		var n: Node3D = resolve.call(str(k["look_at"]))
		if n != null:
			look = n.global_position + Scenario.vec3(k.get("look_offset"), Vector3(0.0, 1.0, 0.0))
	return {"pos": pos, "look": look, "fov": float(k.get("fov", DEFAULT_FOV))}


## Places `cam` from a sample; a look point on the camera itself leaves its aim alone.
static func apply(cam: Camera3D, s: Dictionary) -> void:
	if s.is_empty():
		return
	cam.global_position = s["pos"]
	var look: Vector3 = s["look"]
	var dir := look - cam.global_position
	if dir.length() > 0.01:
		var up := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		cam.look_at(look, up)
	cam.fov = float(s["fov"])
