class_name LaneOccupancy
extends RefCounted
## Indexes obstacles once per frame, then projects them as stepping cars query their routes.
## Cached outlines are clipped against each car's lateral band, including its lane-change offset.

class Interval:
	var s0: float = INF
	var s1: float = -INF
	var l0: float = INF
	var l1: float = -INF
	var start: float
	var end: float
	var right: Vector3
	var outline: PackedVector2Array


const SEGMENT_CELL_M := 8.0
const BAND_MARGIN_M := 0.5
const ROUTE_CELL_M := 128.0

class LaneProjection:
	var band: float
	var half_length: float
	var intervals: Array[Interval] = []


var lanes_stamped: int
var lanes_considered: int
var segments_tested: int
var intervals_stamped: int
var route_queries: int
var route_lanes: int
var intervals_read: int
var measure_cost: bool
var rebuild_usec: int
var query_usec: int
var _projections: Dictionary[Vector2i, LaneProjection] = {}
var _stamped_lanes: Dictionary[int, bool] = {}
var _segments: Dictionary[Vector3i, PackedInt32Array] = {}
var _bounds: Array[Rect2] = []
var _segment_cell_bounds: Array[Rect2i] = []


class RouteCell:
	var frame: int
	var count: int
	var indices: Array[int] = []


var _route_cells: Dictionary[Vector2i, RouteCell] = {}
var _frame: int
var _obstacles: Array[WorldOccupancy.ObstacleFootprint] = []
var _obstacle_centres := PackedVector2Array()
var _obstacle_radii := PackedFloat32Array()
var _obstacle_bounds: Array[Rect2] = []
var _indexed_reach: float
var _obstacle_count: int
var _nearby := PackedInt32Array()
var nearby_count: int
var _segment_candidates: Array[int] = []
var _segment_count: int
var _no_segments := PackedInt32Array()
var _band: float
var _vertical_reach: float
var _crossing_margin: float


## Indexes each lane segment in the cells touched by its bounds.
func setup(lanes: LaneGraph) -> void:
	_segments.clear()
	_route_cells.clear()
	_bounds.clear()
	_segment_cell_bounds.clear()
	for path in lanes.paths:
		if path.points.is_empty():
			_bounds.append(Rect2())
			_segment_cell_bounds.append(Rect2i())
			continue
		var bounds := Rect2(Vector2(path.points[0].x, path.points[0].z), Vector2.ZERO)
		for i in range(path.points.size() - 1):
			var a := Vector2(path.points[i].x, path.points[i].z)
			var b := Vector2(path.points[i + 1].x, path.points[i + 1].z)
			bounds = bounds.expand(b)
			if path.points.size() == 2 and path.through_heading == Vector3.ZERO:
				continue # Single straight segment is addressed directly.
			var low := Vector2i((a.min(b) / SEGMENT_CELL_M).floor())
			var high := Vector2i((a.max(b) / SEGMENT_CELL_M).floor())
			for x in range(low.x, high.x + 1):
				for z in range(low.y, high.y + 1):
					var key := Vector3i(x, z, path.id)
					if not _segments.has(key):
						_segments[key] = PackedInt32Array()
					_segments[key].append(i)
		_bounds.append(bounds)
		var low := Vector2i((bounds.position / SEGMENT_CELL_M).floor())
		var high := Vector2i((bounds.end / SEGMENT_CELL_M).floor())
		_segment_cell_bounds.append(Rect2i(low, high - low + Vector2i.ONE))


## Indexes obstacle reach for this frame. Only a route query can build a projection.
func rebuild(grid: WorldOccupancy, kinds: int, half_width: float,
		vertical_reach: float, crossing_margin: float, route_reach: float) -> void:
	var start := Time.get_ticks_usec() if measure_cost else 0
	_projections.clear()
	_stamped_lanes.clear()
	_frame += 1
	_obstacle_count = 0
	_indexed_reach = route_reach
	_band = half_width + BAND_MARGIN_M
	_vertical_reach = vertical_reach
	_crossing_margin = crossing_margin
	lanes_stamped = 0
	lanes_considered = 0
	segments_tested = 0
	intervals_stamped = 0
	route_queries = 0
	route_lanes = 0
	intervals_read = 0
	query_usec = 0
	for i in range(grid.entries_added):
		var obstacle := grid.entry(i)
		if obstacle.kind & kinds == 0 and not obstacle.on_crossing:
			continue
		var half := _half_size(obstacle)
		var centre := Vector2(obstacle.centre.x, obstacle.centre.z)
		var radius := half.length()
		var extent := obstacle.right.abs() * half.x + obstacle.forward.abs() * half.y
		_index_route_cells(_obstacle_count, centre, radius)
		var bounds := Rect2(centre - extent, extent * 2.0)
		if _obstacle_count == _obstacles.size():
			_obstacles.append(obstacle)
			_obstacle_centres.append(centre)
			_obstacle_radii.append(radius)
			_obstacle_bounds.append(bounds)
			_nearby.append(0)
		else:
			_obstacles[_obstacle_count] = obstacle
			_obstacle_centres[_obstacle_count] = centre
			_obstacle_radii[_obstacle_count] = radius
			_obstacle_bounds[_obstacle_count] = bounds
		_obstacle_count += 1
	rebuild_usec = Time.get_ticks_usec() - start if measure_cost else 0


