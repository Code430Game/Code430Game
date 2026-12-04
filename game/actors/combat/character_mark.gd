class_name CharacterMark
extends RefCounted
## Projects a mark into the actual triangles of one rigidly skinned body part. The patch
## stays in that bone's coordinates, so it can follow both animation and a physical bone.

const CONTACT_REACH_M := 0.8
const MIN_FACING := 0.15
const TRIANGLES_META := &"impact_triangles"
const BONE_WEIGHT_STRIDE := 4
const TEXTURE_SIZE := 64

var bone: int = -1
var frame: Transform3D
var world_frame: Transform3D
var _part: PackedVector3Array
var _triangle_center: Vector3


## Finds the nearest visible body triangle along the incoming ray, in its bone's frame.
static func find_surface(mesh: Mesh, profile: Dictionary, bones: Array[Transform3D],
		contact: Vector3, toward: Vector3) -> CharacterMark:
	var hit := CharacterMark.new()
	var closest: float = INF
	var parts: Array = _triangles(mesh)
	for i in range(bones.size()):
		var part: PackedVector3Array = parts[i]
		var pivot: Vector3 = CharacterMesh.bone_pivot(i, profile)
		var inverse: Transform3D = bones[i].affine_inverse()
		var local: Vector3 = inverse * contact + pivot
		var direction: Vector3 = (inverse.basis * toward).normalized()
		var start: Vector3 = local + direction * CONTACT_REACH_M
		var end: Vector3 = local - direction * CONTACT_REACH_M
		var bounds: AABB = parts[i + bones.size()]
		if part.is_empty() or not bounds.intersects_segment(start, end):
			continue
		for j in range(0, part.size(), 3):
			var a: Vector3 = part[j]
			var b: Vector3 = part[j + 1]
			var c: Vector3 = part[j + 2]
			var normal: Vector3 = (c - a).cross(b - a).normalized()
			if normal.dot(direction) < MIN_FACING:
				continue
			var point: Variant = Geometry3D.segment_intersects_triangle(start, end, a, b, c)
			if point == null:
				continue
			var distance: float = start.distance_squared_to(point)
			if distance < closest:
				closest = distance
				var surface := Transform3D(surface_basis(normal), (point as Vector3) - pivot)
				hit._attach(i, bones[i], surface, part, (a + b + c) / 3.0 - pivot)
	return hit if hit.bone >= 0 else null


## Finds a nearby triangle interior when the ray passes through a gap in the outfit or pose.
static func find_nearby_surface(mesh: Mesh, profile: Dictionary, bones: Array[Transform3D],
		contact: Vector3, toward: Vector3) -> CharacterMark:
	var hit := CharacterMark.new()
	var closest: float = INF
	var found_facing: bool = false
	var parts: Array = _triangles(mesh)
	for i in range(bones.size()):
		var part: PackedVector3Array = parts[i]
		var pivot: Vector3 = CharacterMesh.bone_pivot(i, profile)
		var inverse: Transform3D = bones[i].affine_inverse()
		var local: Vector3 = inverse * contact + pivot
		var direction: Vector3 = (inverse.basis * toward).normalized()
		for j in range(0, part.size(), 3):
			var a: Vector3 = part[j]
			var b: Vector3 = part[j + 1]
			var c: Vector3 = part[j + 2]
			var normal: Vector3 = (c - a).cross(b - a).normalized()
			if normal.is_zero_approx():
				continue
			# Prefer the side seen by the attacker. Take any real surface if none faces them.
			var facing: bool = normal.dot(direction) >= MIN_FACING
			if found_facing and not facing:
				continue
			var center: Vector3 = (a + b + c) / 3.0
			var distance: float = local.distance_squared_to(center)
			if distance < closest or (facing and not found_facing):
				closest = distance
				found_facing = facing
				var surface := Transform3D(surface_basis(normal), center - pivot)
				hit._attach(i, bones[i], surface, part, surface.origin)
	return hit if hit.bone >= 0 else null


func _attach(index: int, pose: Transform3D, surface: Transform3D,
		triangles: PackedVector3Array, triangle_center: Vector3) -> void:
	bone = index
	frame = surface
	world_frame = pose * surface
	_part = triangles
	_triangle_center = triangle_center


## Rebuilds the pooled patch from the projection volume and the struck bone's triangles.
func patch(mesh: ArrayMesh, profile: Dictionary, size_m: float, depth_m: float) -> bool:
	if _clip_patch(mesh, profile, size_m, depth_m):
		return true
	# An edge contact can clip away. Recenter on the same triangle's interior.
	var bone_pose: Transform3D = world_frame * frame.affine_inverse()
	frame.origin = _triangle_center
	world_frame = bone_pose * frame
	return _clip_patch(mesh, profile, size_m, depth_m)


