class_name SignalHeads
extends Node3D
## Traffic signals and walk signals at signalised junctions, and stop signs at stop-controlled
## approaches (add-street-lights-and-signals).
##
## Approach: `SignalPlacement` says where each mast, arm, head and walk signal stands. They are
## grouped by the 256 m chunk their pole stands in, and each chunk draws its poles, arms, heads
## and walk signals as a few MultiMeshes with visibility ranges (a near and a far mesh for the
## heads), so far chunks cost nothing. A head's lit lens is its instance custom data, written
## a few times a second for the chunks near a player only; `signal_head.gdshader` lights it.

const Signals := preload("res://world/traffic/signal_controller.gd")
const CHUNK_M := 256.0
const POLE_W_M := 0.2
const ARM_T_M := 0.14
const REFRESH_S := 0.2
const DEFAULTS := {
	"signal_refresh_m": 450.0,
	"signal_lod0_m": 160.0,
	"signal_far_m": 600.0,
}
const HEAD_DAY_ENERGY := 1.1  # a lit lens reads in daylight under its visor, without washing out to white
const HEAD_NIGHT_ENERGY := 2.2
# Lens ids in the head mesh (signal_head.gdshader).
const LENS_RED := 1
const LENS_AMBER := 2
const LENS_GREEN := 3
const LENS_WALK := 4
const LENS_HAND := 5
const LENS_ANY := 7
const PART_BODY := 8  # the painted body (yellow; grey on the square style)
# Head styles, picked by the tone (`world.signal_style`).
const STYLE_ROUND := "round"
const STYLE_SQUARE := "square"
const ROUND_BODY := Vector3(0.42, 1.08, 0.24)  # one piece, no separate backplate
const LIGHT_LENS := {
	Signals.Light.GREEN: LENS_GREEN,
	Signals.Light.AMBER: LENS_AMBER,
	Signals.Light.RED: LENS_RED,
}

## One chunk's signals: its MultiMeshes and what each head instance shows.
class Chunk:
	extends RefCounted
	var centre: Vector3
	var heads: Array[MultiMesh] = []  # near and far: the same instances
	var walks: Array[MultiMesh] = []
	var head_nodes: Array[MultiMeshInstance3D] = []  # what draws `heads`, in the same order
	var walk_nodes: Array[MultiMeshInstance3D] = []
	var head_at: Array[Transform3D] = []
	var walk_at: Array[Transform3D] = []
	var head_src: Array = []  # [node id, edge id] per head instance
	var walk_src: Array = []  # [node id, phase] per walk instance
	var head_data: PackedColorArray = PackedColorArray()  # what was last written (a headless server keeps none)
	var walk_data: PackedColorArray = PackedColorArray()

var _signals: Signals
var _chunks: Array[Chunk] = []
var _approach_count: int = 0
var _head_count: int = 0
var _walk_count: int = 0
var _sign_poles: MultiMeshInstance3D
var _signs: MultiMeshInstance3D
var _sign_count: int = 0
var _since_refresh: float = 0.0
var _cfg: Dictionary = {}
var _style: String = STYLE_ROUND
## Where players are, for which chunks to refresh; when empty, the parent's anchors or the
## active camera.
var anchors: PackedVector3Array = PackedVector3Array()


## Builds every signalised junction's masts and walk signals, and a stop sign at each
## stop-controlled approach. `config` may override `SignalPlacement.DEFAULTS` and `DEFAULTS`.
func setup(graph: RoadGraph, junctions: Dictionary, signals: Signals, config: Dictionary = {}) -> void:
	_signals = signals
	_cfg = DEFAULTS.duplicate()
	_cfg.merge(config, true)
	for c in get_children():
		c.queue_free()
	_chunks.clear()
	_head_count = 0
	var masts := SignalPlacement.masts(graph, junctions, signals, config)
	var walks := SignalPlacement.walk_heads(graph, junctions, signals, config)
	SignalPlacement.share_poles(walks, masts, config)
	var approaches := {}
	for m in masts:
		approaches["%s|%s" % [m.node_id, m.edge_id]] = true
		_head_count += m.heads.size()
	_approach_count = approaches.size()
	_walk_count = walks.size()
	_build_chunks(masts, walks)
	_build_signs(graph, junctions, signals)
	_refresh(true)


