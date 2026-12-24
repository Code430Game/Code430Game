class_name ChunkStreamer
extends Node
## Streams map chunks around the players.
##
## Approach: every frame the chunks are ranked by distance to the anchors. Chunks within
## NEAR_RADIUS_M are wanted at the NEAR tier (full detail and collision), chunks within
## FAR_RADIUS_M at the FAR tier (distant meshes only), the rest not at all. Missing or
## under-built chunks are built nearest first on worker threads (meshes only, no scene tree
## or physics calls), then added on the main thread a few per frame, where collision is
## created. A NEAR chunk the players leave is downgraded in place; a chunk beyond the far
## radius is freed. build_now builds a ring synchronously so a spawn has ground under it.
## Ground guard: every chunk within GROUND_GUARD_M of a player's body gets its NEAR build and its
## collision at once, ahead of the queues, so a player never drives onto a drawn chunk that is not
## yet solid (the falls of #443, #440, #362, #330, all in a session's first minute at speed).
## The chunk worker builds the permanent facade mesh from its cached layout. Relief uses a
## worker slot after a near chunk lands and attaches under its own distance and upload budget.

const NEAR_RADIUS_M := 700.0
const NEAR_RELEASE_M := 900.0  # hysteresis: downgrade only past this
const FAR_RADIUS_M := 6500.0
const FAR_RELEASE_M := 7000.0
const SPAWN_RING_M := 300.0
## A chunk this close to a player's body is finished now (build and collision) if streaming has
## not got to it: about two seconds at highway speed, so it rarely fires twice for one chunk.
const GROUND_GUARD_M := 48.0
const BUILDS_IN_FLIGHT := 3
const ADDS_PER_FRAME := 1
## A streamed chunk lands in pieces: its node arrives empty, then its mesh instances a few
## per frame, followed by one trimesh and a bounded batch of porch boxes per frame. No single
## frame carries a whole chunk's GPU upload or collision install.
const MESHES_PER_FRAME := 2
const SHAPES_PER_FRAME := 1

var pack: MapPack
var world: Node3D
var road_result: RoadMeshBuilder.Result
## Positions chunks are kept around (the players). Set each frame by the scene.
var anchors: PackedVector3Array = PackedVector3Array()
## The players' bodies (no look-ahead points): the ground guard keeps the chunks under these
## solid. Once set, even empty (a lone helicopter high up), it is used as is; never set: the anchors.
var ground_anchors: PackedVector3Array = PackedVector3Array():
	set(value):
		ground_anchors = value
		_ground_anchors_set = true
var _ground_anchors_set := false
var use_glb: bool = false
var stats: Dictionary = {"built": 0, "freed": 0, "downgraded": 0, "failed": 0, "ground_guard": 0}
## Worst and smoothed main-thread costs per frame, in ms: adding a chunk node and creating
## collision shapes. Printed by the benchmark to tell streaming hitches from the rest.
var profile: Dictionary = {"add_max_ms": 0.0, "add_ema_ms": 0.0, "shape_max_ms": 0.0, "shape_ema_ms": 0.0, "slow_frames": 0}

## Cache and upload counters for this streaming run.
var facade_profile: Dictionary = {"hits": 0, "misses": 0, "attach_max_ms": 0.0,
	"tiling_max_ms": 0.0, "attach_over_budget": 0, "part_max_ms": 0.0, "part_max_name": "",
	"show_max_ms": 0.0}

