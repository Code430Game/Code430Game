class_name StrayShots
extends RefCounted
## Stray shots (update-firefight-cover 3.2): a police or gang shot that misses the player carries
## on along its line to the weapon's range and hits the first thing there: a walker is knocked
## down (an ambulance answers the `downed` signal) or painted in a non-lethal tone, a car takes
## the impact's vehicle damage, a member of the other side is hit and turns on the shooter, and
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
var effects: CombatEffects
var weapons: WeaponSet  # the impact table (decals, vehicle damage, lethal push)

## What the last stray hit: "pedestrian", "vehicle", "officer", "member", "wall" or "" (tests, logs).
var last_hit: String = ""


## Fires a stray from `from` through `through` (a point the shot passed beside the player) for
## `shooter` on `side`, with tone-resolved weapon `w`. Returns where it ended.
func fire(shooter: Node3D, side: int, w: Dictionary, from: Vector3, through: Vector3, exclude: Array[RID] = []) -> Vector3:
	last_hit = ""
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
	var hit := _first_in_grid(shooter, side, from, end)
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


## The nearest person or car along the path that isn't the shooter, their own side, or a player.
func _first_in_grid(shooter: Node3D, side: int, from: Vector3, end: Vector3) -> Dictionary:
	if grid == null:
		return {}
	var kinds := WorldOccupancy.Kind.PEDESTRIAN | WorldOccupancy.Kind.TRAFFIC | WorldOccupancy.Kind.TRAFFIC_LOOSE \
		| WorldOccupancy.Kind.EMERGENCY
	kinds |= WorldOccupancy.Kind.GANG | WorldOccupancy.Kind.GANG_CAR if side == Side.POLICE else WorldOccupancy.Kind.OFFICER | WorldOccupancy.Kind.POLICE_CAR
	var p0 := Vector2(from.x, from.z)
	var p1 := Vector2(end.x, end.z)
	for index in grid.query_segment(from, end, PATH_RADIUS_M, kinds):
		var f := grid.entry(index)
		if f.source == shooter or f.source == null:
			continue
		var near := Geometry2D.get_closest_point_to_segment(Vector2(f.centre.x, f.centre.z), p0, p1)
		var t := 0.0 if p0.distance_to(p1) < 0.001 else p0.distance_to(near) / p0.distance_to(p1)
		var at := from.lerp(end, t)
		if at.y < f.height.x - 0.2 or at.y > f.height.y + 0.2:
			continue  # over their head or under the car
		return {"kind": f.kind, "source": f.source, "at": at}
	return {}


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
	if source is VehicleBody3D and "damage" in source:
		var dmg: VehicleDamage = (source as Object).get("damage")
		if dmg != null:
			last_hit = "vehicle"
			dmg.take(float(imp.get("vehicle_damage", 0.0)), (source as Node3D).to_local(at))
