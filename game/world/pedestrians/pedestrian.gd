class_name Pedestrian
extends RefCounted
## Simulation state of one pedestrian. Rendering is a MultiMesh instance; a physics body is
## attached only while near a player.

enum State { WALKING, HIT, DOWN }

var path_id: int = -1
var distance: float = 0.0
var forward: bool = true  # walking toward the path's end
var speed: float = 1.3
var velocity: Vector3
var lateral: float = 0.0  # offset from the ribbon centre, metres, left-positive
var wait_time: float = 0.0
var paint_index: int = 0  # 0 clean, else palette index + 1 (pedestrian_walk.gdshader PAINT)
var paint_amount: float = 0.0
var fleeing: float = 0.0  # seconds left running away from `flee_from` (weapons)
var flee_from: Vector3 = Vector3.ZERO
var startled: float = 0.0  # seconds left standing still, facing `startle_from` (a horn)
var startle_from: Vector3 = Vector3.ZERO
var stumble: float = 0.0  # seconds left rocking back from a shove at `stumble_from` (fists)
var stumble_from: Vector3 = Vector3.ZERO
var kerb_wait: float = 0.0  # seconds spent waiting to step onto a crossing
var waiting_to_cross: bool = false
var reaction: float = 0.35  # seconds between seeing a car coming and moving (update-pedestrian-dodging)
var dodge_wait: float = 0.0  # seconds left before a dodge starts (the walker has seen the car)
var dodge: float = 0.0  # seconds left moving sideways along `dodge_dir`, away from `dodge_from`
var dodge_dir: Vector3 = Vector3.ZERO
var dodge_from: Vector3 = Vector3.ZERO
var offset: Vector3 = Vector3.ZERO  # off the path after a dodge; eased back while walking
var state: int = State.WALKING
var timer: float = 0.0  # HIT: physics window left; DOWN: time until removal
var held: bool = false  # DOWN: an ambulance is on its way, so not removed when the timer runs out
var color: Color = Color.WHITE
var pool: int = -1  # body pool (PedestrianManager.POOLS), chosen from the colour when unset
var transform: Transform3D = Transform3D.IDENTITY
var walk_phase: float = 0.0  # walk cycle, radians (see CharacterRig.step_walk)
var walk_amount: float = 0.0  # 0 standing .. 1 full stride
var body: PedestrianBody = null
var ragdoll: CharacterRagdoll = null  # while knocked down, when the pool has one

# Presentation only. The physics transform and fall timer continue under the preview.
var impact_before_fall: bool = false
var impact_standing: Transform3D
var impact_lean: Vector3
# Marks follow the pose actually submitted to the MultiMesh, including between physics ticks.
var has_drawn_pose: bool = false
var drawn_transform: Transform3D
var drawn_walk: Vector2


## Draw pose shared by the MultiMesh instance and any attached mark.
func impact_transform() -> Transform3D:
	var pose: Transform3D = impact_standing if impact_before_fall else transform
	pose.basis *= Basis.from_euler(impact_lean)
	return pose


## World-space bone pose equivalent to the crowd shader's vertex transform.
func impact_bone_world(index: int, profile: Dictionary) -> Transform3D:
	var amount: float = walk_amount if impact_before_fall or state == State.WALKING else 0.0
	var walk: Vector2 = drawn_walk if has_drawn_pose else Vector2(walk_phase, amount)
	var body: Transform3D = drawn_transform if has_drawn_pose else impact_transform()
	var pose: Dictionary = CharacterMesh.walk_pose(walk.x, walk.y)
	return body * CharacterMesh.bone_global(index, profile, pose)


func position() -> Vector3:
	return transform.origin
