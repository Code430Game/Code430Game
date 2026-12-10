class_name PersonHit
extends RefCounted
## Contact and presentation state for one accepted local hit. Managers keep ownership of
## damage and AI, and may fill in the applied severity and the original fall body.

var tone: String = ContentMode.current
var target_kind: String
var actor: Node3D
var collider: CollisionObject3D
var rig: CharacterRig
var walker: Pedestrian
var contact: Vector3
var toward: Vector3
var outcome: String
var damage_fraction: float = 0.0
var location: String = "torso"  # where on the body it landed (add-hit-locations-and-cover)
var surface: CharacterMark
var fall: CharacterRagdoll
var fall_generation: int
var fall_preview: bool
var pose_end_s: float
var pose_duration_s: float
var walker_lean: Vector3
var standing_transform: Transform3D
var profile: Dictionary
var initial_center: Vector3
var variant: Dictionary
var world_contact: Dictionary


## Returns a stable key even when a walker's physics capsule is reassigned.
func target_id() -> int:
	return walker.get_instance_id() if walker != null else actor.get_instance_id()


## Whether the original simulated body is still available for a presentation handoff.
func has_fall() -> bool:
	return is_instance_valid(fall) and fall.active and fall.generation == fall_generation