func _half_size(obstacle: WorldOccupancy.ObstacleFootprint) -> Vector2:
	return obstacle.half_size + Vector2.ONE * _crossing_margin if obstacle.on_crossing else obstacle.half_size


func _project(path: LaneGraph.LanePath, index: int, band: float, half_length: float) -> LaneProjection:
	var key := Vector2i(path.id, index)
	var cached: LaneProjection = _projections.get(key)
	if cached != null and cached.band >= band and cached.half_length >= half_length:
		return cached
	var result := LaneProjection.new()
	result.band = maxf(band, cached.band) if cached != null else band
	result.half_length = maxf(half_length, cached.half_length) if cached != null else half_length
	_projections[key] = result
	var obstacle := _obstacles[index]
	var half := _half_size(obstacle)
	var centre := Vector2(obstacle.centre.x, obstacle.centre.z)
	var right := obstacle.right * half.x
	var forward := obstacle.forward * half.y
	if path.points.size() == 2 and path.through_heading == Vector3.ZERO:
		# A two-point lane has exactly one segment. Project in its linear coordinates.
		lanes_considered += 1
		segments_tested += 1
		_project_piece(path, 0, obstacle, centre, right, forward, result, true)
		_count_stamped_lane(path.id, result)
		return result
	# Include the car's nose and tail at lane seams as well as its lateral band.
	var padding := Vector2(result.band, result.half_length).length()
	var region := _obstacle_bounds[index].grow(padding)
	if not _find_segments(path.id, region):
		return result
	lanes_considered += 1
	segments_tested += _segment_count
	var nearest := _closest(path, centre)
	if nearest.y > (padding + half.length()) ** 2:
		return result
	var y := path.position_at(nearest.x).y
	if y < obstacle.height.x - _vertical_reach or y > obstacle.height.y + _vertical_reach:
		return result
	if path.is_connector:
		# Each connector piece has its own longitudinal and lateral coordinates.
		for i in range(_segment_count):
			_project_piece(path, _segment_candidates[i], obstacle, centre, right, forward, result)
	else:
		var interval := Interval.new()
		interval.end = path.length
		interval.right = path.direction_at(nearest.x).cross(Vector3.UP)
		var corners := PackedVector2Array([
			centre - right - forward, centre + right - forward,
			centre + right + forward, centre - right + forward,
		])
		for corner in corners:
			var station := _closest(path, corner).x
			var point := path.position_at(station)
			var offset := Vector3(corner.x - point.x, 0.0, corner.y - point.z)
			var direction := path.direction_at(station)
			# Retain signed overhang past the two lane seams.
			if station <= 0.0 or station >= path.length:
				station += offset.dot(direction)
			_add_corner(interval, station, offset.dot(direction.cross(Vector3.UP)))
		_save_interval(result, interval)
	_count_stamped_lane(path.id, result)
	return result


func _count_stamped_lane(path_id: int, result: LaneProjection) -> void:
	if not result.intervals.is_empty() and not _stamped_lanes.has(path_id):
		_stamped_lanes[path_id] = true
		lanes_stamped += 1


