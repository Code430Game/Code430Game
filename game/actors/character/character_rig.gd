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
## The same for the legs, blended by its own weight (a kick, add-unarmed-combat), so a leg
## move and an arm pose can run together.
var leg_override: Dictionary = {}
var leg_weight: float = 0.0
## Clips (add-character-animations): two slots, the lower body (hips and legs) and the upper
## body (spine, head and arms), each playing a baked clip over the walk with a cross-fade.
## Above them come the weapon arms, the leg moves and the hit offsets, as before. (The crouch is a
## clip; held in the leg-move channel it was wiped every frame by a held weapon.)
const LOWER_BONES := ["hips", "thigh_l", "shin_l", "thigh_r", "shin_r"]
const UPPER_BONES := ["spine", "head", "upper_arm_l", "forearm_l", "upper_arm_r", "forearm_r"]
const CLIP_FADE_S := 0.15


class ClipSlot:
	var bones: Array
	var clip := ""
	var time := 0.0
	var from_clip := ""  # the clip being faded out of
	var from_time := 0.0
	var mix := 1.0  # 0: all `from_clip`, 1: all `clip`
	var weight := 0.0  # over the walk
	var target := 0.0
	var fade_s := CLIP_FADE_S
	var once := false  # a one-shot that fades back out at its end

	func _init(b: Array) -> void:
		bones = b


var _slots := {"lower": ClipSlot.new(LOWER_BONES), "upper": ClipSlot.new(UPPER_BONES)}
var _clip_rot: Dictionary = {}
var _clip_w: Dictionary = {}
var _sample_a: Dictionary = {}
var _sample_b: Dictionary = {}
var _shin_len := {}  # bone index -> knee to sole at rest (the sole stands at y = 0)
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
	_shin_len.clear()
	for shin in ["shin_l", "shin_r"]:
		var i := CharacterMesh.bone_index(shin)
		_shin_len[i] = CharacterMesh.bone_pivot(i, profile).y
	mesh_instance = MeshInstance3D.new()
	mesh_instance.layers = BODY_RENDER_LAYER
	mesh_instance.mesh = CharacterMesh.build(profile, {}, true)
	mesh_instance.skin = CharacterMesh.skin_for(profile)
	skeleton.add_child(mesh_instance)
	add_child(skeleton)
	mesh_instance.skeleton = mesh_instance.get_path_to(skeleton)  # the default path is empty: no skin without it
	_pose()


## Steps the walk cycle and the clips: `speed` in m/s along the ground.
func advance(delta: float, speed: float) -> void:
	var w := step_walk(phase, amount, delta, speed)
	phase = w.x
	amount = w.y
	step_clips(delta)
	_pose()


## Plays clip `name` on the `mask` ("full", "lower" or "upper"), fading from what played there
## over `fade_s`. A clip already playing carries on unless `restart`. With `once` a one-shot
## fades back out at its end; without, a one-shot holds its last frame until stopped.
func play_clip(name: String, mask: String = "full", fade_s: float = CLIP_FADE_S, once: bool = false, restart: bool = false) -> void:
	if not CharacterClips.has(name):
		push_warning("CharacterRig: no clip %s" % name)
		return
	for slot: ClipSlot in _mask_slots(mask):
		if slot.clip == name and slot.target > 0.0 and not restart:
			continue
		if slot.clip != "" and slot.weight > 0.0:
			slot.from_clip = slot.clip
			slot.from_time = slot.time
			slot.mix = 0.0
		else:
			slot.mix = 1.0
		slot.clip = name
		slot.time = 0.0
		slot.target = 1.0
		slot.fade_s = maxf(fade_s, 0.0)
		slot.once = once
		if slot.fade_s == 0.0:
			slot.weight = 1.0
			slot.mix = 1.0


## Fades the clip on `mask` back out to the walk.
func stop_clip(mask: String = "full", fade_s: float = CLIP_FADE_S) -> void:
	for slot: ClipSlot in _mask_slots(mask):
		slot.target = 0.0
		slot.fade_s = maxf(fade_s, 0.0)
		if slot.fade_s == 0.0:
			slot.weight = 0.0


