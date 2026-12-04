class_name PoliceNetVisual
extends MeshInstance3D
## Shared low-poly cord and weight meshes. Flight playback changes only the transform.

const CORD := Color("#ffdc72")
const RIM := Color("#ffa742")
const WEIGHT := Color("#e1663d")
const WIRE_M := 0.025
const FLIGHT_HALF_M := 0.72
const FLIGHT_STRANDS := 4
const FLIGHT_CENTER := 2
const FLIGHT_WEIGHT_M := 0.13
const WRAP_WEIGHT_M := 0.09
const WRAP_SIDES := 8
const WRAP_MIDDLE_RING := 2
const WRAP_HEIGHTS := [0.57, 0.81, 1.05, 1.30, 1.49]
const WRAP_RADII := [0.25, 0.33, 0.40, 0.46, 0.33]
const WRAP_DEPTH_RATIO := 0.70
const LOD_EDGE_M := 0.9
const VERTICAL_DOT := 0.99
const CUBE := [
	Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1),
	Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1),
]
const TRIANGLES := [
	0, 1, 2, 0, 2, 3, 5, 4, 7, 5, 7, 6, 4, 0, 3, 4, 3, 7,
	1, 5, 6, 1, 6, 2, 3, 2, 6, 3, 6, 7, 4, 5, 1, 4, 1, 0,
]

static var _flight: ArrayMesh
static var _wrap: ArrayMesh


## Creates a shadowless flight or wrap instance with shared geometry.
func _init(in_flight: bool = false) -> void:
	if in_flight:
		if _flight == null:
			_flight = _build(true)
		mesh = _flight
	else:
		if _wrap == null:
			_wrap = _build(false)
		mesh = _wrap
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Orients a mesh along the given direction, including near-vertical directions.
static func facing(direction: Vector3) -> Basis:
	if direction.is_zero_approx():
		return Basis.IDENTITY
	var up := Vector3.FORWARD if absf(direction.dot(Vector3.UP)) > VERTICAL_DOT else Vector3.UP
	return Basis.looking_at(direction, up)


static func _build(in_flight: bool) -> ArrayMesh:
	var buffers: Array = []
	buffers.resize(Mesh.ARRAY_MAX)
	buffers[Mesh.ARRAY_VERTEX] = PackedVector3Array()
	buffers[Mesh.ARRAY_COLOR] = PackedColorArray()
	buffers[Mesh.ARRAY_INDEX] = PackedInt32Array()
	if in_flight:
		for i in range(FLIGHT_STRANDS + 1):
			var offset := lerpf(-FLIGHT_HALF_M, FLIGHT_HALF_M, float(i) / FLIGHT_STRANDS)
			var edge := i == 0 or i == FLIGHT_STRANDS
			var a := Vector3(-FLIGHT_HALF_M, offset, 0.0)
			var b := Vector3(FLIGHT_HALF_M, offset, 0.0)
			_cord(buffers, a, b, edge, edge or i == FLIGHT_CENTER)
			_cord(buffers, Vector3(a.y, a.x, 0.0), Vector3(b.y, b.x, 0.0),
				edge, edge or i == FLIGHT_CENTER)
		for x: float in [-FLIGHT_HALF_M, FLIGHT_HALF_M]:
			for y: float in [-FLIGHT_HALF_M, FLIGHT_HALF_M]:
				_weight(buffers, Vector3(x, y, 0.0), FLIGHT_WEIGHT_M)
	else:
		for ring in range(WRAP_HEIGHTS.size()):
			var edge := ring == 0 or ring == WRAP_HEIGHTS.size() - 1
			for side in range(WRAP_SIDES):
				var a := _wrap_point(ring, side)
				var b := _wrap_point(ring, side + 1)
				_cord(buffers, a, b, edge, edge or ring == WRAP_MIDDLE_RING)
				if ring > 0:
					_cord(buffers, a, _wrap_point(ring - 1, side), false, side % 2 == 0)
					_cord(buffers, a, _wrap_point(ring - 1, side + 1), false, false)
				if edge and side % 2 == 0:
					_weight(buffers, a, WRAP_WEIGHT_M)
	var coarse: PackedInt32Array = buffers[Mesh.ARRAY_INDEX]
	var count: int = (buffers[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	buffers[Mesh.ARRAY_INDEX] = PackedInt32Array(range(count))
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, buffers, [], {LOD_EDGE_M: coarse})
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	result.surface_set_material(0, material)
	return result


static func _wrap_point(ring: int, side: int) -> Vector3:
	var angle := TAU * (float(side) + float(ring % 2) * 0.5) / WRAP_SIDES
	var radius: float = WRAP_RADII[ring]
	return Vector3(cos(angle) * radius, WRAP_HEIGHTS[ring], sin(angle) * radius * WRAP_DEPTH_RATIO)


static func _cord(buffers: Array, a: Vector3, b: Vector3,
		rim: bool, keep: bool) -> void:
	var toward := b - a
	var basis := facing(toward.normalized())
	var width := WIRE_M if rim else WIRE_M * 0.7
	var at := Transform3D(basis * Basis.from_scale(Vector3(width, width, toward.length()) * 0.5),
		(a + b) * 0.5)
	_box(buffers, at, RIM if rim else CORD, keep)


static func _weight(buffers: Array, at: Vector3, size: float) -> void:
	var basis := Basis(Vector3.FORWARD, PI / 4.0).scaled(Vector3.ONE * size * 0.5)
	_box(buffers, Transform3D(basis, at), WEIGHT, true)


static func _box(buffers: Array, at: Transform3D,
		tint: Color, keep: bool) -> void:
	var vertices: PackedVector3Array = buffers[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = buffers[Mesh.ARRAY_COLOR]
	var coarse: PackedInt32Array = buffers[Mesh.ARRAY_INDEX]
	for corner: int in TRIANGLES:
		if keep:
			coarse.append(vertices.size())
		vertices.append(at * (CUBE[corner] as Vector3))
		colors.append(tint)
	buffers[Mesh.ARRAY_VERTEX] = vertices
	buffers[Mesh.ARRAY_COLOR] = colors
	buffers[Mesh.ARRAY_INDEX] = coarse
