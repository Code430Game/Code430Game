class_name FootGround
extends RefCounted
## Caches a surface height between staggered ground probes for a foot pursuer.

const WORLD_MASK := 1
const MAX_HITS := 4  # skip up to three bodies that share the world layer

var height: float = NAN
var _ticks_left: int


func _init(phase: int) -> void:
	_ticks_left = phase


## Advances the probe cadence. Give each pursuer a different initial phase.
func sample_due(interval: int) -> bool:
	_ticks_left -= 1
	if _ticks_left >= 0:
		return false
	_ticks_left = interval - 1
	return true


## Smooths the feet toward the last sampled height, holding position on a miss.
func follow(y: float, delta: float, blend_rate: float) -> float:
	return y if is_nan(height) else lerpf(y, height, clampf(delta * blend_rate, 0.0, 1.0))


## Probes for a static, upward-facing world surface. Vehicles share the world layer.
static func probe(space: PhysicsDirectSpaceState3D, at: Vector3, up: float, down: float, max_hits: int = MAX_HITS) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * up, at + Vector3.DOWN * down, WORLD_MASK)
	query.hit_back_faces = false
	var excluded: Array[RID] = []
	for i in range(max_hits):
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		if hit["collider"] is StaticBody3D and (hit["normal"] as Vector3).y > 0.0:
			return hit
		excluded.append(hit["rid"])
		query.exclude = excluded
	return {}


## The sampled surface height, or NAN if the collision is absent.
static func hit_height(hit: Dictionary) -> float:
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y