func _build_chunks(masts: Array[SignalPlacement.Mast], walks: Array[SignalPlacement.WalkHead]) -> void:
	var groups := {}  # Vector2i -> {"masts": [], "walks": []}
	for m in masts:
		var k := _chunk_of(m.base)
		if not groups.has(k):
			groups[k] = {"masts": [], "walks": []}
		groups[k]["masts"].append(m)
	for w in walks:
		var k := _chunk_of(w.base)
		if not groups.has(k):
			groups[k] = {"masts": [], "walks": []}
		groups[k]["walks"].append(w)
	var keys := groups.keys()
	keys.sort()
	var lod0 := float(_cfg["signal_lod0_m"])
	var far := float(_cfg["signal_far_m"])
	for k: Vector2i in keys:
		var chunk := Chunk.new()
		chunk.centre = Vector3((k.x + 0.5) * CHUNK_M, 0.0, (k.y + 0.5) * CHUNK_M)
		var poles: Array[Transform3D] = []
		var arms: Array[Transform3D] = []
		var heads: Array[Transform3D] = []
		for m: SignalPlacement.Mast in groups[k]["masts"]:
			var top := (m.arm_y - m.base.y + 0.35) if m.arm_m > 0.0 else (m.heads[0].y - m.base.y + 0.6)
			poles.append(Transform3D(Basis().scaled(Vector3(1.0, top, 1.0)), m.base))
			if m.arm_m > 0.0:
				var x := m.across.normalized()
				var b := Basis(x * m.arm_m, Vector3.UP, x.cross(Vector3.UP))  # the arm mesh is 1 m along x
				arms.append(Transform3D(b, Vector3(m.base.x, m.arm_y, m.base.z) + x * m.arm_m * 0.5))
			for h in m.heads:
				heads.append(Transform3D(Basis(Vector3.UP, m.yaw), h))
				chunk.head_src.append([m.node_id, m.edge_id])
		var walk_t: Array[Transform3D] = []
		for w: SignalPlacement.WalkHead in groups[k]["walks"]:
			if w.own_pole:
				poles.append(Transform3D(Basis().scaled(Vector3(1.0, w.at.y - w.base.y + 0.3, 1.0)), w.base))
			walk_t.append(Transform3D(Basis(Vector3.UP, w.yaw), w.at))
			chunk.walk_src.append([w.node_id, w.phase])
		_add(_multimesh(pole_mesh(), poles, false), 0.0, far)
		if not arms.is_empty():
			_add(_multimesh(arm_mesh(), arms, false), 0.0, far)
		chunk.head_at = heads
		chunk.walk_at = walk_t
		if not heads.is_empty():
			chunk.head_nodes = [_add(null, 0.0, lod0), _add(null, lod0, far)]
		if not walk_t.is_empty():
			chunk.walk_nodes = [_add(null, 0.0, lod0), _add(null, lod0, far)]
		_draw_style(chunk)
		_chunks.append(chunk)


## Switches every head and walk signal to `style` (STYLE_ROUND or STYLE_SQUARE; anything else
## is round), keeping what each shows. The tone picks it (`world.signal_style`).
func set_style(style: String) -> void:
	var wanted := STYLE_SQUARE if style == STYLE_SQUARE else STYLE_ROUND
	if wanted == _style:
		return
	_style = wanted
	for c in _chunks:
		_draw_style(c)
	_refresh(true)


## Gives the chunk's heads and walk signals new multimeshes in the current style. Swapping the
## mesh of a multimesh in the frame it was filled zeroes its transforms on the GPU (every head
## vanished when a game started in the square style), so a style never reuses one.
func _draw_style(c: Chunk) -> void:
	c.heads.clear()
	c.walks.clear()
	if not c.head_nodes.is_empty():
		c.heads = [_multimesh(head_mesh(_style), c.head_at, true), _multimesh(head_far_mesh(_style), c.head_at, true)]
	if not c.walk_nodes.is_empty():
		c.walks = [_multimesh(walk_mesh(_style), c.walk_at, true), _multimesh(walk_far_mesh(_style), c.walk_at, true)]
	for i in range(c.head_nodes.size()):
		c.head_nodes[i].multimesh = c.heads[i]
	for i in range(c.walk_nodes.size()):
		c.walk_nodes[i].multimesh = c.walks[i]


## The heads' style now.
func style() -> String:
	return _style


static func _chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / CHUNK_M)), int(floor(p.z / CHUNK_M)))


## Adds a MultiMesh drawn from `begin_m` to `end_m` from the camera; returns the MultiMesh.
func _add(mm: MultiMesh, begin_m: float, end_m: float) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_begin = begin_m
	mmi.visibility_range_end = end_m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if begin_m == 0.0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


