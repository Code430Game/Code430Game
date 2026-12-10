class_name PlayerHit
extends RefCounted
## A confirmed incoming attack. Range-based attacks supply an origin and the victim estimates
## the torso contact. A physical contact can supply its world position directly.

const CONTACT_HEIGHT_M := 1.23

var source_kind: String
var impact: String
var origin: Vector3
var damage: float
var restraint_s: float
var tag_count: int
var source_id: int
var contact: Vector3 = Vector3.INF
var location: String = "torso"  # where on the body it landed (add-hit-locations-and-cover)


func _init(kind: String, impact_kind: String, at: Vector3 = Vector3.INF, amount: float = 0.0,
		seconds: float = 0.0, tags: int = 0, source: Node = null) -> void:
	source_kind = kind
	impact = impact_kind
	origin = at
	damage = amount
	restraint_s = seconds
	tag_count = tags
	source_id = source.get_instance_id() if source != null else 0


## World-space point used to select a body mark and report the accepted impact.
func contact_on(player: Player) -> Vector3:
	if contact.is_finite():
		return contact
	return player.global_position + Vector3.UP * CONTACT_HEIGHT_M * float(player.profile.get("height", 1.0))


## Unit horizontal vector from the contact toward the attack, or zero when unknown.
func toward_source(point: Vector3) -> Vector3:
	if not origin.is_finite():
		return Vector3.ZERO
	var offset: Vector3 = origin - point
	offset.y = 0.0
	return offset.normalized()


## Classifies the source relative to horizontal camera yaw, including the look-behind view.
static func direction(basis: Basis, toward: Vector3) -> String:
	if toward.is_zero_approx():
		return "unknown"
	var forward: Vector3 = -basis.z
	forward.y = 0.0
	var front: float = forward.normalized().dot(toward)
	var right: float = basis.x.dot(toward)
	if absf(front) >= absf(right):
		return "front" if front >= 0.0 else "rear"
	return "right" if right > 0.0 else "left"