var _entries: Dictionary = {}  # Vector2i -> terrain index entry
var _chunks: Dictionary = {}  # Vector2i -> {"node": Node3D, "tier": int}
var _pending: Dictionary = {}  # Vector2i -> {"task": int, "tier": int}
var _ready: Dictionary = {}  # Vector2i -> parts, built and waiting for the per-frame add cap
var _failed: Dictionary = {}  # Vector2i -> true
var _results: Dictionary = {}  # written by worker threads under _mutex
var _shape_queue: Array = []  # [body, triangle faces] pairs
var _box_queue: Array = []  # [body, box descriptors] pairs
var _mesh_queue: Array = []  # [[Node3D, Node, coord], ...] mesh instances still to add to their chunk
var _mutex := Mutex.new()
var _snow := false
var _facade_task: int = -1
var _facade_coord: Vector2i
var _facade_result: MapPack.FacadeLoad
var _facade_prepared: Array[FacadeTiler.RenderPart] = []
var _facade_staging: Array[FacadeTiler.RenderPart] = []
var _facade_install: Node3D
var _facade_empty: Dictionary[Vector2i, bool] = {}
## Build chunks on worker threads. Off under the headless (dummy) renderer, as in CI and the
## tests: its mesh storage is not thread-safe, and chunk tasks creating meshes at once
## corrupted it ("Attempting to initialize the wrong RID", "Parameter mem is null", and the
## occasional abort, exit 134, that followed). The real renderers are thread-safe.
var threaded: bool = DisplayServer.get_name() != "headless"


func setup(p: MapPack, w: Node3D) -> void:
	pack = p
	world = w
	road_result = pack.road_meshes
	_entries.clear()
	for entry in pack.terrain_index.get("chunks", []):
		_entries[Vector2i(int(entry["cx"]), int(entry["cz"]))] = entry
	# A set of districts builds its chunks: one district's cache doesn't know its neighbours.
	use_glb = pack.districts.is_empty() and GlbChunks.chunks_are_current(pack.pack_dir)
	if not use_glb and DirAccess.dir_exists_absolute(pack.pack_dir.path_join("chunks")):
		push_warning("ChunkStreamer: %s/chunks is stale or unverified; generating meshes" % pack.pack_dir)


## Changes the season of landed plants. Queued batches use this value when they attach.
func set_snow(snow: bool) -> void:
	if _snow == snow:
		return
	_snow = snow
	for chunk: Dictionary in _chunks.values():
		_apply_chunk_snow(chunk["node"])


func _apply_chunk_snow(node: Node3D) -> void:
	for child: Node in node.get_children():
		if child is TreeMeshes.PlantBatches:
			child.set_snow(_snow)


func _exit_tree() -> void:
	if _facade_task != -1:
		WorkerThreadPool.wait_for_task_completion(_facade_task)
		_facade_task = -1
	_facade_result = null
	_facade_prepared.clear()
	_discard_facade_stage()
	for coord in _pending.keys():
		WorkerThreadPool.wait_for_task_completion(_pending[coord]["task"])
	_pending.clear()
	_mutex.lock()
	for coord in _results.keys():
		if not _results[coord].is_empty():
			_results[coord]["node"].free()
	_results.clear()
	_mutex.unlock()
	for coord in _ready.keys():
		_ready[coord]["node"].free()
	_ready.clear()
	for item in _mesh_queue:
		if is_instance_valid(item[1]) and not (item[1] as Node).is_inside_tree():
			(item[1] as Node).free()
	_mesh_queue.clear()
	_shape_queue.clear()
	_box_queue.clear()


## Builds every chunk within `radius` of `position` at the NEAR tier and attaches its collision now.
## Returns the number built.
func build_now(position: Vector3, radius: float = SPAWN_RING_M) -> int:
	var built := 0
	for coord in _entries.keys():
		if _chunk_distance(coord, position) > radius:
			continue
		var current: Dictionary = _chunks.get(coord, {})
		if not current.is_empty() and int(current["tier"]) >= MapPack.Tier.NEAR:
			_finish_chunk_collision(current["node"])
			continue
		var parts := _build_parts(coord, MapPack.Tier.NEAR)
		if parts.is_empty():
			_failed[coord] = true
			continue
		parts["immediate"] = true  # the spawn ring needs ground under the car this frame
		_add_parts(coord, parts)
		_failed.erase(coord)
		built += 1
	return built


