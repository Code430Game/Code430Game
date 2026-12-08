class_name WorldOccupancy
extends RefCounted
## Indexes ground footprints in the cells they touch, then filters candidates by exact distance.

const CELL_RETENTION_FRAMES := 600
const CONFIG_PATH := "res://core/occupancy/occupancy_config.json"
enum Kind {
	PLAYER_CAR = 1, PLAYER_FOOT = 2, TRAFFIC = 4, TRAFFIC_LOOSE = 8,
	PEDESTRIAN = 16, OFFICER = 32, GANG = 64, EMERGENCY = 128,
	POLICE_CAR = 256, GANG_CAR = 512,
}


const PLAYER_KINDS := Kind.PLAYER_CAR | Kind.PLAYER_FOOT
const PEDESTRIAN_STOP_KINDS := PLAYER_KINDS | Kind.EMERGENCY


class ObstacleFootprint:
	var centre: Vector3
	var right := Vector2.RIGHT
	var forward := Vector2.DOWN
	var half_size: Vector2
	var height: Vector2
	var radius: float = 0.0
	var kind: int
	var velocity: Vector3
	var source: Object
	var on_crossing: bool


class Cell:
	var frame: int
	var count: int
	var kinds: int
	var indices: Array[int] = []


class VehicleBounds:
	var shape_node: CollisionShape3D
	var shape: Shape3D
	var bounds: AABB


var cell_m: float
var person_radius_m: float
var person_height_m: float
var car_width_m: float
var car_length_m: float
var debug: bool
var entries_added: int
var cells_touched: int
var cells_visited: int
var query_calls: int
var candidates_tested: int
var cost_usec: int
## Time the grid's own work into cost_usec (the benchmark and budget tests set this).
var measure_cost: bool
var _entries: Array[ObstacleFootprint] = []
var _pool: Array[ObstacleFootprint] = []
var _cells: Dictionary[int, Cell] = {}
var _frame: int
var _vehicle_bounds: Dictionary[int, VehicleBounds] = {}
var _player_bounds: Rect2
var _pedestrian_stop_bounds: Rect2
var _has_player: bool
var _has_pedestrian_stop: bool
var _seen := PackedInt32Array()
var _previous_positions: Dictionary[int, Vector3] = {}
var _positions: Dictionary[int, Vector3] = {}
var _delta: float


func _init() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	cell_m = float(config["cell_m"])
	person_radius_m = float(config["person_radius_m"])
	person_height_m = float(config["person_height_m"])
	car_width_m = float(config["car_width_m"])
	car_length_m = float(config["car_length_m"])
	debug = bool(config["debug"])


## Clears the frame and recycles its cell buckets.
func begin_frame(delta: float = 0.0) -> void:
	var start := Time.get_ticks_usec() if measure_cost else 0
	var spare := _previous_positions
	_previous_positions = _positions
	_positions = spare
	_positions.clear()
	_delta = delta
	_frame += 1
	if _frame % CELL_RETENTION_FRAMES == 0:
		for key in _cells.keys():
			if _cells[key].frame <= _frame - CELL_RETENTION_FRAMES:
				_cells.erase(key)
	_has_player = false
	_has_pedestrian_stop = false
	for index in range(entries_added):
		if index < _pool.size() and _entries[index] == _pool[index]:
			_pool[index].source = null
		_entries[index] = null
	entries_added = 0
	cells_touched = 0
	cells_visited = 0
	query_calls = 0
	candidates_tested = 0
	cost_usec = Time.get_ticks_usec() - start if measure_cost else 0


func _cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / cell_m), floori(point.y / cell_m))


static func _cell_key(x: int, z: int) -> int:
	return (x << 32) | (z & 0xffffffff)


## Returns a footprint to fill and immediately register with add.
func acquire() -> ObstacleFootprint:
	if entries_added >= _pool.size():
		_pool.resize(entries_added + 1)
	var footprint := _pool[entries_added]
	if footprint == null:
		footprint = ObstacleFootprint.new()
		_pool[entries_added] = footprint
	footprint.radius = 0.0
	footprint.velocity = Vector3.ZERO
	footprint.on_crossing = false
	return footprint


## Registers a footprint in each cell its bounds touch.
func add(footprint: ObstacleFootprint) -> void:
	var start := Time.get_ticks_usec() if measure_cost else 0
	_add(footprint)
	if measure_cost:
		cost_usec += Time.get_ticks_usec() - start


