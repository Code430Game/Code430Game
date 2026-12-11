class_name ShotOdds
extends RefCounted
## Firefights reward cover (update-firefight-cover): a shot at the player needs a clear line of
## fire, and hits with a chance that falls with distance and with the player's speed across the
## shooter's view. Shared by the police and the gangs. Tunables are `shots` in combat_config.json.

const CONFIG_PATH := "res://actors/combat/combat_config.json"
## How close another member of the shooter's side may stand to the line before they hold fire.
const FRIEND_CLEAR_M := 0.8

static var _config: Dictionary = {}


## Tests: replace the tunables (`{}` restores the file's).
static func set_config(c: Dictionary) -> void:
	_config = c


## Tests: every shot hits.
const ALWAYS_HIT := {"near": [0.0, 1.0], "far": [1000.0, 1.0], "min": 1.0, "unsettled": 1.0}


static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		_config = (parsed as Dictionary).get("shots", {}) if parsed is Dictionary else {}
	return _config


## The chance a shot from `distance` metres hits: from `near` (distance, chance) to `far`, scaled
## from `unsettled` up to 1 by how settled the shooter's aim is (0 to 1), and by their skill.
static func hit_chance(distance: float, settled: float = 1.0, skill: float = 1.0, cfg: Dictionary = {}) -> float:
	var c := cfg if not cfg.is_empty() else config()
	var near: Array = c.get("near", [7.0, 0.7])
	var far: Array = c.get("far", [24.0, 0.25])
	var t := clampf(inverse_lerp(float(near[0]), float(far[0]), distance), 0.0, 1.0)
	var p := lerpf(float(near[1]), float(far[1]), t)
	p *= lerpf(float(c.get("unsettled", 0.4)), 1.0, clampf(settled, 0.0, 1.0)) * skill
	return clampf(p, float(c.get("min", 0.05)), 1.0)


## A shooter's skill from the config's `skill` table ("officer", "member", "leader").
static func skill_of(kind: String) -> float:
	return float((config().get("skill", {}) as Dictionary).get(kind, 1.0))


## How settled `shooter`'s aim is at `now` (update-firefight-cover 3.3): the line has held since
## `line_since` (seconds on the same clock; it starts at the first shot with a line and resets
## when a shot finds none), it takes `settle_s` divided by `skill` to settle fully, and the
## target crossing the view at `crossing_mps` sets it back by `crossing_setback_per_mps` each.
static func settled(shooter: Object, now: float, has_line: bool, crossing_mps: float, skill: float = 1.0) -> float:
	if not has_line:
		shooter.set_meta(&"line_since", -1.0)
		return 0.0
	var since := float(shooter.get_meta(&"line_since", -1.0))
	if since < 0.0:
		shooter.set_meta(&"line_since", now)
		since = now
	var c := config()
	var held := minf((now - since) * skill / maxf(0.01, float(c.get("settle_s", 1.5))), 1.0)
	return maxf(held - absf(crossing_mps) * float(c.get("crossing_setback_per_mps", 0.12)), 0.0)


## How fast `target` moves across the line from `from`: its velocity with the part along the
## line removed (ground plane only). A driving player moves with their car.
static func crossing_speed(from: Vector3, target: Node3D) -> float:
	var v := target_velocity(target)
	var line := target.global_position - from
	line.y = 0.0
	v.y = 0.0
	if line.length() < 0.01:
		return v.length()
	var along := line.normalized()
	return (v - along * v.dot(along)).length()


static func target_velocity(target: Node3D) -> Vector3:
	if target is Player and (target as Player).is_driving() and (target as Player).vehicle != null:
		return (target as Player).vehicle.linear_velocity
	if target is CharacterBody3D:
		return (target as CharacterBody3D).velocity
	if target is RigidBody3D:
		return (target as RigidBody3D).linear_velocity
	return Vector3.ZERO


## True when nothing solid (the world layer) stands between `from` and `to`, and no node in
## `friends` other than `shooter` stands within FRIEND_CLEAR_M of the line.
static func line_clear(shooter: Node3D, from: Vector3, to: Vector3, friends: Array, exclude: Array[RID] = []) -> bool:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	for f: Variant in friends:
		if f == shooter or not is_instance_valid(f):
			continue
		var p := Vector2((f as Node3D).global_position.x, (f as Node3D).global_position.z)
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < FRIEND_CLEAR_M:
			return false
	if not shooter.is_inside_tree():
		return true
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = exclude
	q.hit_from_inside = true  # a muzzle inside a wall or a vehicle is not a clear line out
	return shooter.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Where a shooter aims at `target`: the chest of the body as it is now (crouched, standing or
## in a car's seat) for anyone who says where that is, else 1 m up. A fixed 1 m sent misses
## at a crouching player's head height, past a body that was lower.
static func aim_point(target: Node3D) -> Vector3:
	if target.has_method("hit_point"):
		return target.call("hit_point", HitLocation.TORSO)
	return target.global_position + Vector3.UP * 1.0


## Where a miss lands: beside the target, `0.6` to `1.6` m off the line, at chest height or
## into the ground.
static func miss_point(from: Vector3, target: Vector3, rng: RandomNumberGenerator) -> Vector3:
	var line := target - from
	line.y = 0.0
	var side := Vector3(-line.z, 0.0, line.x).normalized() if line.length() > 0.01 else Vector3.RIGHT
	var off := side * rng.randf_range(0.6, 1.6) * (1.0 if rng.randf() < 0.5 else -1.0)
	return target + off + Vector3.UP * rng.randf_range(-0.9, 0.6)


## Shows a miss by a weapon with `impact`: a streak past the target and a small flash where it
## lands.
static func show_miss(effects: CombatEffects, from: Vector3, at: Vector3, impact: String = "bullet") -> void:
	if effects == null or not effects.is_inside_tree():
		return
	effects.tracer(from, at, impact)
	effects.flash(at, Color(1.0, 0.8, 0.5))