func _project_piece(path: LaneGraph.LanePath, i: int, obstacle: WorldOccupancy.ObstacleFootprint,
		centre: Vector2, right: Vector2, forward: Vector2, result: LaneProjection,
		check_height: bool = false) -> void:
	var a := path.points[i]
	var b := path.points[i + 1]
	var flat := Vector2(b.x - a.x, b.z - a.z)
	var length := flat.length()
	if is_zero_approx(length):
		return
	var direction := flat / length
	var lateral := Vector2(-direction.y, direction.x)
	var offset := centre - Vector2(a.x, a.z)
	var local_centre := Vector2(offset.dot(direction), offset.dot(lateral))
	var local_right := Vector2(right.dot(direction), right.dot(lateral))
	var local_forward := Vector2(forward.dot(direction), forward.dot(lateral))
	var extent := local_right.abs() + local_forward.abs()
	if absf(local_centre.y) > extent.y + result.band:
		return
	if local_centre.x + extent.x < -result.half_length or local_centre.x - extent.x > length + result.half_length:
		return
	if check_height:
		var y := lerpf(a.y, b.y, clampf(local_centre.x / length, 0.0, 1.0))
		if y < obstacle.height.x - _vertical_reach or y > obstacle.height.y + _vertical_reach:
			return
	var interval := Interval.new()
	interval.start = path.cumulative[i]
	interval.end = path.cumulative[i + 1] if path.points.size() > 2 else path.length
	interval.right = Vector3(lateral.x, 0.0, lateral.y)
	var scale := (interval.end - interval.start) / length
	var station := interval.start + local_centre.x * scale
	var r := Vector2(local_right.x * scale, local_right.y)
	var f := Vector2(local_forward.x * scale, local_forward.y)
	var mid := Vector2(station, local_centre.y)
	interval.s0 = station - extent.x * scale
	interval.s1 = station + extent.x * scale
	interval.l0 = mid.y - extent.y
	interval.l1 = mid.y + extent.y
	interval.outline = PackedVector2Array([mid - r - f, mid + r - f, mid + r + f, mid - r + f])
	result.intervals.append(interval)
	intervals_stamped += 1


# The obstacle's padded cell rectangle addresses segment buckets for the queried path.
# Keep the segment indices sorted for deterministic tie-breaking at shared vertices.
func _find_segments(path_id: int, region: Rect2) -> bool:
	var low := Vector2i((region.position / SEGMENT_CELL_M).floor())
	var high := Vector2i((region.end / SEGMENT_CELL_M).floor())
	var covered := _segment_cell_bounds[path_id].intersection(Rect2i(low, high - low + Vector2i.ONE))
	_segment_count = 0
	var end := covered.end
	for x in range(covered.position.x, end.x):
		for z in range(covered.position.y, end.y):
			var bucket: PackedInt32Array = _segments.get(Vector3i(x, z, path_id), _no_segments)
			for segment in bucket:
				var i := 0
				while i < _segment_count and _segment_candidates[i] < segment:
					i += 1
				if i < _segment_count and _segment_candidates[i] == segment:
					continue
				if _segment_count == _segment_candidates.size():
					_segment_candidates.append(0)
				for j in range(_segment_count, i, -1):
					_segment_candidates[j] = _segment_candidates[j - 1]
				_segment_candidates[i] = segment
				_segment_count += 1
	return _segment_count > 0


func _closest(path: LaneGraph.LanePath, point: Vector2) -> Vector2:
	var best := Vector2(0.0, INF)
	var points := path.points
	var cumulative := path.cumulative
	for j in range(_segment_count):
		var i := _segment_candidates[j]
		var a := Vector2(points[i].x, points[i].z)
		var flat := Vector2(points[i + 1].x, points[i + 1].z) - a
		var length_squared := flat.length_squared()
		var t := clampf((point - a).dot(flat) / length_squared, 0.0, 1.0) if length_squared > 0.0 else 0.0
		var distance_squared := point.distance_squared_to(a + flat * t)
		if distance_squared < best.y:
			best = Vector2(lerpf(cumulative[i], cumulative[i + 1], t), distance_squared)
	return best


static func _add_corner(interval: Interval, station: float, lateral: float) -> void:
	interval.s0 = minf(interval.s0, station)
	interval.s1 = maxf(interval.s1, station)
	interval.l0 = minf(interval.l0, lateral)
	interval.l1 = maxf(interval.l1, lateral)
	interval.outline.append(Vector2(station, lateral))


func _save_interval(projection: LaneProjection, interval: Interval) -> void:
	var band := projection.band
	if interval.l0 > band or interval.l1 < -band:
		return
	if interval.s1 < interval.start - projection.half_length or interval.s0 > interval.end + projection.half_length:
		return
	projection.intervals.append(interval)
	intervals_stamped += 1


func _index_route_cells(index: int, centre: Vector2, extent: float) -> void:
	var radius := Vector2.ONE * (_indexed_reach + extent)
	var low := Vector2i(((centre - radius) / ROUTE_CELL_M).floor())
	var high := Vector2i(((centre + radius) / ROUTE_CELL_M).floor())
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var key := Vector2i(x, z)
			var cell: RouteCell = _route_cells.get(key)
			if cell == null:
				cell = RouteCell.new()
				_route_cells[key] = cell
			if cell.frame != _frame:
				cell.frame = _frame
				cell.count = 0
			if cell.count == cell.indices.size():
				cell.indices.append(index)
			else:
				cell.indices[cell.count] = index
			cell.count += 1


