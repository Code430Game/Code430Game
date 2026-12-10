class_name PursuitApproach
extends RefCounted
## How a car chasing a player closes on them, by the tone (add-car-doors-and-pull-outs 4.4,
## update-gang-backup 1.5), shared by police cars and a gang's car. A player who is driving is
## rammed and boxed in in every tone. A player on foot: in a tone whose `outcomes.pursuit` is
## `stop_short` (clean, gritty) the car slows with the distance left and stops short of them,
## beside them, and its people get out; where it is `run_down` (dystopia) it keeps driving at them.


static func runs_down() -> bool:
	return ContentMode.outcome("pursuit", "stop_short") == "run_down"


## True when the car should stop short of its target rather than drive into them.
static func stops_short(target_driving: bool) -> bool:
	return not target_driving and not runs_down()


## Where to steer to stop beside a target on foot: `stop_m` short of them along the approach and
## `side_m` to the side, so the car pulls up next to them, not on them.
static func beside(from: Vector3, target: Vector3, stop_m: float, side_m: float) -> Vector3:
	var to := Vector3(target.x - from.x, 0.0, target.z - from.z)
	if to.length() <= stop_m:
		return target
	var dir := to.normalized()
	var right := Vector3(-dir.z, 0.0, dir.x)
	return target - dir * stop_m + right * side_m


## Speed limit (km/h) while stopping short: falls with the distance left to the stop, zero there.
static func stop_short_limit(distance: float, stop_m: float, top_kph: float) -> float:
	return clampf((distance - stop_m) * 3.0, 0.0, top_kph)


## Whether a target node is a player at the wheel.
static func is_driving(target: Node) -> bool:
	if target is VehicleBody3D:
		return true
	return target != null and target.has_method("is_driving") and bool(target.call("is_driving"))