## Finishes every chunk within GROUND_GUARD_M of a player's body that is not yet solid: its
## queued collision now, or, if it has no NEAR build yet, a build now (a ready one if waiting).
## Streaming usually gets there first; this fires only when it has fallen behind (a session's
## first minute, at speed) and costs one frame's hitch instead of a fall. Counted in stats.
func _guard_ground() -> void:
	for a in (ground_anchors if _ground_anchors_set else anchors):
		for coord in coords_near(a, GROUND_GUARD_M):
			if not _entries.has(coord) or _failed.has(coord):
				continue
			var current: Dictionary = _chunks.get(coord, {})
			if not current.is_empty() and int(current["tier"]) >= MapPack.Tier.NEAR:
				if _finish_chunk_collision(current["node"]) > 0:
					stats["ground_guard"] += 1
				continue
			var parts: Dictionary = _ready.get(coord, {})
			_ready.erase(coord)
			if parts.is_empty() or int(parts["tier"]) < MapPack.Tier.NEAR:
				if not parts.is_empty():
					parts["node"].free()
				parts = _build_parts(coord, MapPack.Tier.NEAR)
			if parts.is_empty():
				_failed[coord] = true
				continue
			parts["immediate"] = true
			_add_parts(coord, parts)
			stats["ground_guard"] += 1


## Chunks whose square comes within `radius` of `p` (xz).
static func coords_near(p: Vector3, radius: float) -> Array[Vector2i]:
	var s := RoadGeometry.CHUNK_SIZE_M
	var out: Array[Vector2i] = []
	for cx in range(floori((p.x - radius) / s), floori((p.x + radius) / s) + 1):
		for cz in range(floori((p.z - radius) / s), floori((p.z + radius) / s) + 1):
			var nearest := Vector2(clampf(p.x, cx * s, (cx + 1) * s), clampf(p.z, cz * s, (cz + 1) * s))
			if nearest.distance_to(Vector2(p.x, p.z)) <= radius:
				out.append(Vector2i(cx, cz))
	return out


func _process(_delta: float) -> void:
	update()


## One streaming step: collect finished builds, add a few, retire and downgrade, schedule more.
func update() -> void:
	if pack == null or anchors.is_empty():
		return
	_collect_finished()
	var t0 := Time.get_ticks_usec()
	_guard_ground()
	_add_ready()
	var t1 := Time.get_ticks_usec()
	_create_queued_shapes()
	var t2 := Time.get_ticks_usec()
	_step_facade_install()
	_retire_and_downgrade()
	var used_facade_slot := _schedule_facade()
	_schedule_builds(1 if used_facade_slot or _facade_task != -1 else 0)
	var add_ms := float(t1 - t0) / 1000.0
	var shape_ms := float(t2 - t1) / 1000.0
	profile["add_max_ms"] = maxf(float(profile["add_max_ms"]), add_ms)
	profile["shape_max_ms"] = maxf(float(profile["shape_max_ms"]), shape_ms)
	profile["add_ema_ms"] = float(profile["add_ema_ms"]) * 0.98 + add_ms * 0.02
	profile["shape_ema_ms"] = float(profile["shape_ema_ms"]) * 0.98 + shape_ms * 0.02
	if add_ms + shape_ms > 8.0:
		profile["slow_frames"] = int(profile["slow_frames"]) + 1


## Number of chunks in the scene.
func chunk_count() -> int:
	return _chunks.size()


## Tier of a chunk in the scene, or Tier.NONE.
func tier_of(coord: Vector2i) -> int:
	var c: Dictionary = _chunks.get(coord, {})
	return int(c["tier"]) if not c.is_empty() else MapPack.Tier.NONE


## True while builds are in flight or waiting to be added.
func is_busy() -> bool:
	return (not _pending.is_empty() or not _ready.is_empty() or _facade_task != -1
		or not _facade_staging.is_empty())


func _wanted_tier(coord: Vector2i) -> int:
	var d := _distance_to_anchors(coord)
	if d <= NEAR_RADIUS_M:
		return MapPack.Tier.NEAR
	if d <= FAR_RADIUS_M:
		return MapPack.Tier.FAR
	return MapPack.Tier.NONE


