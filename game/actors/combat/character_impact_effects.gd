class_name CharacterImpactEffects
extends Node3D
## Scene-wide pools for the five character-hit effects. Slots are allocated only as needed
## and recycled in priority/age order. The gameplay fall runs immediately under the preview.

enum Priority { AMBIENT, SHOOTER, VICTIM }

const DATA_PATH := "res://actors/combat/player_hit_feedback.json"
const MARK_SHADER := preload("res://actors/combat/character_mark.gdshader")
const BURST_LIFETIME_PAD_S := 0.1
const MIN_SPEED_SHARE := 0.55
const MIN_SIZE_SHARE := 0.65
const DROPLET_SEGMENTS := 6
const DROPLET_RINGS := 3


class Slot:
	var node: Node3D
	var until_s: float
	var priority: int
	var order: int
	var owner_id: int
	var surface_id: int
	var hit: PersonHit
	var contact: CharacterMark


var data: Dictionary
var limits: Dictionary
var combat: CombatEffects
var _emitters: Array[Slot] = []
var _body: Array[Slot] = []
var _world: Array[Slot] = []
var _reactions: Dictionary[int, PersonHit] = {}
var _burst_meshes: Dictionary[String, PrimitiveMesh] = {}
var _textures: Dictionary[String, ImageTexture] = {}
var _materials: Dictionary[String, ShaderMaterial] = {}
var _elapsed_s: float = 0.0
var _order: int = 0
var _preset: String
var _fade: GradientTexture1D


func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	_fade = GradientTexture1D.new()
	_fade.gradient = Gradient.new()
	_fade.gradient.set_color(0, Color.WHITE)
	_fade.gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_set_preset(Settings.current_preset_name, {})
	Settings.preset_applied.connect(_set_preset)
	ContentMode.mode_changed.connect(_on_mode_changed)


## Uses the tagged impact family and the same dry fallback for victim and shooter views.
func variant_for(impact: String) -> Dictionary:
	var family: Dictionary = data["impacts"].get(impact, {})
	var variants: Dictionary = family.get("variants", {}).duplicate()
	variants["fallback"] = data["fallback"]
	var selected: Dictionary = ContentMode.pick_variant({"id": "character_" + impact, "variants": variants})
	if selected.is_empty() or (bool(selected.get("lethal", false)) and not ContentMode.flag("lethal_weapons")):
		return data["fallback"]
	return selected


## Samples the visible body before the gameplay handler moves it, tags it out or starts a fall.
func sample_contact(hit: PersonHit, mesh: Mesh, profile: Dictionary, bones: Array[Transform3D]) -> void:
	hit.surface = CharacterMark.find_surface(mesh, profile, bones, hit.contact, hit.toward)
	if hit.surface == null and not hit.contact.is_equal_approx(hit.initial_center):
		hit.surface = CharacterMark.find_surface(mesh, profile, bones, hit.initial_center, hit.toward)
	if hit.surface == null and hit.variant.has("mark"):
		hit.surface = CharacterMark.find_nearby_surface(mesh, profile, bones, hit.contact, hit.toward)
		if hit.surface == null:
			push_warning("Character impact mark has no usable body triangles.")


## Samples the rig that is visible at the moment of contact.
func sample_rig(hit: PersonHit) -> void:
	var rig: CharacterRig = hit.rig
	if rig == null or rig.skeleton == null:
		return
	var poses: Array[Transform3D] = []
	for index in range(rig.skeleton.get_bone_count()):
		poses.append(rig.bone_world(index))
	sample_contact(hit, rig.mesh_instance.mesh, rig.profile, poses)


## Renders an incoming impact with the original two-mark and latest-burst behavior.
func play_victim(actor: Player, contact: Vector3, toward: Vector3, impact: String, color: Color) -> void:
	var hit := PersonHit.new()
	hit.actor = actor
	hit.rig = actor.rig()
	if hit.rig == null:
		return
	hit.contact = contact
	hit.initial_center = contact
	hit.toward = hit.rig.global_basis.z if toward.is_zero_approx() else toward
	hit.variant = variant_for(impact)
	sample_rig(hit)
	for slot: Slot in _emitters:
		if slot.owner_id == hit.target_id():
			_retire(slot)
	_play(hit, color, Priority.VICTIM)


