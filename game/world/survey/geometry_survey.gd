class_name GeometrySurvey
extends RefCounted
## The survey's geometry pass (add-map-survey): no physics, no simulation. It builds each
## chunk's collision triangles as the streamer would, then follows the lines a car or a walker
## takes (every road at its centre and its outer lanes, every cycle lane, every sidewalk, path
## and crossing) every SAMPLE_M, and finds what the wheels or feet would rest on. A hit is a
## place where that goes wrong: nothing underneath (hole), a sudden height change (step), or
## something solid at body height over the line (obstacle). Sidewalk ends that stop just
## short of another walk, and the junction report's and wheel-trap report's rows, join them.
## Each hit is a Dictionary: type, x, y, z, value, line, id, name, struck.

const SAMPLE_M := 0.5
const OUTER_LANE_IN_M := 1.0  # outer lanes are driven this far in from the road's edge
const SEARCH_BELOW_M := 1.5  # the supporting surface is the highest one from here below the line ...
const SEARCH_ABOVE_M := 0.6  # ... to here above it
const CAR_STEP_M := 0.12  # a height change between samples beyond the line's own slope
const WALK_STEP_M := 0.15  # a curb (0.12) is fine; more is a trip
const CAR_BODY := [0.3, 1.8]  # a surface this far above the support is in the car's way
const WALK_BODY := [0.5, 1.7]
const GAP_MIN_M := 0.5  # a sidewalk end farther than this from any other walk ...
const GAP_MAX_M := 3.0  # ... but closer than this, almost meets it
const BORDER_M := 8.0  # samples this near a chunk's edge also look in its neighbours
const CACHE_CHUNKS := 16
const DRIVE_KINDS := ["cycleway"]
## Surfaces nothing rests on: their tops are obstacles, never the support under a wheel or foot.
const NOT_SUPPORT := ["barriers", "buildings", "yards_props", "parking_props", "garage_lights"]
const LANE_END_M := 1.0  # a bike lane is followed this far past each end, onto what it meets
const WALK_KINDS := ["sidewalk", "footway", "path", "crossing", "pedestrian", "track"]
const GAP_KINDS := ["sidewalk", "crossing"]
const WHEEL_TRAP_M := 0.5  # the wheel-trap report's shallower drops are left to it: too many to be news
const ROADSIDE_M := 3.0  # a cycleway this close to a road's edge for most of its length is a road-side lane
const ROADSIDE_SHARE := 0.6

var pack: MapPack
var hits: Array[Dictionary] = []
var counts := {}
var small_bump_m := 0.3
var _entries: Dictionary = {}  # Vector2i -> terrain index entry
var _cache: Dictionary = {}  # Vector2i -> SurfaceIndex
var _order: Array[Vector2i] = []
var _chunk_m := RoadGeometry.CHUNK_SIZE_M


func _init(p: MapPack) -> void:
	pack = p
	for entry: Dictionary in pack.terrain_index.get("chunks", []):
		_entries[Vector2i(int(entry["cx"]), int(entry["cz"]))] = entry
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://actors/vehicles/vehicle_damage.json"))
	if cfg is Dictionary:
		small_bump_m = float((cfg as Dictionary).get("small_bump_m", small_bump_m))


## Runs every check. `only_near` (x, z, radius; radius 0 for all) limits the lines checked,
## for tests and for looking at one place.
func run(only_near: Vector3 = Vector3.ZERO) -> Array[Dictionary]:
	hits = []  # each run's own results; the chunk cache is kept
	counts = {}
	var lines := _lines(only_near)
	counts["lines"] = lines.size()
	_resolve(lines)
	for line: Dictionary in lines:
		_check_line(line)
	_sidewalk_gaps(only_near)
	if only_near.z == 0.0:
		_fold_reports()
	counts["hits"] = hits.size()
	return hits


# ---------------------------------------------------------------------------------- lines

func _near(p: Vector3, only_near: Vector3) -> bool:
	return only_near.z <= 0.0 or Vector2(p.x, p.z).distance_to(Vector2(only_near.x, only_near.y)) <= only_near.z


