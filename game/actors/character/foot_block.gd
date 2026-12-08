class_name FootBlock
extends RefCounted
## Keeps a scripted walker (a police officer or gang member on foot) out of walls and vehicles
## (fix-foot-through-walls). Their movement is set by script rather than physics, so without
## this they walked straight through buildings and cars and could then fire out from inside.
##
## A step is probed with a ray at waist height on the world layer. A wall or vehicle ahead
## turns the step into a slide along it; a corner where the slide is blocked too stops it.
## Kerbs, steps and ramps are below waist height or face upward, so they never block.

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
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (length + radius), 1)
	q.exclude = exclude
	q.hit_from_inside = true
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return step
	var normal: Vector3 = hit["normal"]
	if normal.y >= WALKABLE_NORMAL_Y:
		return step
	normal.y = 0.0
	if normal.is_zero_approx():
		return step  # started inside something (spawned there): let them walk out
	normal = normal.normalized()
	# Up to the wall, then what is left of the step turned along it.
	# How far the body may go along `dir` and stay `radius` clear of the wall's plane.
	var gap := (from - (hit["position"] as Vector3)).dot(normal)
	var closing := -dir.dot(normal)
	var room := length if closing <= 0.0001 else maxf(0.0, gap - radius) / closing
	var into := dir * minf(room, length)
	var rest := step - into
	var along := rest - normal * rest.dot(normal)
	if slides <= 0 or along.length() < 0.0001:
		return into
	return into + clip(space, at + into, along, radius, exclude, slides - 1)
