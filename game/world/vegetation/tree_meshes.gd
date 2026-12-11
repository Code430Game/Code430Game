class_name TreeMeshes
extends RefCounted
## Kit plants are centred at their base and one unit tall. World instances scale them to
## the pack's height and crown radius. The distant meshes keep the procedural silhouettes.

const KIT := preload("res://assets/vegetation/kit/models.gd")
const ARCHETYPES: PackedStringArray = ["broadleaf", "columnar", "conifer", "bush_round", "bush_low"]
const RATIO := {"broadleaf": 0.35, "columnar": 0.2, "conifer": 0.22, "bush_round": 0.6, "bush_low": 0.9}
const TRUNK := Color(0.32, 0.23, 0.16)
## Impostor canopy colours (sRGB): the area-weighted mean leaf colour of each archetype's kit
## models, so the switch at the LOD distance keeps the tree's colour (measured 2026-12-11).
const LEAF := {
	"broadleaf": Color(0.34, 0.41, 0.31),
	"columnar": Color(0.37, 0.43, 0.34),
	"conifer": Color(0.29, 0.38, 0.25),
	"bush_round": Color(0.29, 0.38, 0.25),
	"bush_low": Color(0.29, 0.38, 0.25),
}

static var _cache: Dictionary[String, ArrayMesh] = {}
static var _mesh_lock := Mutex.new()


class SeasonalBatch extends MultiMeshInstance3D:
	var dry: ArrayMesh
	var winter: ArrayMesh

	## Replace the shared mesh while keeping the instance buffer.
	func set_snow(snow: bool) -> void:
		var selected := winter if snow else dry
		if multimesh.mesh != selected:
			multimesh.mesh = selected


class PlantBatches extends Node3D:
	## Apply the current ground cover to the batches in this chunk.
	func set_snow(snow: bool) -> void:
		for child: SeasonalBatch in get_children():
			child.set_snow(snow)


## Ordered list of kit models that can represent this archetype.
static func models(archetype: String) -> Array:
	return KIT.ARCHETYPES[archetype]


## Selects a model without correlating it with the seed's raw parity or the plant's rotation.
static func variant_for_seed(archetype: String, seed: int) -> int:
	return hash(seed) % models(archetype).size()


## Radius enclosing the dry and snowy models before world scaling.
static func kit_radius(model: String) -> float:
	return KIT.RADII[model]


## Get the selected kit model or the archetype's procedural impostor.
static func mesh(archetype: String, lod: int, snow: bool = false, variant: int = 0) -> ArrayMesh:
	if lod == 0:
		return kit_mesh(models(archetype)[variant], snow)
	var key := "%s:%s" % [archetype, snow]
	_mesh_lock.lock()
	if not _cache.has(key):
		_cache[key] = _impostor(archetype, snow)
	var result := _cache[key]
	_mesh_lock.unlock()
	return result


## Get a shared one-surface kit mesh, retaining Godot's imported mesh LODs.
static func kit_mesh(model: String, snow: bool = false) -> ArrayMesh:
	var key := "%s:%s" % [model, snow]
	_mesh_lock.lock()
	if not _cache.has(key):
		var scene: PackedScene = KIT.SCENES[model][int(snow)]
		var state := scene.get_state()
		for node in range(state.get_node_count()):
			for prop in range(state.get_node_property_count(node)):
				if state.get_node_property_name(node, prop) == &"mesh":
					_cache[key] = state.get_node_property_value(node, prop) as ArrayMesh
	var result := _cache[key]
	_mesh_lock.unlock()
	return result


## True for ground shrubs, which skip shadow drawing.
static func is_bush(archetype: String) -> bool:
	return archetype.begins_with("bush")


## LOD1: the same shape at a few triangles: a four-sided canopy (a pyramid for conifers) on a
## three-sided trunk. Crossed quads read as flat cards in the middle distance.
static func _impostor(a: String, snow: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = RATIO[a]
	var leaf: Color = LEAF[a]
	if snow:
		leaf = leaf.lerp(Color(0.78, 0.76, 0.80), 0.65)
	match a:
		"conifer":
			_cylinder(st, 0.0, 0.25, 0.03, TRUNK, 3)
			_cone(st, 0.18, 1.0, r, leaf, 4)
		"columnar":
			_cylinder(st, 0.0, 0.3, 0.03, TRUNK, 3)
			_ellipsoid(st, Vector3(0, 0.62, 0), Vector3(r, 0.38, r), leaf, 4, 2)
		"broadleaf":
			_cylinder(st, 0.0, 0.5, 0.04, TRUNK, 3)
			_ellipsoid(st, Vector3(0, 0.66, 0), Vector3(r * 1.1, r * 0.9, r * 1.1), leaf, 4, 2)
		_:
			_ellipsoid(st, Vector3(0, 0.5, 0), Vector3(r, 0.5, r), leaf, 4, 2)
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	# Godot's front face winds clockwise seen from outside: (c - a) x (b - a) points out.
	for v: Vector3 in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)


static func _cylinder(st: SurfaceTool, y0: float, y1: float, radius: float, col: Color, sides: int) -> void:
	for k in range(sides):
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var p0 := Vector3(cos(a0) * radius, y0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, y0, sin(a1) * radius)
		var q0 := Vector3(p0.x, y1, p0.z)
		var q1 := Vector3(p1.x, y1, p1.z)
		_tri(st, p0, q0, q1, col)
		_tri(st, p0, q1, p1, col)


static func _cone(st: SurfaceTool, y0: float, y1: float, radius: float, col: Color, sides: int) -> void:
	var tip := Vector3(0, y1, 0)
	for k in range(sides):
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var p0 := Vector3(cos(a0) * radius, y0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, y0, sin(a1) * radius)
		_tri(st, p0, tip, p1, col)
		_tri(st, p0, p1, Vector3(0, y0, 0), col.darkened(0.2))  # underside


static func _ellipsoid(st: SurfaceTool, c: Vector3, rad: Vector3, col: Color, seg: int, rings: int) -> void:
	for i in range(rings):
		var t0 := PI * i / rings
		var t1 := PI * (i + 1) / rings
		for k in range(seg):
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			var p00 := c + Vector3(sin(t0) * cos(a0) * rad.x, cos(t0) * rad.y, sin(t0) * sin(a0) * rad.z)
			var p01 := c + Vector3(sin(t0) * cos(a1) * rad.x, cos(t0) * rad.y, sin(t0) * sin(a1) * rad.z)
			var p10 := c + Vector3(sin(t1) * cos(a0) * rad.x, cos(t1) * rad.y, sin(t1) * sin(a0) * rad.z)
			var p11 := c + Vector3(sin(t1) * cos(a1) * rad.x, cos(t1) * rad.y, sin(t1) * sin(a1) * rad.z)
			var shade := col.darkened(0.12 * float(i) / rings)
			if i > 0:
				_tri(st, p00, p01, p11, shade)
			if i < rings - 1:
				_tri(st, p00, p11, p10, shade)


## Count full-detail triangles in indexed kit meshes or the unindexed impostors.
static func triangles(m: ArrayMesh) -> int:
	var indices := m.surface_get_array_index_len(0)
	return (indices if indices > 0 else m.surface_get_array_len(0)) / 3