## Presents an accepted outgoing hit, including an optional world stain and a fall preview.
func play_person(hit: PersonHit, color: Color, confirmed: bool) -> void:
	if hit.tone != ContentMode.current:
		return
	var priority: int = Priority.SHOOTER if confirmed else Priority.AMBIENT
	if not hit.world_contact.is_empty():
		_world_mark(hit, color, priority)
	_react(hit)
	_play(hit, color, priority)


## Returns the currently visible nodes for an effect pool.
func active_effects(pool: String) -> Array[Node3D]:
	var slots: Array[Slot] = _body
	if pool == "emitters":
		slots = _emitters
	elif pool == "world_marks":
		slots = _world
	var nodes: Array[Node3D] = []
	for slot: Slot in slots:
		if slot.owner_id != 0:
			nodes.append(slot.node)
	return nodes


## Clears effects and any presentation hold for an actor or a removed walker.
func clear_target(target_id: int) -> void:
	for slots: Array[Slot] in [_emitters, _body, _world]:
		for slot: Slot in slots:
			if slot.owner_id == target_id:
				_retire(slot)
	if _reactions.has(target_id):
		_end_reaction(_reactions[target_id])
		_reactions.erase(target_id)


## Immediately clears the scene's transients, retaining warm slots across tones and presets.
func clear() -> void:
	for slots: Array[Slot] in [_emitters, _body, _world]:
		for slot: Slot in slots:
			_retire(slot)
	for hit: PersonHit in _reactions.values():
		_end_reaction(hit)
	_reactions.clear()
	set_process(false)


func _set_preset(preset: String, _spec: Dictionary) -> void:
	clear()
	var presets: Dictionary = data["presets"]
	_preset = preset if presets.has(preset) else "deck"
	limits = presets[_preset]


func _on_mode_changed(_tone: String) -> void:
	clear()


func _process(delta: float) -> void:
	_elapsed_s += delta
	var active: bool = false
	for id: int in _reactions.keys():
		var hit: PersonHit = _reactions[id]
		if _elapsed_s >= hit.pose_end_s or not _valid(hit.actor):
			_end_reaction(hit)
			_reactions.erase(id)
		else:
			_pose(hit, (hit.pose_end_s - _elapsed_s) / hit.pose_duration_s)
			active = true
	for slots: Array[Slot] in [_emitters, _body, _world]:
		for slot: Slot in slots:
			if slot.owner_id == 0:
				continue
			if _elapsed_s >= slot.until_s or not _valid(slot.hit.actor) or (
					slot.surface_id != 0 and not _valid(instance_from_id(slot.surface_id))):
				_retire(slot)
			elif slot.contact != null and not _place_body_mark(slot):
				_retire(slot)
			else:
				active = true
	set_process(active)


