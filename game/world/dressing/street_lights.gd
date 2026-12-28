class_name StreetLights
extends Node3D
## Street lights along the city's roads (add-street-lights-and-signals).
##
## Approach: each road edge of a lit class is walked along its right-hand curb (both curbs,
## staggered, on wide roads) every `lamp_spacing_m`, starting at a seeded offset so the same
## graph always gives the same lamps. A spot is dropped near a junction mouth, a crossing, a
## bus stop, a garage entrance, a tree trunk, another road, a building or water (the billboards'
## obstacle index), or too close to a lamp already placed; tunnels have their own lights. Lamps
## are grouped by 256 m chunk and drawn as MultiMeshes with visibility ranges (near and far
## lamp meshes, and the light pools on the ground). The luminaire glows and the pool lights the
## ground after dusk; on the high preset the nearest lamps also carry real omni lights. Which
## lamps are out or flicker comes from the tone, by a hash of each lamp's position.

const CONFIG_PATH := "res://world/dressing/street_lights_config.json"
const CHUNK_M := 256.0
const CLEAR_CELL_M := 16.0  # the lookup grid for crossings and bus stops
const POLE_W_M := 0.18
const LAMP_SHADER := preload("res://world/dressing/street_light.gdshader")
const POOL_SHADER := preload("res://world/dressing/street_light_pool.gdshader")
const REAL_REFRESH_S := 0.5
const NIGHT_MIN := 0.05
const POOL_BOX_H_M := 5.0  # a pool's box: tall enough for a sidewalk, a slope and a car beside the lamp
const POOL_BELOW_M := 2.0  # how far its box reaches below the lamp's foot

## One lamp: its base on the curb, its yaw (+Z toward the road), and its tone state.
class Lamp:
	extends RefCounted
	var base: Vector3
	var yaw: float
	var lamp_out: bool = false
	var flicker: bool = false
	var seed: float = 0.0

	## Where the luminaire hangs.
	func head(height_m: float, arm_m: float) -> Vector3:
		return base + Basis(Vector3.UP, yaw) * Vector3(0.0, height_m - 0.15, arm_m)


class Chunk:
	extends RefCounted
	var centre: Vector3
	var lamps: Array[Lamp] = []
	var meshes: Array[MultiMesh] = []  # near lamps, far lamps, pools: the same instances

var config: Dictionary = {}
var lamps: Array[Lamp] = []
var _chunks: Array[Chunk] = []
var _lights: Array[OmniLight3D] = []
var _since_real: float = 0.0
## Where to keep real lights near; when empty, the active camera.
var anchors: PackedVector3Array = PackedVector3Array()


## Loads the defaults from the config file once.
static func load_config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("StreetLights: cannot read %s" % CONFIG_PATH)
		return {}
	return parsed


## Places and draws the lamps of `graph`. `obstacles` (Billboards.obstacles_from_pack) may be
## null in tests; `real_lights` is the preset's number of real lamp lights; `shares` holds
## the tone's `lamps_out_share` and `lamps_flicker_share`.
func setup(graph: RoadGraph, junctions: Dictionary, obstacles: Billboards.Obstacles, real_lights: int, shares: Dictionary = {}, overrides: Dictionary = {}) -> void:
	config = load_config()
	config.merge(overrides, true)
	for c in get_children():
		c.queue_free()
	_chunks.clear()
	_lights.clear()
	lamps = place(graph, junctions, obstacles, config)
	apply_tone(shares)
	_build_chunks()
	set_real_lights(real_lights)


## Keeps `n` real lights for the nearest lit lamps (the preset's `street_light_real`), adding or
## freeing lights without placing the lamps again; the graphics menu calls it on a preset change.
func set_real_lights(n: int) -> void:
	n = maxi(n, 0)
	while _lights.size() > n:
		var gone: OmniLight3D = _lights.pop_back()
		remove_child(gone)
		gone.free()
	while _lights.size() < n:
		var l := OmniLight3D.new()
		l.name = "LampLight%d" % _lights.size()
		l.shadow_enabled = false
		l.omni_range = float(config["lamp_real_range_m"])
		l.light_color = Color(1.0, 0.86, 0.62)
		l.visible = false
		add_child(l)
		_lights.append(l)
	if is_inside_tree():
		update_real_lights()


## Number of real lights kept (lit or not).
func real_light_count() -> int:
	return _lights.size()


