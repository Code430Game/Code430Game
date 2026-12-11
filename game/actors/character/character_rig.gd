class_name CharacterRig
extends Node3D
## A walking body: Skeleton3D with the CharacterMesh bones and a skinned mesh, posed by a
## procedural walk cycle. `advance(delta, speed)` drives it from movement; the stride phase
## follows distance so feet do not slide.

const STRIDE_M := 1.3  # metres per full cycle
const BODY_RENDER_LAYER := 2  # body meshes are excluded from the world stain projectors
const HIT_ARM_SPREAD_SHARE := 0.6
const HEAVY_HIP_BEND_SHARE := 0.4
const BLEND_RATE := 6.0  # how fast the walk amount follows the speed

var profile: Dictionary = {}
var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
var phase: float = 0.0
var amount: float = 0.0
## Bone name -> Quaternion that replaces the walk pose on that bone, blended in by
## `override_weight` (a held weapon's aim and swing poses the weapon arm).
var bone_override: Dictionary = {}
var override_weight: float = 0.0
## A standing pose for the legs under everything else (a crouch), blended by its own weight.
## Its own layer: the leg moves below set their channel every frame (a held weapon clears it),
## and a crouch kept there was wiped, leaving the body sunk on straight legs.
var stance_legs: Dictionary = {}
var stance_weight: float = 0.0
## The same for the legs, blended by its own weight (a kick, add-unarmed-combat), so a leg
## move and an arm pose can run together.
var leg_override: Dictionary = {}
var leg_weight: float = 0.0
## Additive local bone rotations that fade over the current gait and weapon poses.
var hit_pose: Dictionary = {}
var hit_weight: float = 0.0


func _ready() -> void:
	if skeleton == null:
		apply_profile(profile)


func apply_profile(p: Dictionary) -> void:
	profile = CharacterProfile.normalise(p)
	if skeleton != null:
		skeleton.queue_free()
	skeleton = Skeleton3D.new()
	for i in range(CharacterMesh.BONES.size()):
		skeleton.add_bone(CharacterMesh.BONES[i][0])
	for i in range(CharacterMesh.BONES.size()):
		var parent := CharacterMesh.bone_index(CharacterMesh.BONES[i][1])
		skeleton.set_bone_parent(i, parent)
		var parent_pivot := CharacterMesh.bone_pivot(parent, profile) if parent >= 0 else Vector3.ZERO
		skeleton.set_bone_rest(i, Transform3D(Basis(), CharacterMesh.bone_pivot(i, profile) - parent_pivot))
	skeleton.reset_bone_poses()
	mesh_instance = MeshInstance3D.new()
	mesh_instance.layers = BODY_RENDER_LAYER
	mesh_instance.mesh = CharacterMesh.build(profile, {}, true)
	mesh_instance.skin = CharacterMesh.skin_for(profile)
	skeleton.add_child(mesh_instance)
	add_child(skeleton)
	mesh_instance.skeleton = mesh_instance.get_path_to(skeleton)  # the default path is empty: no skin without it
	_pose()


## Steps the walk cycle: `speed` in m/s along the ground.
func advance(delta: float, speed: float) -> void:
	var w := step_walk(phase, amount, delta, speed)
	phase = w.x
	amount = w.y
	_pose()


## One step of the walk cycle: returns (phase, amount) after `delta` at `speed` m/s. Shared
## with pedestrians, whose cycle runs in a shader.
static func step_walk(phase_in: float, amount_in: float, delta: float, speed: float) -> Vector2:
	var target := clampf(speed / 1.2, 0.0, 1.0)
	var a := move_toward(amount_in, target, BLEND_RATE * delta)
	var p := phase_in
	if speed > 0.05:
		p = fmod(p + TAU * speed * delta / STRIDE_M, TAU)
	elif a < 0.02:
		p = 0.0
	return Vector2(p, a)


## Re-applies the pose (after changing `bone_override`) without stepping the walk.
func repose() -> void:
	_pose()


## Sets the pose directly (previews and tests).
func set_walk(p: float, a: float) -> void:
	phase = p
	amount = a
	_pose()


func _pose() -> void:
	if skeleton == null:
		return
	var pose := CharacterMesh.walk_pose(phase, amount)
	for i in range(CharacterMesh.BONES.size()):
		var name: String = CharacterMesh.BONES[i][0]
		skeleton.set_bone_pose_rotation(i, _bone_rotation(name, pose, bone_override))
	var hips := CharacterMesh.bone_index("hips")
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_rest(hips).origin + Vector3(0.0, float(pose.get("hips_bob", 0.0)), 0.0))


func _bone_rotation(name: String, walk: Dictionary, arms: Dictionary) -> Quaternion:
	var q := Quaternion(Vector3.RIGHT, float(walk.get(name, 0.0)))
	if stance_weight > 0.0 and stance_legs.has(name):
		q = q.slerp(stance_legs[name], clampf(stance_weight, 0.0, 1.0))
	if override_weight > 0.0 and arms.has(name):
		q = q.slerp(arms[name], clampf(override_weight, 0.0, 1.0))
	if leg_weight > 0.0 and leg_override.has(name):
		q = q.slerp(leg_override[name], clampf(leg_weight, 0.0, 1.0))
	if hit_weight > 0.0 and hit_pose.has(name):
		var offset: Vector3 = hit_pose[name]
		q = Quaternion.from_euler(offset * hit_weight) * q
	return q


## Uses the same directional body pose for victim and outgoing hit feedback.
static func impact_pose(local: Vector3, pose: Dictionary, heavy: bool) -> Dictionary:
	var bend: float = deg_to_rad(float(pose.get("bend_deg", 0.0)))
	var brace: float = deg_to_rad(float(pose.get("brace_deg", 0.0)))
	var hip_bend: float = bend * HEAVY_HIP_BEND_SHARE if heavy else 0.0
	return {
		"spine": Vector3(-bend * local.z, -bend * local.x, bend * local.x),
		"hips": Vector3(-hip_bend * local.z, 0.0, hip_bend * local.x),
		"upper_arm_l": Vector3(-brace, 0.0, -brace * HIT_ARM_SPREAD_SHARE),
		"upper_arm_r": Vector3(-brace, 0.0, brace * HIT_ARM_SPREAD_SHARE),
	}


## World transform of a bone, optionally substituting an arm pose without changing the rig.
func bone_world(index: int, arms: Dictionary = {}) -> Transform3D:
	if arms.is_empty():
		return skeleton.global_transform * skeleton.get_bone_global_pose(index)
	var world := skeleton.global_transform
	var walk := CharacterMesh.walk_pose(phase, amount)
	var chain := Transform3D.IDENTITY
	while index >= 0:
		var local := skeleton.get_bone_pose(index)
		var bone: String = skeleton.get_bone_name(index)
		if arms.has(bone):
			local.basis = Basis(_bone_rotation(bone, walk, arms)).scaled_local(skeleton.get_bone_pose_scale(index))
		chain = local * chain
		index = skeleton.get_bone_parent(index)
	return world * chain