static func _multimesh(mesh: Mesh, transforms: Array[Transform3D], custom: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		if custom:
			mm.set_instance_custom_data(i, Color(float(LENS_RED) / 10.0, 0.0, 0.0, 0.0))
	return mm


## Stop signs: a post and a red octagon at the right-hand corner of each stop-controlled approach.
func _build_signs(graph: RoadGraph, junctions: Dictionary, signals: Signals) -> void:
	var sign_transforms: Array[Transform3D] = []
	for nid in graph.sorted_node_ids():
		if graph.degree(nid) < 3 or signals.is_signalised(nid):
			continue
		var node: RoadGraph.RoadNode = graph.nodes[nid]
		var j: JunctionBuilder.Junction = junctions.get(nid)
		for eid in graph.incident(nid):
			var e: RoadGraph.RoadEdge = graph.edges[eid]
			if not (e.to_node == nid or not e.oneway):
				continue
			if graph.approach_control(e, nid) == "stop":
				sign_transforms.append(_approach_transform(graph, node, j, e))
	_sign_poles = _sign_multimesh(_sign_pole_mesh(), sign_transforms, Vector3(0.0, 1.1, 0.0))
	_signs = _sign_multimesh(_sign_mesh(), sign_transforms, Vector3(0.0, 2.2, 0.0))
	_sign_count = sign_transforms.size()
	add_child(_sign_poles)
	add_child(_signs)


## Transform at the right-hand corner of an approach, facing the cars coming in.
static func _approach_transform(graph: RoadGraph, node: RoadGraph.RoadNode, j: JunctionBuilder.Junction, e: RoadGraph.RoadEdge) -> Transform3D:
	var out_dir := graph.direction_from(e, node.id)  # from the node into the edge
	var travel := -out_dir  # how traffic approaches the node
	var right := Vector2(-travel.y, travel.x)
	var trim: float = j.trims.get(e.id, 6.0) if j != null else 6.0
	var end := graph.end_point(e, node.id)  # beside the node on an offset arm of a merged junction
	var base2 := Vector2(end.x, end.z) + out_dir * trim + right * (e.width_m * 0.5 + SignalPlacement.CORNER_OUT_M)
	var base := Vector3(base2.x, node.position.y, base2.y)
	var facing := Basis.looking_at(Vector3(out_dir.x, 0.0, out_dir.y), Vector3.UP)
	return Transform3D(facing, base)


static func _sign_multimesh(mesh: Mesh, transforms: Array[Transform3D], lift: Vector3) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i].translated_local(lift))
	mmi.multimesh = mm
	# No visibility range: the range is measured to the centre of the whole multimesh's
	# bounding box, so signs vanished more than 400 m from the middle of the city.
	return mmi


## Number of stop signs placed.
func sign_count() -> int:
	return _sign_count


## Number of signalised approaches.
func count() -> int:
	return _approach_count


## Number of signal heads (one per incoming lane under a mast arm, one per post).
func head_count() -> int:
	return _head_count


## Number of walk signals.
func walk_count() -> int:
	return _walk_count


## Number of chunks holding signals.
func chunk_count() -> int:
	return _chunks.size()


## What each head and walk signal of chunk `i` shows: [head states, walk states], each state
## [lens, flashing].
func chunk_state(i: int) -> Array:
	var c := _chunks[i]
	var hs: Array = []
	for src: Array in c.head_src:
		hs.append([LIGHT_LENS[_signals.light(src[0], src[1])], false])
	var ws: Array = []
	for src: Array in c.walk_src:
		if int(src[1]) == SignalPlacement.NO_WALK:
			ws.append([LENS_HAND, false])
		else:
			ws.append(walk_lens(_signals.light_for_phase(src[0], src[1])))
	return [hs, ws]


## The walk signal for the light of the traffic running alongside: walk on green, a flashing
## hand on amber, a steady hand on red. [lens, flashing].
static func walk_lens(parallel_light: int) -> Array:
	if parallel_light == Signals.Light.GREEN:
		return [LENS_WALK, false]
	if parallel_light == Signals.Light.AMBER:
		return [LENS_HAND, true]
	return [LENS_HAND, false]


## The custom data last written for head `i` of chunk `chunk`.
func head_custom(chunk: int, i: int) -> Color:
	return _chunks[chunk].head_data[i]


## The custom data last written for walk signal `i` of chunk `chunk`.
func walk_custom(chunk: int, i: int) -> Color:
	return _chunks[chunk].walk_data[i]


## The source of head `i` of chunk `chunk`: [node id, edge id].
func head_source(chunk: int, i: int) -> Array:
	return _chunks[chunk].head_src[i]


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh >= REFRESH_S:
		_since_refresh = 0.0
		_refresh(false)


