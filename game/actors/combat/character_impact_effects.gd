class_name CharacterImpactEffects
extends Node3D
## Renders a resolved character impact at a body contact. This stage keeps two local stains
## and the most recent burst. Both presets use the same small budget without lights or shadows.

const MARK_LIMIT := 2
const TORSO_HALF_EXTENT_M := Vector3(0.21, 0.0, 0.14)
const CONTACT_PROBE_M := 0.8
const MARK_OFFSET_M := 0.008
const BURST_LIMIT := 2
const BURST_LIFETIME_PAD_S := 0.1
const MIN_SPEED_SHARE := 0.55
const MIN_SIZE_SHARE := 0.65
const DROPLET_SEGMENTS := 6
const DROPLET_RINGS := 3

var _bursts: Array[CPUParticles3D] = []
var _marks: Array[MeshInstance3D] = []
var _meshes: Dictionary = {}
var _burst_meshes: Dictionary[String, PrimitiveMesh] = {}
var _materials: Dictionary = {}
var _contact_mesh: Mesh
var _torso_triangles: PackedVector3Array
var _expires_at: Dictionary[Node3D, float] = {}
var _elapsed_s: float = 0.0


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_elapsed_s += delta
	for effect: Node3D in _expires_at.keys():
		if _expires_at[effect] <= _elapsed_s:
			if effect is MeshInstance3D:
				_retire_mark(effect)
			else:
				_retire_burst(effect)
	if _expires_at.is_empty():
		set_process(false)


## Plays the selected bursts and attaches a stain to the victim's torso pose when defined.
func play(rig: CharacterRig, contact: Vector3, toward: Vector3, variant: Dictionary,
		data: Dictionary, paint_color: Color) -> void:
	if rig == null or rig.skeleton == null:
		return
	_clear_bursts()
	var normal: Vector3 = toward if not toward.is_zero_approx() else rig.global_basis.z
	var mark_kind: String = str(variant.get("mark", ""))
	var spine: int = CharacterMesh.bone_index("spine")
	var rest: Vector3 = CharacterMesh.bone_pivot(spine, rig.profile)
	var surface: Transform3D = _torso_surface(rig, contact, normal, spine)
	surface.origin -= rest
	var socket_pose: Transform3D = rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(spine)
	var burst_at: Vector3 = socket_pose * surface.origin
	var burst_kinds: Array = variant.get("bursts", [])
	for index in range(mini(burst_kinds.size(), BURST_LIMIT)):
		var kind: String = burst_kinds[index]
		var burst: Dictionary = data["bursts"][kind]
		var color: Color = paint_color if kind == "paint" else Color.html(burst["color"])
		_burst(burst_at, normal, kind, burst, color)
	if not mark_kind.is_empty():
		var mark: Dictionary = data["marks"][mark_kind]
		var color: Color = paint_color if mark_kind == "splat" else Color.html(mark["color"])
		_mark(rig, surface, mark_kind, mark, color)


# Trace through the rest-pose clothing at the estimated contact, then move that surface
# point with the spine. This fits kit clothing and the primitive fallback at any build.
func _torso_surface(rig: CharacterRig, contact: Vector3, toward: Vector3, spine: int) -> Transform3D:
	var mesh: Mesh = rig.mesh_instance.mesh
	if mesh != _contact_mesh:
		_contact_mesh = mesh
		var arrays: Array = mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		_torso_triangles.clear()
		for i in range(0, vertices.size(), 3):
			if bones[i * 4] == spine and bones[(i + 1) * 4] == spine and bones[(i + 2) * 4] == spine:
				_torso_triangles.append(vertices[i])
				_torso_triangles.append(vertices[i + 1])
				_torso_triangles.append(vertices[i + 2])

	var toward_local: Vector3 = rig.skeleton.global_basis.transposed() * toward
	var centre: Vector3 = rig.skeleton.to_local(contact)
	var from: Vector3 = centre + toward_local * CONTACT_PROBE_M
	var to: Vector3 = centre - toward_local * CONTACT_PROBE_M
	var normal: Vector3 = toward_local
	var half: Vector3 = TORSO_HALF_EXTENT_M * float(rig.profile["build"])
	var surface: Vector3 = centre + toward_local * half
	var closest: float = INF
	for i in range(0, _torso_triangles.size(), 3):
		var a: Vector3 = _torso_triangles[i]
		var b: Vector3 = _torso_triangles[i + 1]
		var c: Vector3 = _torso_triangles[i + 2]
		var intersection: Variant = Geometry3D.segment_intersects_triangle(from, to, a, b, c)
		if intersection == null:
			continue
		var point: Vector3 = intersection
		var distance: float = from.distance_squared_to(point)
		if distance < closest:
			surface = point
			closest = distance
			normal = (c - a).cross(b - a).normalized()
			if normal.dot(toward_local) < 0.0:
				normal = -normal
	var up: Vector3 = Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(-normal, up), surface + normal * MARK_OFFSET_M)