func _clip_patch(mesh: ArrayMesh, profile: Dictionary, size_m: float, depth_m: float) -> bool:
	var pivot: Vector3 = CharacterMesh.bone_pivot(bone, profile)
	var inverse: Transform3D = frame.affine_inverse()
	var half_size: float = size_m * 0.6
	var extent := Vector3(half_size, half_size, depth_m)
	var projection := AABB(-extent, extent * 2.0)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in range(0, _part.size(), 3):
		var a: Vector3 = inverse * (_part[i] - pivot)
		var b: Vector3 = inverse * (_part[i + 1] - pivot)
		var c: Vector3 = inverse * (_part[i + 2] - pivot)
		var normal: Vector3 = (c - a).cross(b - a).normalized()
		if normal.z < MIN_FACING:
			continue
		var triangle := AABB(a, Vector3.ZERO).expand(b).expand(c)
		if not projection.intersects(triangle):
			continue
		var polygon := PackedVector3Array([a, b, c])
		for axis in range(3):
			polygon = _clip(polygon, axis, extent[axis], 1.0)
			polygon = _clip(polygon, axis, extent[axis], -1.0)
			if polygon.size() < 3:
				break
		for j in range(1, polygon.size() - 1):
			var first_edge: Vector3 = polygon[j] - polygon[0]
			var second_edge: Vector3 = polygon[j + 1] - polygon[0]
			if first_edge.cross(second_edge).length_squared() == 0.0:
				continue
			for point: Vector3 in [polygon[0], polygon[j], polygon[j + 1]]:
				vertices.append(point)
				normals.append(normal)
				uvs.append(Vector2(point.x, -point.y) / (2.0 * half_size) + Vector2(0.5, 0.5))
	if vertices.is_empty():
		return false
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return true


## Shared projection frame with +Z pointing out of the receiver.
static func surface_basis(normal: Vector3) -> Basis:
	var up: Vector3 = Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD
	return Basis.looking_at(-normal, up)


## Rasterizes the existing mark outline for the body patch and world decal.
static func texture(kind: String) -> ImageTexture:
	var outline: PackedVector2Array = CombatEffects.mark_outline(kind)
	var image: Image = Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var point := (Vector2(x + 0.5, TEXTURE_SIZE - y - 0.5) / TEXTURE_SIZE - Vector2(0.5, 0.5)) * 1.2
			if Geometry2D.is_point_in_polygon(point, outline):
				image.set_pixel(x, y, Color.WHITE)
	return ImageTexture.create_from_image(image)


static func _clip(polygon: PackedVector3Array, axis: int, boundary: float, sign_in: float) -> PackedVector3Array:
	var clipped := PackedVector3Array()
	if polygon.is_empty():
		return clipped
	var previous: Vector3 = polygon[-1]
	for point: Vector3 in polygon:
		var before: float = previous[axis] * sign_in - boundary
		var after: float = point[axis] * sign_in - boundary
		if (before > 0.0) != (after > 0.0):
			clipped.append(previous.lerp(point, before / (before - after)))
		if after <= 0.0:
			clipped.append(point)
		previous = point
	return clipped


# Cache only on meshes that were hit. The cache shares the mesh's lifetime and handles both
# the skinned rig's bone indices and the crowd shader's single-float bone channel.
static func _triangles(mesh: Mesh) -> Array:
	if mesh.has_meta(TRIANGLES_META):
		return mesh.get_meta(TRIANGLES_META)
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: Variant = arrays[Mesh.ARRAY_BONES]
	var channel: Variant = arrays[Mesh.ARRAY_CUSTOM0]
	var count: int = CharacterMesh.BONES.size()
	var parts: Array[PackedVector3Array] = []
	parts.resize(count)
	for i in range(0, vertices.size(), 3):
		var bone_index: int = indices[i * BONE_WEIGHT_STRIDE] if indices != null else roundi(channel[i])
		parts[bone_index].append(vertices[i])
		parts[bone_index].append(vertices[i + 1])
		parts[bone_index].append(vertices[i + 2])
	var result: Array = []
	result.append_array(parts)
	for part: PackedVector3Array in parts:
		var bounds := AABB()
		if not part.is_empty():
			bounds.position = part[0]
			for point: Vector3 in part:
				bounds = bounds.expand(point)
		result.append(bounds)
	mesh.set_meta(TRIANGLES_META, result)
	return result