## The clip playing on slot "lower" or "upper" ("" when none, or fading out).
func clip_on(slot_name: String) -> String:
	var slot: ClipSlot = _slots[slot_name]
	return slot.clip if slot.target > 0.0 else ""


## Moves the clips on by `delta` seconds (`advance` does this; tests and previews may too).
func step_clips(delta: float) -> void:
	for slot: ClipSlot in _slots.values():
		if slot.clip == "":
			continue
		slot.time += delta
		slot.from_time += delta
		var rate := delta / slot.fade_s if slot.fade_s > 0.0 else 1.0
		slot.mix = move_toward(slot.mix, 1.0, rate)
		if slot.once and not CharacterClips.loops(slot.clip) and slot.time >= CharacterClips.length(slot.clip) - slot.fade_s:
			slot.target = 0.0
		slot.weight = move_toward(slot.weight, slot.target, rate)
		if slot.weight <= 0.0 and slot.target <= 0.0:
			slot.clip = ""
			slot.from_clip = ""


## The clip on slot "lower" or "upper" with any weight, fading out included ("" when none).
func clip_playing(slot_name: String) -> String:
	var slot: ClipSlot = _slots[slot_name]
	return slot.clip if slot.weight > 0.0 else ""


func _mask_slots(mask: String) -> Array:
	match mask:
		"lower":
			return [_slots["lower"]]
		"upper":
			return [_slots["upper"]]
	return [_slots["lower"], _slots["upper"]]


## The clips' rotations and weights for this frame, and how high the lowest foot should be.
func _sample_clips() -> float:
	_clip_rot.clear()
	_clip_w.clear()
	var feet := 0.0
	for slot: ClipSlot in _slots.values():
		if slot.clip == "" or slot.weight <= 0.0:
			continue
		var hy := CharacterClips.sample(slot.clip, slot.time, _sample_a)
		if slot.mix < 1.0 and slot.from_clip != "":
			var hy0 := CharacterClips.sample(slot.from_clip, slot.from_time, _sample_b)
			for b: String in slot.bones:
				_sample_a[b] = (_sample_b[b] as Quaternion).slerp(_sample_a[b], slot.mix)
			hy = lerpf(hy0, hy, slot.mix)
		for b: String in slot.bones:
			_clip_rot[b] = _sample_a[b]
			_clip_w[b] = slot.weight
		if slot.bones.has("hips"):
			feet = hy
	return feet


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
	var feet := _sample_clips()
	for i in range(CharacterMesh.BONES.size()):
		var name: String = CharacterMesh.BONES[i][0]
		skeleton.set_bone_pose_rotation(i, _bone_rotation(name, pose, bone_override))
	var hips := CharacterMesh.bone_index("hips")
	var rest := skeleton.get_bone_rest(hips).origin
	var lower_w: float = _clip_w.get("hips", 0.0)
	var y := rest.y + float(pose.get("hips_bob", 0.0)) * (1.0 - lower_w)
	if lower_w > 0.0:
		# Plant the lowest foot of the pose as blended (the legs are already part walk, part clip):
		# the hips at the height that puts it where the clip has it, scaled by the clip's share.
		skeleton.set_bone_pose_position(hips, rest)
		var lowest := INF
		for shin: int in _shin_len:
			lowest = minf(lowest, (skeleton.get_bone_global_pose(shin) * Vector3(0.0, -float(_shin_len[shin]), 0.0)).y)
		y += lower_w * feet * rest.y / CharacterClips.REF_HIPS_M - lowest
	skeleton.set_bone_pose_position(hips, Vector3(rest.x, y, rest.z))


func _bone_rotation(name: String, walk: Dictionary, arms: Dictionary) -> Quaternion:
	var q := Quaternion(Vector3.RIGHT, float(walk.get(name, 0.0)))
	if _clip_w.has(name):
		q = q.slerp(_clip_rot[name], _clip_w[name])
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