## Writes each head's lit lens, for the chunks near a player (all of them when `all`).
func _refresh(all: bool) -> void:
	if _signals == null:
		return
	var near := _near_points()
	# Every chunk whose far heads can still be drawn: the far range, plus the chunk's half
	# diagonal and an arm's reach (a head may hang off its pole's chunk).
	var reach := maxf(float(_cfg["signal_refresh_m"]), float(_cfg["signal_far_m"])) + CHUNK_M * 0.71 + float(_cfg.get("signal_arm_max_m", 12.0))
	for i in range(_chunks.size()):
		var c := _chunks[i]
		if not all and not _any_within(near, c.centre, reach):
			continue
		var state := chunk_state(i)
		c.head_data.resize(c.head_src.size())
		c.walk_data.resize(c.walk_src.size())
		for k in range(c.head_src.size()):
			var s: Array = state[0][k]
			c.head_data[k] = Color(float(s[0]) / 10.0, 1.0 if s[1] else 0.0, 0.0, 0.0)
		for k in range(c.walk_src.size()):
			var s: Array = state[1][k]
			c.walk_data[k] = Color(float(s[0]) / 10.0, 1.0 if s[1] else 0.0, 0.0, 0.0)
		for mm in c.heads:
			for k in range(c.head_data.size()):
				mm.set_instance_custom_data(k, c.head_data[k])
		for mm in c.walks:
			for k in range(c.walk_data.size()):
				mm.set_instance_custom_data(k, c.walk_data[k])


func _near_points() -> PackedVector3Array:
	if not anchors.is_empty():
		return anchors
	var parent := get_parent()
	if parent != null:
		var pa: Variant = parent.get("anchors")
		if pa is PackedVector3Array and not (pa as PackedVector3Array).is_empty():
			return pa
	var out := PackedVector3Array()
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		out.append(vp.get_camera_3d().global_position)
	return out


static func _any_within(points: PackedVector3Array, at: Vector3, reach: float) -> bool:
	for p in points:
		if Vector2(p.x - at.x, p.z - at.z).length() <= reach:
			return true
	return false


static var _head_material: ShaderMaterial = null
static var _meshes: Dictionary = {}  # "<part>|<style>" -> ArrayMesh


## Shared head material: the lit lens glows in its own colour, brighter after dusk. DayNight
## drives `night`.
static func head_material() -> ShaderMaterial:
	if _head_material == null:
		_head_material = ShaderMaterial.new()
		_head_material.shader = load("res://world/traffic/signal_head.gdshader")
		_head_material.set_shader_parameter("day_energy", HEAD_DAY_ENERGY)
		_head_material.set_shader_parameter("night_energy", HEAD_NIGHT_ENERGY)
		_head_material.set_shader_parameter("night", 0.0)
	return _head_material


static var _metal: StandardMaterial3D = null


## The poles' and arms' dull aluminium.
static func metal_material() -> StandardMaterial3D:
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.albedo_color = Color(0.56, 0.57, 0.58)  # dull aluminium
		_metal.roughness = 0.65
		_metal.metallic = 0.3
	return _metal


## A pole 1 m tall standing on its origin (scaled up per instance).
static func pole_mesh() -> ArrayMesh:
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3(0.0, 0.5, 0.0), Vector3(POLE_W_M, 1.0, POLE_W_M), 0, PackedStringArray(["+x", "-x", "+z", "-z", "+y"]))
	return PropMeshes.finish(st, metal_material())


## An arm 1 m long along x centred on its origin (scaled to length per instance).
static func arm_mesh() -> ArrayMesh:
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3.ZERO, Vector3(1.0, ARM_T_M, ARM_T_M), 0, PackedStringArray(["+y", "-y", "+z", "-z"]))
	return PropMeshes.finish(st, metal_material())