func _add(footprint: ObstacleFootprint) -> void:
	if debug:
		assert(footprint.kind != 0 and footprint.centre.is_finite())
		assert(footprint.half_size.x >= 0.0 and footprint.half_size.y >= 0.0)
		assert(footprint.height.x <= footprint.height.y)
	var index := entries_added
	if index == _entries.size():
		_entries.append(footprint)
		_seen.append(0)
	else:
		_entries[index] = footprint
		_seen[index] = 0
	entries_added += 1
	var centre := Vector2(footprint.centre.x, footprint.centre.z)
	var extent := footprint.right.abs() * footprint.half_size.x + footprint.forward.abs() * footprint.half_size.y
	if footprint.kind & PEDESTRIAN_STOP_KINDS:
		var bounds := Rect2(centre - extent, extent * 2.0)
		if footprint.kind & PLAYER_KINDS:
			_player_bounds = _player_bounds.merge(bounds) if _has_player else bounds
			_has_player = true
		_pedestrian_stop_bounds = _pedestrian_stop_bounds.merge(bounds) if _has_pedestrian_stop else bounds
		_has_pedestrian_stop = true
	var low := _cell(centre - extent)
	var high := _cell(centre + extent)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := _cell_key(x, z)
			var bucket: Cell = _cells.get(key)
			if bucket == null:
				bucket = Cell.new()
				_cells[key] = bucket
			if bucket.frame != _frame:
				bucket.frame = _frame
				bucket.count = 0
				bucket.kinds = 0
			if bucket.count == bucket.indices.size():
				bucket.indices.append(index)
			else:
				bucket.indices[bucket.count] = index
			bucket.count += 1
			bucket.kinds |= footprint.kind
			cells_touched += 1


## Returns the registered footprint at the given index.
func entry(index: int) -> ObstacleFootprint:
	return _entries[index]


## Cheap broad phase for pedestrian registration and stops, including footprint overhang.
func near_player_bounds(centre: Vector3, radius: float, include_emergency: bool = false) -> bool:
	var bounds := _pedestrian_stop_bounds if include_emergency else _player_bounds
	var present := _has_pedestrian_stop if include_emergency else _has_player
	if not present:
		return false
	var point := Vector2(centre.x, centre.z)
	return point.distance_squared_to(point.clamp(bounds.position, bounds.end)) <= radius * radius


## Finds footprints intersecting the ground circle, in registration order.
func query_circle(centre: Vector3, radius: float, kinds: int) -> PackedInt32Array:
	var start := Time.get_ticks_usec() if measure_cost else 0
	query_calls += 1
	var result := PackedInt32Array()
	var point := Vector2(centre.x, centre.z)
	var low := _cell(point - Vector2.ONE * radius)
	var high := _cell(point + Vector2.ONE * radius)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var bucket: Cell = _cells.get(_cell_key(x, z))
			if bucket == null or bucket.frame != _frame or bucket.kinds & kinds == 0:
				continue
			var corner := Vector2(x, z) * cell_m
			if point.distance_squared_to(point.clamp(corner, corner + Vector2.ONE * cell_m)) > radius * radius:
				continue
			cells_visited += 1
			for i in range(bucket.count):
				var index := bucket.indices[i]
				if _seen[index] == query_calls:
					continue
				_seen[index] = query_calls
				var footprint := entry(index)
				candidates_tested += 1
				if footprint.kind & kinds == 0:
					continue
				var offset := point - Vector2(footprint.centre.x, footprint.centre.z)
				if footprint.radius > 0.0:
					if offset.length_squared() <= (radius + footprint.radius) * (radius + footprint.radius):
						result.append(index)
				else:
					var local := Vector2(offset.dot(footprint.right), offset.dot(footprint.forward))
					var separation := (local.abs() - footprint.half_size).max(Vector2.ZERO)
					if separation.length_squared() <= radius * radius:
						result.append(index)
	result.sort()
	if measure_cost:
		cost_usec += Time.get_ticks_usec() - start
	return result