## A second anchor ahead of a fast or high anchor (an aircraft, add-flyable-helicopter): `pos`
## moved along the horizontal `velocity` by `seconds` of travel plus `per_height` metres per
## metre of `height` above the ground (higher sees further), capped at `max_m` (the preset's
## `aircraft_lookahead_m`, small on deck). Standing still: `pos` itself.
static func look_ahead(pos: Vector3, velocity: Vector3, height: float, seconds: float, per_height: float, max_m: float) -> Vector3:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	if flat.length() < 0.5:
		return pos
	var reach := minf(flat.length() * seconds + maxf(height, 0.0) * per_height, max_m)
	return pos + flat.normalized() * reach


func _distance_to_anchors(coord: Vector2i) -> float:
	var best := INF
	for a in anchors:
		best = minf(best, _chunk_distance(coord, a))
	return best


static func _chunk_distance(coord: Vector2i, p: Vector3) -> float:
	var s := RoadGeometry.CHUNK_SIZE_M
	var centre := Vector2((coord.x + 0.5) * s, (coord.y + 0.5) * s)
	return centre.distance_to(Vector2(p.x, p.z))


func _schedule_builds(reserved_slots: int) -> void:
	var slots := BUILDS_IN_FLIGHT - reserved_slots
	if _pending.size() >= slots:
		return
	var candidates: Array = []
	for coord in _entries.keys():
		if _pending.has(coord) or _ready.has(coord) or _failed.has(coord):
			continue
		var wanted := _wanted_tier(coord)
		if wanted == MapPack.Tier.NONE or wanted <= tier_of(coord):
			continue
		candidates.append([_distance_to_anchors(coord), coord, wanted])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var built_now := 0
	for c in candidates:
		if _pending.size() >= slots or built_now >= slots:
			break
		var coord: Vector2i = c[1]
		var tier: int = c[2]
		if not threaded:
			var parts := _build_parts(coord, tier)
			if parts.is_empty():
				_failed[coord] = true
				stats["failed"] += 1
			else:
				_ready[coord] = parts
			built_now += 1
			continue
		var task := WorkerThreadPool.add_task(_build_task.bind(coord, tier), false, "chunk %s" % coord)
		_pending[coord] = {"task": task, "tier": tier}


func _facade_distance(coord: Vector2i) -> float:
	if not pack.facade_bounds.has(coord):
		return INF
	var bounds: Rect2 = pack.facade_bounds[coord]
	var distance := INF
	for anchor: Vector3 in anchors:
		var point := Vector2(anchor.x, anchor.z)
		distance = minf(distance, point.distance_to(point.clamp(bounds.position, bounds.end)))
	return distance


func _schedule_facade() -> bool:
	if _facade_task != -1 or not _facade_staging.is_empty() or _pending.size() >= BUILDS_IN_FLIGHT:
		return false
	var max_distance := FacadeTiler.stream_distance()
	var nearest := max_distance
	var coord := Vector2i.ZERO
	var target: Node3D
	for key: Vector2i in _chunks:
		if not pack.facade_bounds.has(key) or _facade_empty.has(key):
			continue
		if tier_of(key) < MapPack.Tier.NEAR:
			continue
		var node: Node3D = _chunks[key]["node"]
		if node.has_node("facade_kit") or not (node.has_node("buildings_lod0") or node.has_node("buildings_lod1")):
			continue
		var distance := _facade_distance(key)
		if distance <= nearest:
			nearest = distance
			coord = key
			target = node
	if target == null:
		return false
	_facade_coord = coord
	if threaded:
		_facade_task = WorkerThreadPool.add_task(_build_facade_task.bind(coord), false, "facade %s" % coord)
	else:
		_build_facade_task(coord)
		_begin_facade_install()
	return true


func _build_facade_task(coord: Vector2i) -> void:
	var result := pack.load_facade(coord)
	var parts := MapPack.facade_parts(result.layout)
	parts.reverse()
	_mutex.lock()
	_facade_result = result
	_facade_prepared = parts
	_mutex.unlock()


