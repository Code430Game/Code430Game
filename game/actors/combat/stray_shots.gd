class_name StrayShots
extends RefCounted
## Stray shots (update-firefight-cover 3.2): a police or gang shot that misses the player carries
## on along its line to the weapon's range and hits the first thing there: a walker is knocked
## down (an ambulance answers the `downed` signal) or painted in a non-lethal tone, a car takes
## the impact's vehicle damage (any car stops it), a member of the other side is hit and turns on the shooter, and
## a wall takes a mark. People are found through the world occupancy grid, since most walkers
## have no physics body; walls through a physics ray on the world layer.

enum Side { POLICE, GANG }

## How wide a stray's path is when looking for people and cars beside it.
const PATH_RADIUS_M := 0.25
## A stray carries this far past the shooter when the weapon gives no range.
const DEFAULT_RANGE_M := 45.0
## Walkers this close to where a stray lands run from it.
const FLEE_M := 18.0

var grid: WorldOccupancy
var peds: PedestrianManager
var police: PoliceManager
var factions: FactionManager
var traffic: TrafficManager
var effects: CombatEffects
var weapons: WeaponSet  # the impact table (decals, vehicle damage, lethal push)

## What the last stray hit: "pedestrian", "vehicle", "officer", "member", "wall" or "" (tests, logs).
var last_hit: String = ""
## What the last stray showed where it struck a car: "damage" (the car took it) or "spark"
## (a car with no damage model; a decal would hang in the air once the car drove on).
var last_effect: String = ""


## Fires a stray from `from` through `through` (a point the shot passed beside the player) for
## `shooter` on `side`, with tone-resolved weapon `w`. Returns where it ended.
func fire(shooter: Node3D, side: int, w: Dictionary, from: Vector3, through: Vector3, exclude: Array[RID] = []) -> Vector3:
	last_hit = ""
	last_effect = ""
	var dir := through - from
	if dir.length() < 0.01:
		return from
	dir = dir.normalized()
	var reach := float(w.get("range_m", DEFAULT_RANGE_M))
	var end := from + dir * reach
	# The wall, if any, caps how far it goes.
	var wall: Dictionary = {}
	if shooter != null and shooter.is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(from, end, 1)
		q.exclude = exclude
		wall = shooter.get_world_3d().direct_space_state.intersect_ray(q)
		if not wall.is_empty():
			end = wall["position"]
	var hit := _first_along(shooter, side, from, end)
	var kind := str(w.get("impact", "bullet"))
	var imp: Dictionary = weapons.impact(kind) if weapons != null else {}
	if not hit.is_empty():
		end = hit["at"]
		_apply(hit, shooter, side, w, imp, from, end)
	elif not wall.is_empty():
		last_hit = "wall"
		if effects != null and effects.is_inside_tree():
			effects.mark(str(imp.get("decal", "")), wall["position"], wall["normal"], 0)
	if effects != null and effects.is_inside_tree():
		effects.tracer(from, end)
	return end