func _valid(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and node.is_inside_tree() and not node.is_queued_for_deletion()


func _take(slots: Array[Slot], pool: String, hit: PersonHit, priority: int, duration: float) -> Slot:
	var chosen: Slot
	var oldest: Slot
	var cap: int = int(limits[pool])
	for i in range(mini(slots.size(), cap)):
		var slot: Slot = slots[i]
		if slot.owner_id == 0:
			chosen = slot
			break
		if slot.priority <= priority and (oldest == null or slot.priority < oldest.priority
				or (slot.priority == oldest.priority and slot.order < oldest.order)):
			oldest = slot
	if chosen == null and slots.size() < cap:
		chosen = Slot.new()
		match pool:
			"emitters":
				var emitter := GPUParticles3D.new()
				emitter.emitting = false
				emitter.one_shot = true
				emitter.explosiveness = 1.0
				emitter.use_fixed_seed = true
				emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				emitter.process_material = ParticleProcessMaterial.new()
				add_child(emitter)
				chosen.node = emitter
			"body_marks":
				var mark := MeshInstance3D.new()
				mark.mesh = ArrayMesh.new()
				mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mark.layers = CharacterRig.BODY_RENDER_LAYER
				add_child(mark)
				chosen.node = mark
			"world_marks":
				chosen.node = combat.add_character_decal()
		slots.append(chosen)
	elif chosen == null:
		chosen = oldest
	if chosen != null:
		_retire(chosen)
		_order += 1
		chosen.order = _order
		chosen.hit = hit
		chosen.owner_id = hit.target_id()
		chosen.priority = priority
		chosen.until_s = _elapsed_s + duration
		set_process(true)
	return chosen


func _retire(slot: Slot) -> void:
	slot.node.hide()
	if slot.node is GPUParticles3D:
		slot.node.emitting = false
	slot.owner_id = 0
	slot.surface_id = 0
	slot.hit = null
	slot.contact = null


func _play(hit: PersonHit, color: Color, priority: int) -> void:
	var at: Vector3 = hit.surface.world_frame.origin if hit.surface != null else hit.contact
	for kind: String in hit.variant.get("bursts", []):
		_burst(at, hit, kind, color, priority)
	if hit.surface != null and hit.variant.has("mark"):
		_body_mark(hit, color, priority)


func _body_mark(hit: PersonHit, paint_color: Color, priority: int) -> void:
	var kind: String = hit.variant["mark"]
	var tuning: Dictionary = data["marks"][kind]
	var own_marks: int = 0
	var oldest: Slot
	for slot: Slot in _body:
		if slot.owner_id == hit.target_id():
			own_marks += 1
			if slot.priority <= priority and (oldest == null or slot.priority < oldest.priority
					or (slot.priority == oldest.priority and slot.order < oldest.order)):
				oldest = slot
	if own_marks >= int(data["body_marks_per_actor"]):
		if oldest == null:
			return
		_retire(oldest)
	var profile: Dictionary = hit.rig.profile if hit.rig != null else hit.profile
	var chosen: Slot = _take(_body, "body_marks", hit, priority, _mark_time(tuning, priority))
	if chosen == null:
		return
	var mark: MeshInstance3D = chosen.node
	if not hit.surface.patch(mark.mesh as ArrayMesh, profile, float(tuning["size_m"]), float(data["body_projection_depth_m"])):
		push_warning("Character impact mark could not be clipped to its body triangle.")
		_retire(chosen)
		return
	mark.set_meta(&"kind", kind)
	if not _materials.has(kind):
		var material := ShaderMaterial.new()
		material.shader = MARK_SHADER
		material.set_shader_parameter(&"outline", _texture(kind))
		_materials[kind] = material
	mark.material_override = _materials[kind]
	mark.set_instance_shader_parameter(&"mark_color", _mark_color(kind, tuning, paint_color))
	chosen.contact = hit.surface
	if _place_body_mark(chosen):
		mark.show()
	else:
		_retire(chosen)


func _place_body_mark(slot: Slot) -> bool:
	var hit: PersonHit = slot.hit
	var bone: int = slot.contact.bone
	var pose: Transform3D
	if hit.fall_generation > 0 and not hit.fall_preview:
		if not hit.has_fall():
			return false
		pose = hit.fall.bone_world(bone)
	elif hit.walker != null:
		var walker: Pedestrian = hit.walker
		if walker.ragdoll != null and not walker.impact_before_fall:
			pose = walker.ragdoll.bone_world(bone)
		else:
			pose = walker.impact_bone_world(bone, hit.profile)
	elif _valid(hit.rig) and hit.rig.is_visible_in_tree():
		pose = hit.rig.bone_world(bone)
	else:
		return false
	slot.node.global_transform = pose * slot.contact.frame
	return true


## Records the first background surface before the gameplay handler can move any bodies.
func sample_background(hit: PersonHit, shooter: CollisionObject3D) -> void:
	if combat == null or not hit.variant.has("world_mark") or hit.toward.is_zero_approx():
		return
	if not is_instance_valid(hit.collider):
		return
	var incoming: Vector3 = -hit.toward
	var entry: Vector3 = hit.contact - incoming * float(data["surface_probe_start_m"])
	var through: float = maxf(0.0, (hit.initial_center - hit.contact).dot(incoming)) * 2.0
	var query := PhysicsRayQueryParameters3D.create(entry, hit.contact + incoming * (through + float(data["surface_probe_m"])))
	var excluded: Array[RID] = [hit.collider.get_rid()]
	if is_instance_valid(shooter):
		excluded.append(shooter.get_rid())
	query.exclude = excluded
	query.hit_from_inside = true
	var surface: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if surface.is_empty():
		return
	var receiver: Object = surface["collider"]
	# AnimatableBody3D inherits StaticBody3D, including officers and faction hitboxes.
	if not receiver is StaticBody3D or receiver is AnimatableBody3D:
		return
	var normal: Vector3 = surface["normal"]
	if not normal.is_zero_approx():
		hit.world_contact = {"collider_id": surface["collider_id"], "position": surface["position"], "normal": normal}


func _world_mark(hit: PersonHit, paint_color: Color, priority: int) -> void:
	var surface: Dictionary = hit.world_contact
	if not _valid(instance_from_id(surface["collider_id"])):
		return
	var normal: Vector3 = surface["normal"]
	var kind: String = hit.variant["world_mark"]
	var tuning: Dictionary = data["marks"][kind]
	var chosen: Slot = _take(_world, "world_marks", hit, priority, _mark_time(tuning))
	if chosen == null:
		return
	chosen.surface_id = surface["collider_id"]
	var decal: Decal = chosen.node
	var size_m: float = float(tuning["size_m"]) * 1.2
	decal.size = Vector3(size_m, float(data["surface_decal_depth_m"]), size_m)
	decal.texture_albedo = _texture(kind)
	decal.modulate = _mark_color(kind, tuning, paint_color)
	decal.normal_fade = 0.5
	var frame: Basis = CharacterMark.surface_basis(normal)
	decal.global_transform = Transform3D(Basis(frame.x, frame.z, -frame.y), surface["position"])
	decal.set_meta(&"kind", kind)
	decal.show()


func _mark_time(tuning: Dictionary, priority: int = Priority.SHOOTER) -> float:
	var key: String = "high_seconds" if _preset == "high" and priority != Priority.VICTIM else "seconds"
	return minf(float(tuning.get(key, tuning["seconds"])), float(limits["mark_seconds"]))


func _mark_color(kind: String, tuning: Dictionary, paint: Color) -> Color:
	return paint if kind == "splat" else Color.html(tuning["color"])


func _texture(kind: String) -> ImageTexture:
	if not _textures.has(kind):
		_textures[kind] = CharacterMark.texture(kind)
	return _textures[kind]


func _react(hit: PersonHit) -> void:
	var heavy: bool = hit.outcome == "down" or hit.damage_fraction >= float(data["heavy_damage_fraction"])
	var strength: String = "heavy" if heavy else "light"
	var poses: Dictionary = data["poses"][hit.variant["pose"]]
	var pose: Dictionary = poses.get(strength, poses.get("heavy", {}))
	hit.pose_duration_s = float(data["pre_fall_s"] if hit.outcome == "down" else data[strength + "_pose_s"])
	hit.pose_end_s = _elapsed_s + hit.pose_duration_s
	var id: int = hit.target_id()
	hit.fall_preview = hit.outcome == "down"
	if hit.fall_preview:
		if hit.has_fall():
			hit.fall.rig.hide()
		if hit.rig != null:
			hit.rig.show()
		for slot: Slot in _body:
			if slot.owner_id == id:
				slot.hit = hit
	if hit.rig != null:
		var local: Vector3 = hit.rig.global_basis.transposed() * hit.toward
		hit.rig.hit_pose = CharacterRig.impact_pose(local, pose, heavy)
	elif hit.walker != null:
		hit.walker.impact_before_fall = hit.fall_preview
		hit.walker.impact_standing = hit.standing_transform
		var bend: float = deg_to_rad(float(pose["bend_deg"]))
		var local: Vector3 = hit.standing_transform.basis.transposed() * hit.toward
		hit.walker_lean = Vector3(-bend * local.z, 0.0, bend * local.x)
	_reactions[id] = hit
	_pose(hit, 1.0)
	set_process(true)


func _pose(hit: PersonHit, weight: float) -> void:
	if is_instance_valid(hit.rig):
		hit.rig.hit_weight = weight
		hit.rig.repose()
	elif hit.walker != null:
		hit.walker.impact_lean = hit.walker_lean * weight


func _end_reaction(hit: PersonHit) -> void:
	_pose(hit, 0.0)
	if hit.walker != null:
		hit.walker.impact_before_fall = false
	if hit.fall_preview:
		hit.fall_preview = false
		if is_instance_valid(hit.rig):
			hit.rig.hide()
		if hit.has_fall():
			hit.fall.rig.show()


func _burst(at: Vector3, hit: PersonHit, kind: String, paint: Color, priority: int) -> void:
	var tuning: Dictionary = data["bursts"][kind]
	var duration: float = float(tuning["seconds"])
	var chosen: Slot = _take(_emitters, "emitters", hit, priority, duration + BURST_LIFETIME_PAD_S)
	if chosen == null:
		return
	var burst: GPUParticles3D = chosen.node
	var material: ParticleProcessMaterial = burst.process_material
	burst.set_meta(&"kind", kind)
	burst.seed = hash(kind)
	burst.amount = mini(int(tuning["count"]), int(data["particles_per_emitter"]))
	burst.lifetime = duration
	material.spread = float(tuning["spread_deg"])
	match str(tuning.get("direction", "")):
		"incoming":
			material.direction = -hit.toward
		"up":
			material.direction = Vector3.UP
		_:
			material.direction = hit.toward
	material.gravity = Vector3.UP * float(tuning["lift_mps2"])
	material.initial_velocity_max = float(tuning["speed_mps"])
	material.initial_velocity_min = material.initial_velocity_max * MIN_SPEED_SHARE
	material.scale_min = MIN_SIZE_SHARE
	material.color = paint if kind == "paint" else Color.html(tuning["color"])
	var shape: String = tuning["shape"]
	material.set_particle_flag(ParticleProcessMaterial.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, shape == "streak")
	material.color_ramp = _fade if shape == "puff" else null
	burst.draw_pass_1 = _burst_mesh(kind, tuning)
	burst.global_position = at + Vector3.UP * float(tuning.get("vertical_offset_m", 0.0))
	burst.show()
	burst.restart(true)


# Size each mesh in metres. Only the soft puffs billboard, with particle scale preserved.
func _burst_mesh(kind: String, tuning: Dictionary) -> PrimitiveMesh:
	if _burst_meshes.has(kind):
		return _burst_meshes[kind]
	var size_m: float = float(tuning["size_m"])
	var mesh: PrimitiveMesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Opaque-colored droplets also use the single blended pass, without a depth prepass.
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	match str(tuning["shape"]):
		"puff":
			var puff := QuadMesh.new()
			puff.size = Vector2.ONE * size_m
			var source: StandardMaterial3D = VehicleDamage.puff_mesh().material
			material.albedo_texture = source.albedo_texture
			material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			material.billboard_keep_scale = true
			mesh = puff
		"streak":
			var streak := PrismMesh.new()
			streak.size = Vector3(size_m, float(tuning["length_m"]), size_m)
			mesh = streak
		_:
			var droplet := SphereMesh.new()
			droplet.radius = size_m * 0.5
			droplet.height = size_m
			droplet.radial_segments = DROPLET_SEGMENTS
			droplet.rings = DROPLET_RINGS
			mesh = droplet
	mesh.material = material
	_burst_meshes[kind] = mesh
	return mesh