## Finds footprints within `radius` of the ground segment from `a` to `b` (update-firefight-cover:
## a stray shot's path), nearest to `a` first. Heights are not checked here.
func query_segment(a: Vector3, b: Vector3, radius: float, kinds: int) -> PackedInt32Array:
	var start := Time.get_ticks_usec() if measure_cost else 0
	query_calls += 1
	var p0 := Vector2(a.x, a.z)
	var p1 := Vector2(b.x, b.z)
	var low := _cell(Vector2(minf(p0.x, p1.x), minf(p0.y, p1.y)) - Vector2.ONE * radius)
	var high := _cell(Vector2(maxf(p0.x, p1.x), maxf(p0.y, p1.y)) + Vector2.ONE * radius)
	var found: Array[Vector2] = []  # (t along the segment, index)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var bucket: Cell = _cells.get(_cell_key(x, z))
			if bucket == null or bucket.frame != _frame or bucket.kinds & kinds == 0:
				continue
			var mid := (Vector2(x, z) + Vector2.ONE * 0.5) * cell_m
			if Geometry2D.get_closest_point_to_segment(mid, p0, p1).distance_to(mid) > radius + cell_m * 0.7072:
				continue  # the segment passes nowhere near this cell (half a diagonal, rounded up)
			cells_visited += 1
			for i in range(bucket.count):
				var index := bucket.indices[i]
				if _seen[index] == query_calls:
					continue
				_seen[index] = query_calls
				var footprint := entry(index)
				candidates_tested += 1
				if footprint.kind & kinds == 0:
					continue
				var t := _segment_hit(footprint, p0, p1, radius)
				if t >= 0.0:
					found.append(Vector2(t, index))
	found.sort()
	var result := PackedInt32Array()
	for f in found:
		result.append(int(f.y))
	if measure_cost:
		cost_usec += Time.get_ticks_usec() - start
	return result


## Where along the segment (0 to 1) it first comes within `radius` of the footprint, or -1.
func _segment_hit(footprint: ObstacleFootprint, p0: Vector2, p1: Vector2, radius: float) -> float:
	var c := Vector2(footprint.centre.x, footprint.centre.z)
	if footprint.radius > 0.0:
		var near := Geometry2D.get_closest_point_to_segment(c, p0, p1)
		if near.distance_to(c) > footprint.radius + radius:
			return -1.0
		var length := p0.distance_to(p1)
		return 0.0 if length < 0.001 else p0.distance_to(near) / length
	# A box: the segment in the box's frame against the box grown by `radius` (slab test).
	var a := Vector2((p0 - c).dot(footprint.right), (p0 - c).dot(footprint.forward))
	var b := Vector2((p1 - c).dot(footprint.right), (p1 - c).dot(footprint.forward))
	var half := footprint.half_size + Vector2.ONE * radius
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for axis in range(2):
		if absf(d[axis]) < 0.000001:
			if absf(a[axis]) > half[axis]:
				return -1.0
			continue
		var ta := (-half[axis] - a[axis]) / d[axis]
		var tb := (half[axis] - a[axis]) / d[axis]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return -1.0
	return t0


## Registers a person at a simulation position.
func add_person(centre: Vector3, kind: int, source: Object = null, velocity: Vector3 = Vector3.ZERO,
		on_crossing: bool = false) -> void:
	var start := Time.get_ticks_usec() if measure_cost else 0
	var footprint := acquire()
	_set_person(footprint, centre, person_radius_m)
	footprint.kind = kind
	footprint.height.y += person_height_m
	footprint.source = source
	footprint.velocity = velocity
	footprint.on_crossing = on_crossing
	_add(footprint)
	if measure_cost:
		cost_usec += Time.get_ticks_usec() - start


## Registers a vehicle or person with a scene body.
func add_body(body: Node3D, kind: int) -> void:
	if not is_instance_valid(body):
		return
	var start := Time.get_ticks_usec() if measure_cost else 0
	var vehicle_kinds := Kind.PLAYER_CAR | Kind.TRAFFIC | Kind.TRAFFIC_LOOSE | Kind.EMERGENCY | Kind.POLICE_CAR | Kind.GANG_CAR
	var position := body.global_position
	var footprint := acquire()
	if kind & vehicle_kinds:
		_set_vehicle(footprint, body)
	else:
		_set_person(footprint, position, person_radius_m)
		footprint.height.y += person_height_m
	footprint.kind = kind
	footprint.source = body
	if body is RigidBody3D:
		footprint.velocity = body.linear_velocity
	elif body is CharacterBody3D:
		footprint.velocity = body.velocity
	elif _delta > 0.0:
		var id := body.get_instance_id()
		if _previous_positions.has(id):
			footprint.velocity = (position - _previous_positions[id]) / _delta
		_positions[id] = position
	_add(footprint)
	if measure_cost:
		cost_usec += Time.get_ticks_usec() - start