## The lamps along `graph`'s lit roads (see the file's approach).
static func place(graph: RoadGraph, junctions: Dictionary, obstacles: Billboards.Obstacles, cfg: Dictionary) -> Array[Lamp]:
	var out: Array[Lamp] = []
	var classes: Array = cfg["lamp_classes"]
	var spacing := float(cfg["lamp_spacing_m"])
	var back := float(cfg["lamp_curb_back_m"])
	var near := _keep_clear_grid(graph, cfg)
	var taken := {}  # Vector2i (cell of spacing / 2) -> Array[Vector2]
	for eid in graph.sorted_edge_ids():
		var e: RoadGraph.RoadEdge = graph.edges[eid]
		if not classes.has(e.road_class) or e.tunnel or e.profile == "tunnel" or e.polyline.size() < 2:
			continue
		var both := e.lanes_forward + e.lanes_backward >= int(cfg["lamp_both_sides_lanes"])
		var start := _end_clearance(graph, junctions, e, e.from_node, cfg)
		var stop := e.length_m - _end_clearance(graph, junctions, e, e.to_node, cfg)
		var first := float(absi(hash(eid)) % 1000) / 1000.0 * spacing
		for side: float in ([1.0, -1.0] if both else [1.0]):
			var s := start + fmod(first + (spacing * 0.5 if side < 0.0 else 0.0), spacing)
			while s <= stop:
				var lamp := _lamp_at(e, s, side, e.width_m * 0.5 + back)
				s += spacing
				if lamp == null:
					continue
				var p := Vector2(lamp.base.x, lamp.base.z)
				if not _clear(p, near, obstacles, cfg):
					continue
				if _near_taken(taken, p, spacing * 0.5):
					continue
				var cell := Vector2i(int(floor(p.x / spacing)), int(floor(p.y / spacing)))
				if not taken.has(cell):
					taken[cell] = []
				taken[cell].append(p)
				out.append(lamp)
	return out


## How far from `node_id` lamps keep off edge `e`: past the junction's trim and a margin where
## three or more roads meet, nothing where the road just carries on.
static func _end_clearance(graph: RoadGraph, junctions: Dictionary, e: RoadGraph.RoadEdge, node_id: String, cfg: Dictionary) -> float:
	if graph.degree(node_id) < 3:
		return 0.0
	var j: JunctionBuilder.Junction = junctions.get(node_id)
	var trim: float = j.trims.get(e.id, 6.0) if j != null else 6.0
	return trim + float(cfg["lamp_clear_junction_m"])


## The lamp `s` metres along `e`, `offset` from its centreline on `side` (1 right, -1 left of
## the edge's direction), facing the road; null past the polyline.
static func _lamp_at(e: RoadGraph.RoadEdge, s: float, side: float, offset: float) -> Lamp:
	var run := 0.0
	for i in range(e.polyline.size() - 1):
		var a := e.polyline[i]
		var b := e.polyline[i + 1]
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		if seg < 0.001:
			continue
		if run + seg >= s:
			var f := (s - run) / seg
			var p := a.lerp(b, f)
			var t := Vector2(b.x - a.x, b.z - a.z) / seg
			var r := Vector2(-t.y, t.x) * side
			var lamp := Lamp.new()
			lamp.base = Vector3(p.x + r.x * offset, p.y + 0.15, p.z + r.y * offset)
			var toward := -r
			lamp.yaw = atan2(toward.x, toward.y)
			return lamp
		run += seg
	return null


## What lamps keep off by distance, by grid cell: crossing segments and bus stops (a segment of
## no length), each [a, b, clearance] and filed under every cell its clearance reaches, so a
## lamp only measures against those in its own cell instead of every one on the map.
static func _keep_clear_grid(graph: RoadGraph, cfg: Dictionary) -> Dictionary:
	var grid := {}  # Vector2i -> Array of [Vector2 a, Vector2 b, float clear_m]
	var cross_m := float(cfg["lamp_clear_crossing_m"])
	for w in graph.pedestrian:
		if w.kind != "crossing" or w.covered:
			continue
		for i in range(w.polyline.size() - 1):
			_file_keep_clear(grid, Vector2(w.polyline[i].x, w.polyline[i].z), Vector2(w.polyline[i + 1].x, w.polyline[i + 1].z), cross_m)
	var stop_m := float(cfg["lamp_clear_bus_stop_m"])
	for stop: Dictionary in graph.bus_stops:
		var at: Vector3 = stop["position"]
		_file_keep_clear(grid, Vector2(at.x, at.z), Vector2(at.x, at.z), stop_m)
	return grid


static func _file_keep_clear(grid: Dictionary, a: Vector2, b: Vector2, clear_m: float) -> void:
	var box := Rect2(a, Vector2.ZERO).expand(b).grow(clear_m)
	var lo := _clear_cell(box.position)
	var hi := _clear_cell(box.end)
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var k := Vector2i(x, y)
			if not grid.has(k):
				grid[k] = []
			grid[k].append([a, b, clear_m])


static func _clear_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CLEAR_CELL_M)), int(floor(p.y / CLEAR_CELL_M)))