## Whether any segment of `pl` passes within the `only_near` circle (always, with no circle).
static func _touches(pl: PackedVector3Array, only_near: Vector3) -> bool:
	if only_near.z <= 0.0:
		return true
	var c := Vector2(only_near.x, only_near.y)
	for i in range(pl.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(c, Vector2(pl[i].x, pl[i].z), Vector2(pl[i + 1].x, pl[i + 1].z))
		if q.distance_to(c) <= only_near.z:
			return true
	return pl.size() == 1 and Vector2(pl[0].x, pl[0].z).distance_to(c) <= only_near.z


func _lines(only_near: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: RoadGraph.RoadEdge in pack.graph.edges.values():
		if e.polyline.size() < 2 or not _touches(e.polyline, only_near):
			continue
		var half := e.width_m * 0.5
		var offsets := [0.0]
		if half - OUTER_LANE_IN_M > 1.5:
			offsets.append_array([half - OUTER_LANE_IN_M, -(half - OUTER_LANE_IN_M)])
		for off: float in offsets:
			out.append(_line("car", "road" if off == 0.0 else "outer lane", e.id, _label(e.name, e.road_class), _offset(e.polyline, off)))
	for w: RoadGraph.PedestrianWay in pack.graph.pedestrian:
		if w.covered or not w.profile.is_empty() or w.polyline.size() < 2:
			continue
		if not _touches(w.polyline, only_near):
			continue
		if w.kind in DRIVE_KINDS and roadside(pack.graph, w):
			# Past each end too: a lane that ends above or below the road it meets is a step
			# that samples along the lane alone never see.
			out.append(_line("car", "bike lane", w.id, _label(w.name, w.kind), extend(w.polyline, LANE_END_M)))
		elif w.kind in DRIVE_KINDS:
			out.append(_line("walk", "bike path", w.id, _label(w.name, w.kind), w.polyline))
		elif w.kind in WALK_KINDS:
			out.append(_line("walk", w.kind, w.id, _label(w.name, w.kind), w.polyline))
	return out


## Whether a cycleway runs beside a road (a lane a car can drift into) rather than off on its
## own (a pathway through a park): most of its points within ROADSIDE_M of a road's edge,
## inside or outside it (not down the middle of a wide road, far from both edges).
static func roadside(graph: RoadGraph, w: RoadGraph.PedestrianWay) -> bool:
	var pts := resample(w.polyline, 5.0)
	var near := 0
	for p in pts:
		var n := graph.nearest_edge(p, 30.0, 1.5, Callable(), ROADSIDE_M)
		if not n.is_empty() and absf(float(n["distance"]) - (n["edge"] as RoadGraph.RoadEdge).width_m * 0.5) <= ROADSIDE_M:
			near += 1
	return pts.size() > 0 and float(near) / pts.size() >= ROADSIDE_SHARE


## `pl` carried on `by` metres straight past each end, at the end's height.
static func extend(pl: PackedVector3Array, by: float) -> PackedVector3Array:
	if pl.size() < 2:
		return pl
	var out := pl.duplicate()
	var d0 := pl[0] - pl[1]
	d0.y = 0.0
	var d1 := pl[pl.size() - 1] - pl[pl.size() - 2]
	d1.y = 0.0
	if d0.length() > 0.01:
		out.insert(0, pl[0] + d0.normalized() * by)
	if d1.length() > 0.01:
		out.append(pl[pl.size() - 1] + d1.normalized() * by)
	return out


static func _label(name: String, fallback: String) -> String:
	return name if name != "" else fallback


func _line(mode: String, kind: String, id: String, name: String, pl: PackedVector3Array) -> Dictionary:
	var pts := resample(pl, SAMPLE_M)
	# Plain Arrays: a packed array read out of a Dictionary is a copy, so writes would be lost.
	var support := []
	support.resize(pts.size())
	var role := []
	role.resize(pts.size())
	var obstacle := []
	obstacle.resize(pts.size())
	obstacle.fill("")
	var below := []
	below.resize(pts.size())
	return {"mode": mode, "kind": kind, "id": id, "name": name, "pts": pts, "support": support,
		"role": role, "obstacle": obstacle, "below": below}


## `pl` moved `off` metres to its left (positive) or right, mitred at the corners.
static func _offset(pl: PackedVector3Array, off: float) -> PackedVector3Array:
	if off == 0.0:
		return pl
	var normals := RoadGeometry.miter_normals(pl)
	var out := PackedVector3Array()
	for i in range(pl.size()):
		out.append(pl[i] + Vector3(normals[i].x, 0.0, normals[i].y) * off)
	return out


## Points every `step` metres along `pl` (both ends kept), heights interpolated.
static func resample(pl: PackedVector3Array, step: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if pl.is_empty():
		return out
	out.append(pl[0])
	var carry := 0.0
	for i in range(pl.size() - 1):
		var a := pl[i]
		var b := pl[i + 1]
		var run := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
		var s := step - carry
		while s < run:
			out.append(a.lerp(b, s / run))
			s += step
		carry = run - (s - step)
	if out[out.size() - 1].distance_to(pl[pl.size() - 1]) > 0.01:
		out.append(pl[pl.size() - 1])
	return out


# ------------------------------------------------------------------------------- surfaces

## Fills each line's support (the surface its wheels or feet rest on), the role of that
## surface, any obstacle over it, and the drop to the next surface below when there is none.
func _resolve(lines: Array[Dictionary]) -> void:
	var buckets := {}  # chunk -> Array of [line index, sample index]
	for li in range(lines.size()):
		var line: Dictionary = lines[li]
		var pts: PackedVector3Array = line["pts"]
		for si in range(pts.size()):
			var c := RoadGeometry.chunk_of(pts[si])
			if not buckets.has(c):
				buckets[c] = []
			(buckets[c] as Array).append(Vector2i(li, si))
	var coords: Array = buckets.keys()
	coords.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	counts["chunks"] = coords.size()
	var done := 0
	for c: Vector2i in coords:
		for ls: Vector2i in buckets[c]:
			var line: Dictionary = lines[ls.x]
			_resolve_sample(line, ls.y, c)
		done += 1
		if done % 10 == 0:
			print("survey: %d/%d chunks" % [done, coords.size()])


func _resolve_sample(line: Dictionary, si: int, c: Vector2i) -> void:
	var p: Vector3 = (line["pts"] as PackedVector3Array)[si]
	var surfaces := _surfaces_at(p, c)
	var top := p.y + SEARCH_ABOVE_M
	var bottom := p.y - SEARCH_BELOW_M
	var support := NAN
	var role := ""
	var below := INF
	for s: Array in surfaces:
		var y: float = s[0]
		if y <= top and y >= bottom:
			if not str(s[1]) in NOT_SUPPORT:
				support = y
				role = s[1]
		elif y < bottom:
			below = minf(below, p.y - y)
	(line["support"] as Array)[si] = support
	(line["role"] as Array)[si] = role
	(line["below"] as Array)[si] = below if is_nan(support) else 0.0
	if is_nan(support):
		return
	var body: Array = CAR_BODY if line["mode"] == "car" else WALK_BODY
	for s: Array in surfaces:
		var dy: float = float(s[0]) - support
		if dy > float(body[0]) and dy <= float(body[1]):
			(line["obstacle"] as Array)[si] = "%s +%.2f" % [s[1], dy]
			break


func _surfaces_at(p: Vector3, c: Vector2i) -> Array:
	var out: Array = (_index(c) as SurfaceIndex).at(p.x, p.z) if _entries.has(c) else []
	var lx := p.x - c.x * _chunk_m
	var lz := p.z - c.y * _chunk_m
	if lx < BORDER_M or lz < BORDER_M or lx > _chunk_m - BORDER_M or lz > _chunk_m - BORDER_M:
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var n := c + Vector2i(dx, dz)
				if n == c or not _entries.has(n):
					continue
				if (dx == -1 and lx >= BORDER_M) or (dx == 1 and lx <= _chunk_m - BORDER_M) or (dz == -1 and lz >= BORDER_M) or (dz == 1 and lz <= _chunk_m - BORDER_M):
					continue
				out.append_array((_index(n) as SurfaceIndex).at(p.x, p.z))
		out.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	return out


## The chunk's collision triangles, built as the streamer builds them, kept for the next few
## chunks so neighbours are not built twice.
func _index(c: Vector2i) -> SurfaceIndex:
	if _cache.has(c):
		return _cache[c]
	var idx := SurfaceIndex.new()
	var parts: Dictionary = pack.build_chunk_meshes(c, pack.terrain_heights(_entries[c]), pack.road_meshes, MapPack.Tier.NEAR)
	var node: Node3D = parts["node"]
	var names := {}
	_name_meshes(node, names)
	for m: Mesh in parts["collision_meshes"]:
		if m != null and m.get_surface_count() > 0:
			idx.add(m.get_faces(), str(names.get(m.get_instance_id(), "terrain")))
	node.free()
	_cache[c] = idx
	_order.append(c)
	if _order.size() > CACHE_CHUNKS:
		_cache.erase(_order.pop_front())
	return idx


static func _name_meshes(n: Node, names: Dictionary) -> void:
	for child in n.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh != null:
			names[(child as MeshInstance3D).mesh.get_instance_id()] = String(child.name).trim_suffix("_lod0").trim_suffix("_lod1")
		_name_meshes(child, names)


# --------------------------------------------------------------------------------- checks

func _check_line(line: Dictionary) -> void:
	var pts: PackedVector3Array = line["pts"]
	var support: Array = line["support"]
	var below: Array = line["below"]
	var obstacle: Array = line["obstacle"]
	var role: Array = line["role"]
	var step_m := CAR_STEP_M if line["mode"] == "car" else WALK_STEP_M
	var tally_key := "%s samples" % line["mode"]
	counts[tally_key] = int(counts.get(tally_key, 0)) + pts.size()
	for i in range(pts.size()):
		var p := pts[i]
		if is_nan(float(support[i])):
			_hit("hole", p, float(below[i]) if float(below[i]) != INF else 99.0, line, "nothing within %.1f m" % SEARCH_BELOW_M)
			continue
		if obstacle[i] != "":
			_hit("obstacle", Vector3(p.x, float(support[i]), p.z), float(str(obstacle[i]).get_slice("+", 1)), line, str(obstacle[i]).get_slice(" +", 0))
		if i == 0 or is_nan(float(support[i - 1])):
			continue
		var dy := (float(support[i]) - float(support[i - 1])) - (p.y - pts[i - 1].y)
		if absf(dy) > step_m:
			var kind := "step"
			if line["mode"] == "car" and absf(dy) >= small_bump_m:
				kind = "ledge"
			elif line["mode"] == "walk":
				kind = "walk step"
			var struck := str(role[i]) if dy > 0.0 else str(role[i - 1])
			_hit(kind, Vector3(p.x, maxf(float(support[i]), float(support[i - 1])), p.z), absf(dy), line, "%s %s" % [struck, "up" if dy > 0.0 else "down"])


func _hit(type: String, p: Vector3, value: float, line: Dictionary, struck: String) -> void:
	hits.append({"type": type, "x": snappedf(p.x, 0.01), "y": snappedf(p.y, 0.01), "z": snappedf(p.z, 0.01),
		"value": snappedf(value, 0.01), "line": line["kind"], "id": line["id"], "name": line["name"], "struck": struck})


## Sidewalk and crossing ends that stop GAP_MIN_M to GAP_MAX_M short of another walk.
func _sidewalk_gaps(only_near: Vector3) -> void:
	var grid := {}
	var ways: Array[RoadGraph.PedestrianWay] = []
	for w: RoadGraph.PedestrianWay in pack.graph.pedestrian:
		if w.covered or w.polyline.size() < 2 or not (w.kind in WALK_KINDS or w.kind in DRIVE_KINDS or w.kind == "steps"):
			continue
		var wi := ways.size()
		ways.append(w)
		for i in range(w.polyline.size() - 1):
			var a := w.polyline[i]
			var b := w.polyline[i + 1]
			var box := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(b.x, b.z)).grow(GAP_MAX_M)
			for cz in range(floori(box.position.y / 8.0), floori(box.end.y / 8.0) + 1):
				for cx in range(floori(box.position.x / 8.0), floori(box.end.x / 8.0) + 1):
					var key := Vector2i(cx, cz)
					if not grid.has(key):
						grid[key] = []
					(grid[key] as Array).append(Vector2i(wi, i))
	var checked := 0
	for wi in range(ways.size()):
		var w := ways[wi]
		if not w.kind in GAP_KINDS:
			continue
		for end: Vector3 in [w.polyline[0], w.polyline[w.polyline.size() - 1]]:
			if not _near(end, only_near):
				continue
			checked += 1
			var q := Vector2(end.x, end.z)
			var best := INF
			for seg: Vector2i in grid.get(Vector2i(floori(q.x / 8.0), floori(q.y / 8.0)), []):
				if seg.x == wi:
					continue
				var o := ways[seg.x].polyline
				var a := Vector2(o[seg.y].x, o[seg.y].z)
				var b := Vector2(o[seg.y + 1].x, o[seg.y + 1].z)
				var c := Geometry2D.get_closest_point_to_segment(q, a, b)
				var t := c.distance_to(a) / maxf(a.distance_to(b), 0.001)
				if absf(lerpf(o[seg.y].y, o[seg.y + 1].y, t) - end.y) > 2.0:
					continue  # another level where it comes closest
				best = minf(best, q.distance_to(c))
			if best > GAP_MIN_M and best < GAP_MAX_M:
				_hit("sidewalk gap", end, best, {"kind": w.kind, "id": w.id, "name": _label(w.name, w.kind)}, "end %.1f m short" % best)
	counts["walk ends"] = checked


## The existing junction and wheel-trap reports, as hits.
func _fold_reports() -> void:
	var jr := JunctionReport.analyse(pack)
	for r: Dictionary in jr["rows"]:
		var flags: Array = r.get("flags", [])
		if flags.is_empty():
			continue
		var p := Vector3(float(r["x"]), pack.ground_height(float(r["x"]), float(r["z"])), float(r["z"]))
		var value := float(r.get("bulge_m", 0.0)) + float(r.get("gap_m", 0.0)) + maxf(float(r.get("terrain_m", 0.0)), 0.0)
		_hit("junction", p, value, {"kind": "junction", "id": str(r["node"]), "name": "%d arms" % int(r["arms"])}, ", ".join(PackedStringArray(flags)))
	var ed := EdgeDropReport.analyse(pack)
	for r: Dictionary in ed["rows"]:
		if float(r["drop_m"]) < WHEEL_TRAP_M:
			continue
		var p := Vector3(float(r["x"]), pack.ground_height(float(r["x"]), float(r["z"])), float(r["z"]))
		_hit("wheel trap", p, float(r["drop_m"]), {"kind": str(r["class"]), "id": "", "name": str(r["road"])}, "%s side" % r["side"])