func _mark(rig: CharacterRig, surface: Transform3D, kind: String,
		tuning: Dictionary, color: Color) -> void:
	if _marks.size() >= MARK_LIMIT:
		_retire_mark(_marks[0])
	if not _meshes.has(kind):
		_meshes[kind] = CombatEffects.make_mark_mesh(kind)
	var key: String = color.to_html()
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 1.0
		_materials[key] = material
	var socket := BoneAttachment3D.new()
	socket.bone_name = "spine"
	rig.skeleton.add_child(socket)
	var mark := MeshInstance3D.new()
	mark.name = kind
	mark.mesh = _meshes[kind]
	mark.material_override = _materials[key]
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	socket.add_child(mark)
	mark.transform = surface
	mark.scale = Vector3.ONE * float(tuning["size_m"])
	_marks.append(mark)
	_expires_at[mark] = _elapsed_s + float(tuning["seconds"])
	set_process(true)


func _burst(at: Vector3, normal: Vector3, kind: String, tuning: Dictionary, color: Color) -> void:
	var burst := CPUParticles3D.new()
	burst.name = kind
	burst.emitting = false
	burst.one_shot = true
	burst.use_fixed_seed = true
	burst.seed = hash(kind)
	burst.explosiveness = 1.0
	burst.amount = int(tuning["count"])
	burst.lifetime = float(tuning["seconds"])
	burst.spread = float(tuning["spread_deg"])
	match str(tuning.get("direction", "")):
		"incoming":
			burst.direction = -normal
		"up":
			burst.direction = Vector3.UP
		_:
			burst.direction = normal
	burst.gravity = Vector3.UP * float(tuning["lift_mps2"])
	burst.initial_velocity_max = float(tuning["speed_mps"])
	burst.initial_velocity_min = burst.initial_velocity_max * MIN_SPEED_SHARE
	burst.mesh = _burst_mesh(kind, tuning)
	burst.scale_amount_min = MIN_SIZE_SHARE
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.color = color
	var shape: String = str(tuning["shape"])
	if shape == "streak":
		burst.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	elif shape == "puff":
		var fade := Gradient.new()
		fade.set_color(0, Color.WHITE)
		fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		burst.color_ramp = fade
	add_child(burst)
	burst.global_position = at + Vector3.UP * float(tuning.get("vertical_offset_m", 0.0))
	burst.emitting = true
	_bursts.append(burst)
	_expires_at[burst] = _elapsed_s + burst.lifetime + BURST_LIFETIME_PAD_S
	set_process(true)


# Size each mesh in metres. Only the soft puffs billboard, with particle scale preserved.
func _burst_mesh(kind: String, tuning: Dictionary) -> PrimitiveMesh:
	if _burst_meshes.has(kind):
		return _burst_meshes[kind]
	var size_m: float = float(tuning["size_m"])
	var mesh: PrimitiveMesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	match str(tuning["shape"]):
		"puff":
			var puff := QuadMesh.new()
			puff.size = Vector2.ONE * size_m
			var source: StandardMaterial3D = VehicleDamage.puff_mesh().material
			material.albedo_texture = source.albedo_texture
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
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


func _retire_mark(mark: MeshInstance3D) -> void:
	_expires_at.erase(mark)
	_marks.erase(mark)
	mark.hide()
	mark.get_parent().queue_free()


func _retire_burst(burst: CPUParticles3D) -> void:
	_expires_at.erase(burst)
	_bursts.erase(burst)
	burst.hide()
	burst.emitting = false
	burst.queue_free()


func _clear_bursts() -> void:
	for burst: CPUParticles3D in _bursts.duplicate():
		_retire_burst(burst)


## Immediately hides old impacts so a placement or tone change cannot carry them over.
func clear() -> void:
	_clear_bursts()
	for mark: MeshInstance3D in _marks.duplicate():
		_retire_mark(mark)
	set_process(false)