static func _clear(p: Vector2, near: Dictionary, obstacles: Billboards.Obstacles, cfg: Dictionary) -> bool:
	for item: Array in near.get(_clear_cell(p), []):
		if Geometry2D.get_closest_point_to_segment(p, item[0], item[1]).distance_to(p) < float(item[2]):
			return false
	if obstacles != null:
		if obstacles.blocked(p, float(cfg["lamp_clear_m"]), 0.0) != "":
			return false
		if obstacles.tree_blocked(p, p, p, -1e9, -1e9, float(cfg["lamp_clear_tree_m"]), 0.0) != "":
			return false
		if GarageBuilder.blocks_entrance(obstacles.garage_entrances, p, p, POLE_W_M):
			return false
	return true


static func _near_taken(taken: Dictionary, p: Vector2, min_m: float) -> bool:
	var spacing := min_m * 2.0
	var c := Vector2i(int(floor(p.x / spacing)), int(floor(p.y / spacing)))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for q: Vector2 in taken.get(c + Vector2i(dx, dz), []):
				if q.distance_to(p) < min_m:
					return true
	return false


## Marks lamps out or flickering by the tone's shares, the same lamps for every peer, and
## updates the drawn lamps.
func apply_tone(shares: Dictionary) -> void:
	var out_share := float(shares.get("lamps_out_share", 0.0))
	var flicker_share := float(shares.get("lamps_flicker_share", 0.0))
	for l in lamps:
		var key := Vector2i(roundi(l.base.x * 10.0), roundi(l.base.z * 10.0))
		var u := float(absi(hash(key)) % 10007) / 10007.0
		var v := float(absi(hash([key, 1])) % 10007) / 10007.0
		l.seed = v
		l.lamp_out = u < out_share
		l.flicker = not l.lamp_out and v < flicker_share
	for c in _chunks:
		for mm in c.meshes:
			for i in range(c.lamps.size()):
				mm.set_instance_custom_data(i, _custom(c.lamps[i]))


static func _custom(l: Lamp) -> Color:
	return Color(1.0 if l.lamp_out else 0.0, 1.0 if l.flicker else 0.0, l.seed, 0.0)


func _build_chunks() -> void:
	var groups := {}
	for l in lamps:
		var k := Vector2i(int(floor(l.base.x / CHUNK_M)), int(floor(l.base.z / CHUNK_M)))
		if not groups.has(k):
			groups[k] = []
		groups[k].append(l)
	var keys := groups.keys()
	keys.sort()
	var height := float(config["lamp_height_m"])
	var arm := float(config["lamp_arm_m"])
	var radius := float(config["lamp_pool_radius_m"])
	var near_mesh := lamp_mesh(height, arm, false)
	var far_mesh := lamp_mesh(height, arm, true)
	var pool := pool_mesh()
	for k: Vector2i in keys:
		var c := Chunk.new()
		c.centre = Vector3((k.x + 0.5) * CHUNK_M, 0.0, (k.y + 0.5) * CHUNK_M)
		for l: Lamp in groups[k]:
			c.lamps.append(l)
		var ts: Array[Transform3D] = []
		var pools: Array[Transform3D] = []
		for l in c.lamps:
			ts.append(Transform3D(Basis(Vector3.UP, l.yaw), l.base))
			var h := l.head(height, arm)
			# A box around the ground under the luminaire; the pool shader lights whatever
			# surface the camera sees inside it (road, raised sidewalk, a slope).
			pools.append(Transform3D(Basis().scaled(Vector3(radius * 2.0, POOL_BOX_H_M, radius * 2.0)), Vector3(h.x, l.base.y + POOL_BOX_H_M * 0.5 - POOL_BELOW_M, h.z)))
		c.meshes.append(_add(near_mesh, ts, 0.0, float(config["lamp_lod0_m"]), true))
		c.meshes.append(_add(far_mesh, ts, float(config["lamp_lod0_m"]), float(config["lamp_far_m"]), false))
		c.meshes.append(_add(pool, pools, 0.0, float(config["lamp_pool_range_m"]), false))
		for mm in c.meshes:
			for i in range(c.lamps.size()):
				mm.set_instance_custom_data(i, _custom(c.lamps[i]))
		_chunks.append(c)