## A three-lens head facing +Z (toward the drivers), in `style`: STYLE_ROUND is a one-piece
## yellow body with round red over amber over green lenses under cutaway visors; STYLE_SQUARE
## is a slim light housing with square LED lenses (the green an arrow) under flat shades
## with rounded side wings.
static func head_mesh(style: String = STYLE_ROUND) -> ArrayMesh:
	var key := "head|" + style
	if _meshes.has(key):
		return _meshes[key]
	var st := PropMeshes.begin()
	var lenses := [LENS_RED, LENS_AMBER, LENS_GREEN]
	if style == STYLE_SQUARE:
		PropMeshes.box(st, Vector3.ZERO, Vector3(0.32, 0.94, 0.12), 0, PackedStringArray(), 1.0)
		for i in range(3):
			var y := 0.3 - 0.3 * i
			PropMeshes.box(st, Vector3(0.0, y, 0.065), Vector3(0.26, 0.26, 0.01), lenses[i], PackedStringArray(["+z"]), 1.0)
			PropMeshes.box(st, Vector3(0.0, y + 0.145, 0.125), Vector3(0.3, 0.012, 0.13), 0, PackedStringArray(["+y", "-y", "+z"]), 1.0)  # shade
			for side: float in [-1.0, 1.0]:
				PropMeshes.wing(st, Vector3(side * 0.15, y + 0.145, 0.06), 0.13, 0.22, 0, 1.0)
	else:
		PropMeshes.box(st, Vector3.ZERO, ROUND_BODY, PART_BODY)
		for i in range(3):
			var y := 0.32 - 0.32 * i
			PropMeshes.disc(st, Vector3(0.0, y, 0.123), 0.135, lenses[i])
			PropMeshes.hood(st, Vector3(0.0, y, 0.12), 0.14, 0.2, PART_BODY, 0, -30.0, 210.0)  # cutaway visor, dark inside
	_meshes[key] = PropMeshes.finish(st, head_material())
	return _meshes[key]


## The far head in `style`: the housing, its front showing the lit colour.
static func head_far_mesh(style: String = STYLE_ROUND) -> ArrayMesh:
	var key := "head_far|" + style
	if _meshes.has(key):
		return _meshes[key]
	var size := Vector3(0.32, 0.94, 0.12) if style == STYLE_SQUARE else ROUND_BODY
	var flag := 1.0 if style == STYLE_SQUARE else 0.0
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3.ZERO, size, PART_BODY, PackedStringArray(["+x", "-x", "+y", "-y", "-z"]), flag)
	PropMeshes.box(st, Vector3.ZERO, size, LENS_ANY, PackedStringArray(["+z"]), flag)
	_meshes[key] = PropMeshes.finish(st, head_material())
	return _meshes[key]


## A walk signal facing +Z in `style`: a box with the hand over the walking figure (LED dots on
## the modern style).
static func walk_mesh(style: String = STYLE_ROUND) -> ArrayMesh:
	var key := "walk|" + style
	if _meshes.has(key):
		return _meshes[key]
	var flag := 1.0 if style == STYLE_SQUARE else 0.0
	var depth := 0.12 if style == STYLE_SQUARE else 0.22
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3.ZERO, Vector3(0.36, 0.6, depth), PART_BODY, PackedStringArray(), flag)
	PropMeshes.box(st, Vector3(0.0, 0.13, depth * 0.5 + 0.005), Vector3(0.26, 0.24, 0.01), LENS_HAND, PackedStringArray(["+z"]), flag)
	PropMeshes.box(st, Vector3(0.0, -0.14, depth * 0.5 + 0.005), Vector3(0.26, 0.24, 0.01), LENS_WALK, PackedStringArray(["+z"]), flag)
	_meshes[key] = PropMeshes.finish(st, head_material())
	return _meshes[key]


## The far walk signal in `style`: the box, its front showing the lit colour.
static func walk_far_mesh(style: String = STYLE_ROUND) -> ArrayMesh:
	var key := "walk_far|" + style
	if _meshes.has(key):
		return _meshes[key]
	var flag := 1.0 if style == STYLE_SQUARE else 0.0
	var size := Vector3(0.36, 0.6, 0.12 if style == STYLE_SQUARE else 0.22)
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3.ZERO, size, PART_BODY, PackedStringArray(["+x", "-x", "+y", "-y", "-z"]), flag)
	PropMeshes.box(st, Vector3.ZERO, size, LENS_ANY, PackedStringArray(["+z"]), flag)
	_meshes[key] = PropMeshes.finish(st, head_material())
	return _meshes[key]


static func _sign_pole_mesh() -> Mesh:
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 2.2, 0.08)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.5, 0.52)
	box.material = m
	return box


static func _sign_mesh() -> Mesh:
	var octagon := CylinderMesh.new()
	octagon.radial_segments = 8
	octagon.top_radius = 0.38
	octagon.bottom_radius = 0.38
	octagon.height = 0.04
	octagon.rings = 1
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.08, 0.08)
	m.roughness = 0.5
	# A cylinder stands on its y axis; lay it on its side so the face points along z.
	var mesh := ArrayMesh.new()
	var arrays := octagon.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var rot := Basis(Vector3.RIGHT, PI * 0.5)
	for i in range(verts.size()):
		verts[i] = rot * verts[i]
		normals[i] = rot * normals[i]
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, m)
	return mesh
