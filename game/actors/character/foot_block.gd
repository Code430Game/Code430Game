class_name FootBlock
extends RefCounted
## Keeps a scripted walker (a police officer or gang member on foot) out of walls and vehicles
## (fix-foot-through-walls). Their movement is set by script rather than physics, so without
## this they walked straight through buildings and cars and could then fire out from inside.
##
## A step is probed with a ray at waist height on the world layer. A wall or vehicle ahead
## turns the step into a slide along it; a corner where the slide is blocked too stops it.
## Kerbs, steps and ramps are below waist height or face upward, so they never block.
## A walker inside a solid box may walk out of it; inside a building (a two-sided mesh) its walls
## block both ways, since a ray cannot tell their inside from their outside. Walkers start at a
## car door or on a path, never inside one.

const WAIST_M := 0.9
const WALKABLE_NORMAL_Y := 0.7  # a surface facing this far up is ground, not a wall
const SLIDES := 2


## `step` (horizontal) from feet at `at`, shortened or turned so a body of `radius` stays at
## least that far from anything solid ahead. `exclude` holds RIDs the walker may pass (the
## player it is closing on).
static func clip(space: PhysicsDirectSpaceState3D, at: Vector3, step: Vector3, radius: float, exclude: Array[RID] = [], slides: int = SLIDES) -> Vector3:
	step.y = 0.0
	var length := step.length()
	if space == null or length < 0.0001:
		return Vector3.ZERO if space != null else step
	var dir := step / length
	var from := at + Vector3.UP * WAIST_M
	# The centre line and both edges of the body: a short step at an angle reaches a wall
	# with the body's side before its centre line does.
	var side := Vector3(-dir.z, 0.0, dir.x) * radius
	var best_room := INF
	var best_normal := Vector3.ZERO
	for offset: Vector3 in [Vector3.ZERO, side, -side]:
		var start := from + offset
		var q := PhysicsRayQueryParameters3D.create(start, start + dir * (length + radius), 1)
		q.exclude = exclude
		q.hit_from_inside = true
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit["normal"]
		if normal.y >= WALKABLE_NORMAL_Y:
			continue
		normal.y = 0.0
		if normal.is_zero_approx():
			continue  # started inside a solid (spawned there): let them walk out
		normal = normal.normalized()
		# How far the centre may go along `dir` and stay `radius` clear of the wall's plane.
		var gap := (from - (hit["position"] as Vector3)).dot(normal)
		var closing := -dir.dot(normal)
		if closing <= 0.0001:
			continue  # moving along or away from it
		var room := maxf(0.0, gap - radius) / closing
		if room < best_room:
			best_room = room
			best_normal = normal
	if best_room >= length:
		return step
	# Up to the wall, then what is left of the step turned along it.
	var into := dir * best_room
	var rest := step - into
	var along := rest - best_normal * rest.dot(best_normal)
	if slides <= 0 or along.length() < 0.0001:
		return into
	return into + clip(space, at + into, along, radius, exclude, slides - 1)