func _begin_facade_install() -> void:
	_mutex.lock()
	var result := _facade_result
	var visuals := _facade_prepared
	_facade_result = null
	_facade_prepared = []
	_mutex.unlock()
	if result == null:
		return
	# Normal chunk builds already counted this lookup. Record an unexpected detail miss.
	if not result.cache_hit:
		_record_facade_load(result)
	if visuals.is_empty():
		_facade_empty[_facade_coord] = true
		return
	if tier_of(_facade_coord) < MapPack.Tier.NEAR or _facade_distance(_facade_coord) > FacadeTiler.stream_distance():
		return
	var chunk: Node3D = _chunks[_facade_coord]["node"]
	_facade_staging = visuals
	_facade_install = Node3D.new()
	_facade_install.name = "facade_kit"
	_facade_install.hide()
	chunk.add_child(_facade_install)


func _step_facade_install(drain: bool = false) -> void:
	var start := Time.get_ticks_usec()
	var budget := FacadeTiler.attach_budget_usec()
	var had_work := not _facade_staging.is_empty()
	if _facade_task != -1 and WorkerThreadPool.is_task_completed(_facade_task):
		WorkerThreadPool.wait_for_task_completion(_facade_task)
		_facade_task = -1
		_begin_facade_install()
		had_work = true
	_install_facade_parts(start + budget, drain)
	if had_work and not drain:
		var elapsed := Time.get_ticks_usec() - start
		facade_profile["attach_max_ms"] = maxf(float(facade_profile["attach_max_ms"]), elapsed / 1000.0)
		if elapsed > budget:
			facade_profile["attach_over_budget"] += 1


func _install_facade_parts(deadline: int, drain: bool) -> void:
	if _facade_staging.is_empty():
		return
	if not is_instance_valid(_facade_install) or not _facade_install.is_inside_tree():
		_discard_facade_stage()
		return
	var limit := _facade_staging.size() if drain else int(FacadeTiler.CONFIG.data["attach_per_frame"])
	for i: int in range(mini(limit, _facade_staging.size())):
		if not drain and Time.get_ticks_usec() >= deadline:
			return
		var part: FacadeTiler.RenderPart = _facade_staging.pop_back()
		var part_start := Time.get_ticks_usec()
		var node := part.make_node()
		if node != null:
			_facade_install.add_child(node)
		var part_ms := (Time.get_ticks_usec() - part_start) / 1000.0
		if part_ms > float(facade_profile["part_max_ms"]):
			facade_profile["part_max_ms"] = part_ms
			facade_profile["part_max_name"] = part.name
	if _facade_staging.is_empty():
		var show_start := Time.get_ticks_usec()
		MapPack.show_facades(_facade_install.get_parent() as Node3D)
		_facade_install = null
		facade_profile["show_max_ms"] = maxf(float(facade_profile["show_max_ms"]),
			(Time.get_ticks_usec() - show_start) / 1000.0)


func _discard_facade_stage() -> void:
	_facade_staging.clear()
	_facade_install = null


func _build_task(coord: Vector2i, tier: int) -> void:
	var parts := _build_parts(coord, tier)
	_mutex.lock()
	_results[coord] = parts
	_mutex.unlock()


## Mesh-only build of one chunk at `tier` (thread-safe). Empty when the chunk cannot be built.
func _build_parts(coord: Vector2i, tier: int) -> Dictionary:
	var entry: Dictionary = _entries.get(coord, {})
	if entry.is_empty():
		return {}
	if use_glb:
		var cached := pack.cached_chunk_parts(coord, entry, tier)
		if not cached.is_empty():
			if tier >= MapPack.Tier.NEAR:
				MapPack.prepare_shapes(cached)
			return cached
	var heights := pack.terrain_heights(entry)
	if heights == null:
		return {}
	var parts := pack.build_chunk_meshes(coord, heights, road_result, tier)
	if tier >= MapPack.Tier.NEAR:
		MapPack.prepare_shapes(parts)
	return parts