## The nearest person or car along the path that isn't the shooter, their own side, or a player:
## walkers from the pedestrian manager and cars from the traffic manager (the grid holds only
## those near a player or knocked loose), officers, gang members and their cars from the grid.
func _first_along(shooter: Node3D, side: int, from: Vector3, end: Vector3) -> Dictionary:
	var p0 := Vector2(from.x, from.z)
	var p1 := Vector2(end.x, end.z)
	var best := {}
	var best_t := INF
	if peds != null:
		var r := PATH_RADIUS_M + (grid.person_radius_m if grid != null else 0.5)
		var top := grid.person_height_m if grid != null else 1.8
		for a in peds.agents:
			if a.state != Pedestrian.State.WALKING:
				continue
			var c := a.position()
			var t := WorldOccupancy.segment_circle_t(p0, p1, Vector2(c.x, c.z), r)
			if t >= 0.0 and t < best_t and _at_height(from.lerp(end, t).y, c.y, c.y + top):
				best_t = t
				best = {"kind": WorldOccupancy.Kind.PEDESTRIAN, "source": a, "at": from.lerp(end, t)}
	if traffic != null:
		for a in traffic.agents:
			var tr: Transform3D = a.body.global_transform if a.body != null and a.body.is_inside_tree() else a.transform
			var c := tr.origin
			var right := Vector2(tr.basis.x.x, tr.basis.x.z).normalized()
			var fwd := Vector2(tr.basis.z.x, tr.basis.z.z).normalized()
			var t := WorldOccupancy.segment_box_t(p0, p1, Vector2(c.x, c.z), right, fwd, Vector2(a.width_m, a.length_m) * 0.5, PATH_RADIUS_M)
			if t >= 0.0 and t < best_t and _at_height(from.lerp(end, t).y, c.y, c.y + a.height_m):
				best_t = t
				best = {"kind": WorldOccupancy.Kind.TRAFFIC, "source": a.body if a.body != null else a, "at": from.lerp(end, t)}
	if grid != null:
		# The player's car left standing and knocked-loose traffic are only in the grid.
		var kinds := WorldOccupancy.Kind.EMERGENCY | WorldOccupancy.Kind.PLAYER_CAR | WorldOccupancy.Kind.TRAFFIC_LOOSE
		kinds |= WorldOccupancy.Kind.GANG | WorldOccupancy.Kind.GANG_CAR if side == Side.POLICE else WorldOccupancy.Kind.OFFICER | WorldOccupancy.Kind.POLICE_CAR
		for hit in grid.query_segment_hits(from, end, PATH_RADIUS_M, kinds):
			if hit.x >= best_t:
				break  # sorted: nothing after this is nearer
			var f := grid.entry(int(hit.y))
			if f.source == shooter or f.source == null:
				continue
			var at := from.lerp(end, hit.x)
			if not _at_height(at.y, f.height.x, f.height.y):
				continue  # over their head or under the car
			best = {"kind": f.kind, "source": f.source, "at": at}
			break
	return best


static func _at_height(y: float, bottom: float, top: float) -> bool:
	return y >= bottom - 0.2 and y <= top + 0.2


func _apply(hit: Dictionary, shooter: Node3D, side: int, w: Dictionary, imp: Dictionary, from: Vector3, at: Vector3) -> void:
	var kind: int = hit["kind"]
	var source: Object = hit["source"]
	var lethal := bool(w.get("lethal", false)) and ContentMode.flag("lethal_weapons")
	if kind == WorldOccupancy.Kind.PEDESTRIAN and source is Pedestrian and peds != null:
		var a: Pedestrian = source
		if a.state != Pedestrian.State.WALKING:
			return
		last_hit = "pedestrian"
		if lethal:
			var push := at - from
			push.y = 0.0
			push = push.normalized() * float(imp.get("lethal_push", 400.0)) + Vector3.UP * 60.0
			peds.knock_down(a, push, at)
		else:
			peds.paint(a, 0, from)
		peds.flee(at, FLEE_M)
		return
	if kind == WorldOccupancy.Kind.OFFICER and police != null and source is Node3D:
		last_hit = "officer"
		police.hit_officer(source as Node3D, w, at, from)
		if shooter is GangMember:
			police.engage_gang(shooter as GangMember)  # crossfire: the police turn on the shooter
		return
	if kind == WorldOccupancy.Kind.GANG and factions != null and source is GangMember:
		last_hit = "member"
		factions.hit_member(source as GangMember, w, at, from)
		return
	# Any car stops the shot; one that carries damage (a drivable car) takes it. Traffic has no
	# damage model, with a body or without one, so it sparks where it was struck: a decal would
	# stay hanging in the air once the car drove on.
	last_hit = "vehicle"
	var dmg: VehicleDamage = (source as Object).get("damage") if source is Node3D and "damage" in source else null
	if dmg != null:
		last_effect = "damage"
		dmg.take(float(imp.get("vehicle_damage", 0.0)), (source as Node3D).to_local(at))
	else:
		last_effect = "spark"
		if effects != null and effects.is_inside_tree():
			effects.flash(at, Color(1.0, 0.8, 0.45))