func _add(mesh: Mesh, ts: Array[Transform3D], begin_m: float, end_m: float, shadows: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = ts.size()
	for i in range(ts.size()):
		mm.set_instance_transform(i, ts[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_begin = begin_m
	mmi.visibility_range_end = end_m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mm


## Number of chunks holding lamps.
func chunk_count() -> int:
	return _chunks.size()


## Number of real lights lit right now.
func real_lights_on() -> int:
	var n := 0
	for l in _lights:
		if l.visible:
			n += 1
	return n


func _process(delta: float) -> void:
	_since_real += delta
	if _since_real < REAL_REFRESH_S or _lights.is_empty():
		return
	_since_real = 0.0
	update_real_lights()


## Moves the real lights onto the nearest lit lamps (none by day).
func update_real_lights() -> void:
	var night := float(lamp_material().get_shader_parameter("night"))
	if night < NIGHT_MIN:
		for l in _lights:
			l.visible = false
		return
	var from := _focus()
	if from == Vector3.INF:
		return
	var pick := float(config["lamp_real_pick_m"])
	var height := float(config["lamp_height_m"])
	var arm := float(config["lamp_arm_m"])
	var near: Array = []
	for c in _chunks:
		if Vector2(c.centre.x - from.x, c.centre.z - from.z).length() > pick + CHUNK_M * 0.71:
			continue
		for l in c.lamps:
			if l.lamp_out or l.flicker:
				continue  # a flickering lamp's steady real light would light the street while it flickers
			var d := l.base.distance_to(from)
			if d <= pick:
				near.append([d, l])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in range(_lights.size()):
		var light := _lights[i]
		if i < near.size():
			var l: Lamp = near[i][1]
			light.global_position = l.head(height, arm) - Vector3.UP * 0.4
			light.light_energy = float(config["lamp_real_energy"]) * night
			light.visible = true
		else:
			light.visible = false


func _focus() -> Vector3:
	if not anchors.is_empty():
		return anchors[0]
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		return vp.get_camera_3d().global_position
	return Vector3.INF


static var _lamp_material: ShaderMaterial = null
static var _pool_material: ShaderMaterial = null


## The lamps' material; DayNight drives `night`.
static func lamp_material() -> ShaderMaterial:
	if _lamp_material == null:
		_lamp_material = ShaderMaterial.new()
		_lamp_material.shader = LAMP_SHADER
		_lamp_material.set_shader_parameter("night", 0.0)
		var cfg := load_config()
		_lamp_material.set_shader_parameter("glow_energy", float(cfg.get("lamp_glow_energy", 7.0)))
	return _lamp_material


## The light pools' material; DayNight drives `night`.
static func pool_material() -> ShaderMaterial:
	if _pool_material == null:
		_pool_material = ShaderMaterial.new()
		_pool_material.shader = POOL_SHADER
		_pool_material.render_priority = -1  # before the headlight beams, which it would blow out
		_pool_material.set_shader_parameter("night", 0.0)
		_pool_material.set_shader_parameter("below_m", POOL_BELOW_M)
		var cfg := load_config()
		_pool_material.set_shader_parameter("strength", float(cfg.get("lamp_pool_strength", 45.0)))
	return _pool_material


## Scales the lamps' glow and the pools' strength by the graphics preset's
## `street_light_glow` and `street_light_pool` (1 when missing): the deck preset is softer,
## because its upscaled glow pass blooms bright lamps into harsh blobs.
static func apply_preset(preset: Dictionary) -> void:
	var cfg := load_config()
	lamp_material().set_shader_parameter("glow_energy", float(cfg.get("lamp_glow_energy", 7.0)) * float(preset.get("street_light_glow", 1.0)))
	pool_material().set_shader_parameter("strength", float(cfg.get("lamp_pool_strength", 45.0)) * float(preset.get("street_light_pool", 1.0)))


## A lamp standing on its origin facing +Z: a pole `height_m` tall, an arm reaching `arm_m`
## toward the road and a luminaire whose underside glows. The far mesh drops the arm's brace.
static func lamp_mesh(height_m: float, arm_m: float, far: bool) -> ArrayMesh:
	var st := PropMeshes.begin()
	PropMeshes.box(st, Vector3(0.0, height_m * 0.5, 0.0), Vector3(POLE_W_M, height_m, POLE_W_M), 0, PackedStringArray(["+x", "-x", "+z", "-z", "+y"]))
	PropMeshes.box(st, Vector3(0.0, height_m - 0.05, arm_m * 0.5), Vector3(0.1, 0.1, arm_m), 0, PackedStringArray(["+x", "-x", "+y", "-y"]))
	if not far:
		PropMeshes.box(st, Vector3(0.0, height_m - 0.45, 0.35), Vector3(0.06, 0.06, 0.8), 0, PackedStringArray(["+x", "-x", "+y", "-y"]))  # brace
	var lum := Vector3(0.0, height_m - 0.12, arm_m)
	PropMeshes.box(st, lum, Vector3(0.36, 0.16, 0.72), 0, PackedStringArray(["+x", "-x", "+y", "+z", "-z"]))
	PropMeshes.box(st, lum, Vector3(0.36, 0.16, 0.72), 1, PackedStringArray(["-y"]))  # the glowing underside
	return PropMeshes.finish(st, lamp_material())


## A 1 m cube centred on its origin, for the light pools (scaled per lamp; see the pool shader).
static func pool_mesh() -> ArrayMesh:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cube.get_mesh_arrays())
	mesh.surface_set_material(0, pool_material())
	return mesh