func _collect_finished() -> void:
	for coord in _pending.keys():
		var p: Dictionary = _pending[coord]
		if not WorkerThreadPool.is_task_completed(p["task"]):
			continue
		WorkerThreadPool.wait_for_task_completion(p["task"])
		_mutex.lock()
		var parts: Dictionary = _results.get(coord, {})
		_results.erase(coord)
		_mutex.unlock()
		_pending.erase(coord)
		if parts.is_empty():
			if int(p["tier"]) > tier_of(coord):
				_failed[coord] = true
				stats["failed"] += 1
		else:
			_ready[coord] = parts


func _add_ready() -> void:
	var added := 0
	# Nearest first: builds finish in any order, and a far backlog must not hold up the chunk a
	# player is driving into.
	var order: Array = _ready.keys()
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance_to_anchors(a) < _distance_to_anchors(b))
	for coord: Vector2i in order:
		if added >= ADDS_PER_FRAME:
			break
		var parts: Dictionary = _ready[coord]
		_ready.erase(coord)
		if _land_ready(coord, parts):
			added += 1


func _land_ready(coord: Vector2i, parts: Dictionary) -> bool:
	# A synchronous build may have installed this tier or better while this build was queued.
	if int(parts["tier"]) <= tier_of(coord) or _wanted_tier(coord) == MapPack.Tier.NONE:
		parts["node"].free()
		return false
	_add_parts(coord, parts)
	return true


func _record_facade_load(result: MapPack.FacadeLoad) -> void:
	if result.cache_hit:
		facade_profile["hits"] += 1
	else:
		facade_profile["misses"] += 1
		facade_profile["tiling_max_ms"] = maxf(float(facade_profile["tiling_max_ms"]), result.tiling_usec / 1000.0)


func _add_parts(coord: Vector2i, parts: Dictionary) -> void:
	var facade_load: MapPack.FacadeLoad = parts.get("facade_load")
	if facade_load != null:
		_record_facade_load(facade_load)
	var old: Dictionary = _chunks.get(coord, {})
	if not old.is_empty() and old["node"] != null:
		world.remove_child(old["node"])
		old["node"].queue_free()
	var node: Node3D = parts["node"]
	if parts.get("immediate", false):
		_apply_chunk_snow(node)
		if int(parts["tier"]) >= MapPack.Tier.NEAR:
			MapPack.attach_collision(parts)
	else:
		# Land in pieces: detach the meshes and queue them, then the shapes.
		for child in node.get_children():
			node.remove_child(child)
			_mesh_queue.append([node, child, coord])
		if int(parts["tier"]) >= MapPack.Tier.NEAR:
			_queue_collision(parts)
	world.add_child(node)
	_chunks[coord] = {"node": node, "tier": int(parts["tier"])}
	stats["built"] += 1


## Adds an empty collision body now and queues its prepared shapes for the coming frames.
func _queue_collision(parts: Dictionary) -> void:
	var node: Node3D = parts["node"]
	var body := StaticBody3D.new()
	body.name = "collision"
	node.add_child(body)
	# Triangle lists come from the worker (prepare_shapes); the shapes are made here on the main
	# thread, a few per frame in _create_queued_shapes (the physics server is not thread-safe).
	var faces: Array = parts.get("shape_faces", [])
	if faces.is_empty():
		for m in parts["collision_meshes"]:
			if m != null and m.get_surface_count() > 0:
				faces.append(m.get_faces())
	for f in faces:
		_shape_queue.append([body, f])
	# A run of simple boxes is much cheaper to install than a terrain trimesh.
	var boxes: Array = parts.get("collision_boxes", [])
	var box_limit := int(HouseBuilder.CONFIG.data["collision_boxes_per_install"])
	for start: int in range(0, boxes.size(), box_limit):
		_box_queue.append([body, boxes.slice(start, start + box_limit)])
	if parts.get("water_mesh") != null:
		node.add_child(MapPack.build_water_floor(parts["water_mesh"]))