## Builds a circular ground footprint for a person.
static func person_footprint(centre: Vector3, radius: float) -> ObstacleFootprint:
	var footprint := ObstacleFootprint.new()
	_set_person(footprint, centre, radius)
	return footprint


static func _set_person(footprint: ObstacleFootprint, centre: Vector3, radius: float) -> void:
	footprint.centre = centre
	footprint.right = Vector2.RIGHT
	footprint.forward = Vector2.DOWN
	footprint.half_size = Vector2(radius, radius)
	footprint.radius = radius
	footprint.height = Vector2(centre.y, centre.y)


## Projects the vehicle collision bounds onto the ground, including when tilted.
func vehicle_footprint(body: Node3D) -> ObstacleFootprint:
	var footprint := ObstacleFootprint.new()
	_set_vehicle(footprint, body)
	return footprint


func _find_vehicle_bounds(body: Node3D) -> VehicleBounds:
	var result := VehicleBounds.new()
	result.bounds = AABB(Vector3(-car_width_m, 0.0, -car_length_m) * 0.5,
		Vector3(car_width_m, 0.0, car_length_m))
	for child in body.get_children():
		if not child is CollisionShape3D or child.disabled:
			continue
		if child.shape is BoxShape3D:
			var size: Vector3 = child.shape.size
			result.bounds = AABB(-size * 0.5, size)
		elif child.shape is ConvexPolygonShape3D and not child.shape.points.is_empty():
			var points: PackedVector3Array = child.shape.points
			result.bounds = AABB(points[0], Vector3.ZERO)
			for point in points:
				result.bounds = result.bounds.expand(point)
		else:
			continue
		result.shape_node = child
		result.shape = child.shape
		break
	return result


func _set_vehicle(footprint: ObstacleFootprint, body: Node3D) -> void:
	var id := body.get_instance_id()
	var cached: VehicleBounds = _vehicle_bounds.get(id)
	if cached == null or not is_instance_valid(cached.shape_node) or cached.shape_node.get_parent() != body \
			or cached.shape_node.disabled or cached.shape_node.shape != cached.shape:
		cached = _find_vehicle_bounds(body)
		if cached.shape_node != null:
			_vehicle_bounds[id] = cached
			var invalidate := _invalidate_vehicle_bounds.bind(id)
			if not cached.shape.changed.is_connected(invalidate):
				cached.shape.changed.connect(invalidate, CONNECT_ONE_SHOT)
			if not body.tree_exiting.is_connected(invalidate):
				body.tree_exiting.connect(invalidate, CONNECT_ONE_SHOT)
	var pose := cached.shape_node.global_transform if is_instance_valid(cached.shape_node) else body.global_transform
	var bounds := cached.bounds
	footprint.centre = pose * bounds.get_center()
	var right := Vector2(pose.basis.x.x, pose.basis.x.z)
	var forward := Vector2(pose.basis.z.x, pose.basis.z.z)
	footprint.right = right.normalized() if right.length_squared() > 0.0 else Vector2.RIGHT
	footprint.forward = Vector2(-footprint.right.y, footprint.right.x)
	# Project the shape's axes onto the ground, including its height if tilted.
	var up := Vector2(pose.basis.y.x, pose.basis.y.z)
	for i in range(2):
		var axis := footprint.right if i == 0 else footprint.forward
		footprint.half_size[i] = (bounds.size.x * absf(right.dot(axis)) + bounds.size.y * absf(up.dot(axis))
			+ bounds.size.z * absf(forward.dot(axis))) * 0.5
	var height := absf(pose.basis.x.y) * bounds.size.x + absf(pose.basis.y.y) * bounds.size.y + absf(pose.basis.z.y) * bounds.size.z
	footprint.height = Vector2(footprint.centre.y - height * 0.5, footprint.centre.y + height * 0.5)


func _invalidate_vehicle_bounds(id: int) -> void:
	_vehicle_bounds.erase(id)
