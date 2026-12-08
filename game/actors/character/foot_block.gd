class_name FootBlock
extends RefCounted
## Keeps a scripted walker (a police officer or gang member on foot) out of walls and vehicles
## (fix-foot-through-walls). Their movement is set by script rather than physics, so without
## this they walked straight through buildings and cars and could then fire out from inside.
##
## A step is probed with a ray at waist height on the world layer. A wall or vehicle ahead
## turns the step into a slide along it; a corner where the slide is blocked too stops it.
## Kerbs, steps and ramps are below waist height or face upward, so they never block.
## `steer` adds wall following on top: a walker who stalls against a wall (the point of a long
## wall nearest their goal, where sliding either way leads away from it) picks a side and keeps
## to the wall until the straight way to the goal is open, then heads for it again.
## A walker inside a solid box may walk out of it; inside a building (a two-sided mesh) its walls
## block both ways, since a ray cannot tell their inside from their outside. Walkers start at a
## car door or on a path, never inside one.

const WAIST_M := 0.9
const WALKABLE_NORMAL_Y := 0.7  # a surface facing this far up is ground, not a wall
const SLIDES := 2
const STALL := 0.25  # a step that gains less than this share toward the goal has stalled
const FOLLOW_MIN_S := 0.3  # follow at least this long before trying the straight way again
const FOLLOW_MAX_S := 8.0  # then turn back and try the other way


## Per-walker wall-following state for `steer`.
class Follow:
	extends RefCounted
	var side: int = 0  # 0: heading straight for the goal; +1 or -1: along a wall, which way
	var normal := Vector3.ZERO  # the wall being followed (horizontal, facing the walker)
	var time_s: float = 0.0
	var beside: bool = false  # the wall was felt beside the walker since the last turn
	var prefer: int = 1  # the way to go when neither is closer (set per walker, so a crowd splits)


## `step` (horizontal) from feet at `at`, shortened or turned so a body of `radius` stays at
## least that far from anything solid ahead. `exclude` holds RIDs the walker may pass (the
## player it is closing on).
static func clip(space: PhysicsDirectSpaceState3D, at: Vector3, step: Vector3, radius: float, exclude: Array[RID] = [], slides: int = SLIDES, hit_out: Array = []) -> Vector3:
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
		if offset != Vector3.ZERO and not _clear(space, from, start, exclude):
			continue  # this edge is already against a wall (rounding a corner): its probe would start inside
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
	if hit_out.is_empty():
		hit_out.append(best_normal)
	# Up to the wall, then what is left of the step turned along it.
	var into := dir * best_room
	var rest := step - into
	var along := rest - best_normal * rest.dot(best_normal)
	if slides <= 0 or along.length() < 0.0001:
		return into
	return into + clip(space, at + into, along, radius, exclude, slides - 1, hit_out)


static func _clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude: Array[RID]) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	q.exclude = exclude
	return space.intersect_ray(q).is_empty()


## `step` toward a goal, clipped like `clip`, and following a wall the walker has stalled
## against (see the class notes). `follow` is the walker's own state; `delta` the frame time.
static func steer(space: PhysicsDirectSpaceState3D, at: Vector3, step: Vector3, radius: float, exclude: Array[RID], follow: Follow, delta: float) -> Vector3:
	step.y = 0.0
	var length := step.length()
	if space == null or follow == null or length < 0.0001:
		return clip(space, at, step, radius, exclude)
	var want := step / length
	var hit: Array = []
	var direct := clip(space, at, step, radius, exclude, SLIDES, hit)
	if follow.side == 0:
		if hit.is_empty() or direct.dot(want) >= length * STALL:
			return direct
		# Stalled: follow the wall, the way that is closer to the goal, else the walker's own way.
		var n: Vector3 = hit[0]
		var toward := _along(n, 1).dot(want)
		follow.side = (1 if toward > 0.0 else -1) if absf(toward) > 0.1 else follow.prefer
		follow.normal = n
		follow.time_s = 0.0
		follow.beside = false
	else:
		follow.time_s += delta
		if hit.is_empty() and follow.time_s >= FOLLOW_MIN_S:
			follow.side = 0  # the straight way is open again
			return direct
		if follow.time_s >= FOLLOW_MAX_S:
			follow.side = -follow.side  # this way goes on and on: try the other
			follow.time_s = 0.0
	var t := _along(follow.normal, follow.side)
	# Past the wall's end with the whole body (its trailing edge clear of it): round the corner
	# and follow the end face, which faces the way the walker was going.
	var waist := at + Vector3.UP * WAIST_M
	var trailing := waist - t * (radius + 0.1)
	if not _clear(space, trailing, trailing - follow.normal * (radius + 0.6), exclude):
		follow.beside = true
	elif follow.beside:
		follow.normal = t
		follow.beside = false  # not again until the end face is beside them
		t = _along(follow.normal, follow.side)
	var ahead: Array = []
	var moved := clip(space, at, t * length, radius, exclude, SLIDES, ahead)
	if not ahead.is_empty() and moved.length() < length * 0.5:
		follow.normal = ahead[0]  # an inside corner: follow the wall ahead from here
	if moved.length() < length * 0.05 and ahead.is_empty():
		follow.side = -follow.side
		follow.time_s = 0.0
	return moved


## Along a wall facing `n`, the way `side` picks (+1 turns left of the wall's face).
static func _along(n: Vector3, side: int) -> Vector3:
	return Vector3(-n.z, 0.0, n.x) * float(side)
