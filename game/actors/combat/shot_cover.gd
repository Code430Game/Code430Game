class_name ShotCover
extends RefCounted
## Cover that stops shots (add-hit-locations-and-cover 2.1-2.2). An NPC's shot is rolled as a hit
## or a miss (ShotOdds); a hit picks a place on the body (HitLocation), and then travels from the
## muzzle to that place: anything solid in the way takes the shot instead (its mark, a car's
## damage) and the person is not hurt. The target's own car is glass above its window line, so a
## driver is covered below the waist and can still be hit in the head and shoulders.

const REACHED_M := 0.15  # a ray stopping this close to the point reached the body
const MAX_PASSES := 4


## What stops a shot from `from` to `to`, as an intersect_ray result; {} when it reaches the body.
## `own_car` is the target's car (its glass above `belt_y`, in the car's frame, lets shots
## through); `exclude` the shooter's and target's own bodies.
static func blocker(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, exclude: Array[RID], own_car: Node3D = null, belt_y: float = INF) -> Dictionary:
	if space == null:
		return {}
	var skip: Array[RID] = exclude.duplicate()
	for i in range(MAX_PASSES):
		var q := PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty() or (hit["position"] as Vector3).distance_to(to) <= REACHED_M:
			return {}
		var col: Object = hit["collider"]
		if own_car != null and is_instance_valid(own_car) and col == own_car and own_car.to_local(hit["position"]).y > belt_y:
			skip.append((own_car as CollisionObject3D).get_rid())  # through the glass
			continue
		return hit
	return {}


## The window line of a car in its own frame: the driver's door's belt (CarDoors), else a little
## over half its height.
static func belt_of(car: Node3D) -> float:
	if car != null and car.has_method("door"):
		var d: CarDoor = car.call("door", -1.0)
		if d != null:
			return float(d.box["belt"])
	return 0.75


## What a stopped shot leaves: its tracer to where it stopped, the impact's mark there and, on a
## car, the car's damage.
static func take(hit: Dictionary, impact: Dictionary, impact_kind: String, from: Vector3, effects: CombatEffects) -> void:
	var at: Vector3 = hit["position"]
	if effects != null and effects.is_inside_tree():
		effects.tracer(from, at, impact_kind)
		effects.mark(str(impact.get("decal", "")), at, hit.get("normal", Vector3.UP), 0)
	var col: Object = hit.get("collider")
	if col is VehicleBody3D and "damage" in col:
		var dmg: VehicleDamage = col.get("damage")
		if dmg != null:
			dmg.take(float(impact.get("vehicle_damage", 0.0)), (col as Node3D).to_local(at))