## Finishes collision for a placement target without draining unrelated streaming work.
## Returns the number of queued pieces it attached.
func _finish_chunk_collision(node: Node3D) -> int:
	var body := node.get_node_or_null("collision") as StaticBody3D
	if body == null:
		return 0
	var attached := 0
	for queue: Array in [_shape_queue, _box_queue]:
		for index: int in range(queue.size() - 1, -1, -1):
			var item: Array = queue[index]
			if not is_instance_valid(item[0]) or item[0] != body:
				continue
			queue.remove_at(index)
			_attach_shape(body, item[1])
			attached += 1
	return attached


static func _attach_shape(body: StaticBody3D, data: Variant) -> void:
	if data is Array:
		for box: Array in data:
			body.add_child(MapPack.shape_from_box(box))
	else:
		var shape := MapPack.shape_from_faces(data)
		if shape != null:
			body.add_child(shape)


func _create_queued_shapes() -> void:
	var added := 0
	while added < MESHES_PER_FRAME and not _mesh_queue.is_empty():
		var item: Array = _mesh_queue.pop_front()
		# Check before typing: assigning a freed chunk to a typed variable is itself an error
		# (a long jump, or flying fast, downgrades chunks with meshes still queued).
		if not is_instance_valid(item[0]) or not (item[0] as Node).is_inside_tree():
			if is_instance_valid(item[1]):
				(item[1] as Node).free()
			continue
		var parent: Node3D = item[0]
		var child: Node = item[1]
		if child is TreeMeshes.PlantBatches:
			if tier_of(item[2]) < MapPack.Tier.NEAR:
				if child.name != &"vegetation":
					child.free()
					continue
				MapPack.downgrade_chunk(child)
			child.set_snow(_snow)
		parent.add_child(child)
		added += 1
	if not _mesh_queue.is_empty():
		return  # meshes first, then collision
	_install_shapes(_shape_queue, SHAPES_PER_FRAME)
	_install_shapes(_box_queue, 1)


static func _install_shapes(queue: Array, limit: int) -> void:
	var made := 0
	while made < limit and not queue.is_empty():
		var item: Array = queue.pop_front()
		if not is_instance_valid(item[0]) or not (item[0] as Node).is_inside_tree():
			continue  # the chunk was freed or downgraded before its shapes arrived
		_attach_shape(item[0], item[1])
		made += 1


## Adds every built chunk and attaches every queued mesh and shape now (tests: they sit
## outside the tree until they land, which gdUnit counts as orphan nodes; play keeps spreading them over frames).
func flush() -> void:
	for coord in _ready.keys():  # built chunks waiting their turn are outside the tree too
		var parts: Dictionary = _ready[coord]
		_ready.erase(coord)
		_land_ready(coord, parts)
	while collision_pending() > 0:
		var before := collision_pending()
		_create_queued_shapes()
		if collision_pending() == before:
			break
	_step_facade_install(true)


## Shapes and meshes still waiting to be attached.
func collision_pending() -> int:
	return _shape_queue.size() + _box_queue.size() + _mesh_queue.size()


func _retire_and_downgrade() -> void:
	var release := FacadeTiler.stream_distance() + float(FacadeTiler.CONFIG.data["stream_release_m"])
	for coord in _chunks.keys():
		var c: Dictionary = _chunks[coord]
		var d := _distance_to_anchors(coord)
		if d > FAR_RELEASE_M:
			world.remove_child(c["node"])
			c["node"].queue_free()
			_chunks.erase(coord)
			stats["freed"] += 1
		elif int(c["tier"]) >= MapPack.Tier.NEAR and d > NEAR_RELEASE_M:
			MapPack.downgrade_chunk(c["node"])
			c["tier"] = MapPack.Tier.FAR
			stats["downgraded"] += 1
		elif (c["node"] as Node3D).has_node("facade_kit") and _facade_distance(coord) > release:
			MapPack.remove_facades(c["node"])