## Fills the reusable candidate buffer for a single route or sidestep query.
func find_nearby(position: Vector3, reach: float) -> void:
	nearby_count = 0
	if _obstacle_count == 0:
		return
	var point := Vector2(position.x, position.z)
	var count := _obstacle_count
	var cell: RouteCell
	if reach <= _indexed_reach:
		var key := Vector2i((point / ROUTE_CELL_M).floor())
		cell = _route_cells.get(key)
		if cell == null or cell.frame != _frame:
			return
		count = cell.count
	# Only high-speed braking needs to scan beyond the indexed cell.
	for i in range(count):
		var index := cell.indices[i] if cell != null else i
		var bound := reach + _obstacle_radii[index]
		if point.distance_squared_to(_obstacle_centres[index]) <= bound * bound:
			_nearby[nearby_count] = index
			nearby_count += 1


## Returns the first blocked distance along one path of the planned route.
func gap(a: TrafficAgent, path: LaneGraph.LanePath, station: float, reach: float,
		shift: Vector3, shift_length: float, shift_end: float) -> float:
	route_lanes += 1
	if nearby_count == 0:
		return INF
	var closest := INF
	var half_length := a.length_m * 0.5
	var half_width := a.width_m * 0.5
	var band := maxf(_band, half_width)
	if shift_end > maxf(station, 0.0):
		band += shift.length() * smoothstep(0.0, shift_length, shift_end - maxf(station, 0.0))
	var bounds := _bounds[path.id].grow(Vector2(band, half_length).length())
	for i in range(nearby_count):
		var index := _nearby[i]
		if not bounds.intersects(_obstacle_bounds[index], true):
			continue
		var projection := _project(path, index, band, half_length)
		for interval in projection.intervals:
			intervals_read += 1
			var lower := station + interval.s0 - half_length
			if lower > minf(closest, reach):
				continue
			var start := maxf(station + interval.start, 0.0)
			var end := minf(station + interval.end, reach)
			var first := maxf(start, lower)
			var last := minf(end, station + interval.s1 + half_length)
			if last < first:
				continue
			var lateral_shift := shift.dot(interval.right)
			if is_zero_approx(lateral_shift) or first >= shift_end:
				var edge := _leading_edge(interval, -half_width, half_width)
				if edge.x < INF and station + edge.y + half_length >= start:
					var contact := maxf(start, station + edge.x - half_length)
					if contact <= end:
						closest = minf(closest, contact)
				continue
			# Subdivide the distance window using the range of the monotone blend.
			closest = minf(closest, _blend_contact(interval, station, half_length, half_width,
				lateral_shift, shift_length, shift_end, first, last))
	return closest


static func _blend_contact(interval: Interval, station: float, half_length: float, half_width: float,
		shift: float, length: float, shift_end: float, first: float, last: float) -> float:
	var a := shift * smoothstep(0.0, length, shift_end - first)
	var b := shift * smoothstep(0.0, length, shift_end - last)
	var edge := _leading_edge(interval, minf(a, b) - half_width, maxf(a, b) + half_width)
	first = maxf(first, station + edge.x - half_length)
	last = minf(last, station + edge.y + half_length)
	if first > last:
		return INF
	if last - first <= 0.01 or is_equal_approx(a, b):
		return first
	var mid := (first + last) * 0.5
	var contact := _blend_contact(interval, station, half_length, half_width, shift, length, shift_end, first, mid)
	return contact if contact < INF else _blend_contact(interval, station, half_length, half_width, shift, length, shift_end, mid, last)


static func _leading_edge(interval: Interval, low: float, high: float) -> Vector2:
	if interval.l0 > high or interval.l1 < low:
		return Vector2(INF, -INF)
	if interval.l0 >= low and interval.l1 <= high:
		return Vector2(interval.s0, interval.s1)
	var extent := Vector2(INF, -INF)
	for i in range(interval.outline.size()):
		var a := interval.outline[i]
		var b := interval.outline[(i + 1) % interval.outline.size()]
		if a.y >= low and a.y <= high:
			extent = Vector2(minf(extent.x, a.x), maxf(extent.y, a.x))
		if a.y == b.y:
			continue
		for side in range(2):
			var t := ((low if side == 0 else high) - a.y) / (b.y - a.y)
			if t > 0.0 and t < 1.0:
				var s := lerpf(a.x, b.x, t)
				extent = Vector2(minf(extent.x, s), maxf(extent.y, s))
	return extent
