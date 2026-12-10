class_name PlayerSight
extends RefCounted
## Whether any player can see a point (update-gang-backup 1.2), so the world can bring people in
## and clear bodies away where nobody is looking. The local player sees what their camera sees:
## inside its frustum, within `far_m`, with nothing solid between (a ray on the world layer). A
## remote player (co-op) has no camera here, so they count as seeing anything within `far_m` with
## a clear line from their eyes: the cautious answer.

const EYE_M := 1.6
const HEAD_M := 1.0  # the point checked on a person: about chest height
const NEAR_HIT_M := 1.0  # a ray stopped this close to the point reached it (a kerb, the body itself)


static func sees(space: PhysicsDirectSpaceState3D, point: Vector3, camera: Camera3D, remote: Array, far_m: float) -> bool:
	var at := point + Vector3.UP * HEAD_M
	if camera != null and is_instance_valid(camera) and camera.is_inside_tree():
		var from := camera.global_position
		if from.distance_to(at) <= far_m and camera.is_position_in_frustum(at) and _clear(space, from, at):
			return true
	for v in remote:
		if not (v is Node3D) or not is_instance_valid(v) or not (v as Node3D).is_inside_tree():
			continue
		var eye := (v as Node3D).global_position + Vector3.UP * EYE_M
		if eye.distance_to(at) <= far_m and _clear(space, eye, at):
			return true
	return false


## Where the other players are: the scene sets this to read its live co-op replicas
## (`PlayerSync.remotes`, which `Players` doesn't hold); unset, there are none.
static var remote_source: Callable = Callable()


## The players other than the local one (co-op guests on the host, the host on a guest), each at
## what they control: their car while driving, else their body. Peers who left are gone from the
## source.
static func remote_players() -> Array:
	var out: Array = []
	if not remote_source.is_valid():
		return out
	for r: Variant in remote_source.call():
		if not (r is Node) or not is_instance_valid(r):
			continue
		var at: Variant = (r as Node).call("controlled_body") if (r as Node).has_method("controlled_body") else r
		if at is Node3D and is_instance_valid(at) and (at as Node3D).is_inside_tree():
			out.append(at)
	return out


static func _clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	if space == null:
		return true
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(to) <= NEAR_HIT_M
