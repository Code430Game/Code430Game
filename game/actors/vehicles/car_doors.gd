class_name CarDoors
extends RefCounted
## Front doors cut out of a car body (add-car-doors-and-pull-outs 1.1). The body mesh (a kit model
## from KitVehicle or the parametric VehicleMesh, four surfaces) is split once per catalogue entry:
## the outward-facing side faces inside each front door's box go to that door's own mesh, cut
## exactly along the box's edges, and the rest stays the body. Each door also gets a dark inner
## card (seen when it is open) and the body a dark liner behind each opening, so an open door never
## shows through the car.
##
## The box, in the car's frame (-Z is the front, the driver's side is -X): from the hinge, at
## `-length_m / 2 + cabin_start_m` (where the cabin glass starts, behind the front wheel arch),
## back `door_length_m`; from the sill (just above the wheels) to just above the side glass, read
## from the mesh; and the outer `DEPTH_M` of the body's half-width. A door mesh's origin is its
## hinge, so swinging it is a rotation about Y. Only cars with `door_length_m` in their dims have
## doors (not the bus). Traffic and parked cars keep the whole body: only drivable cars split.

const DEPTH_M := 0.45  # how far in from the body's side a face can be and still be door
const FACING := 0.4  # a face is on the side when its normal points out this much
const TOP_ABOVE_GLASS_M := 0.04
const DOOR_GROW := 1.012  # a shut door covers its seam by about a centimetre
const DOOR_PROUD_M := 0.003  # and stands this far proud, so the overlap doesn't flicker
const CARD_INSET_M := 0.05  # the door's inner card sits this far inside its outer skin
const CARD_COLOR := Color(0.12, 0.12, 0.13)
const SURFACES := 4
const CABIN_COLOR := Color(0.07, 0.07, 0.08)
const CABIN_TRIM_COLOR := Color(0.16, 0.16, 0.17)
const CABIN_WALL_IN_M := 0.1  # the cabin's side walls sit this far inside the body's side
const CABIN_DASH_M := 0.3  # the dashboard's depth behind the hinge
const CABIN_TOP_IN_M := 0.28  # how much narrower the cabin is above the belt (the sides lean in)
const CABIN_SCREEN_RUN_M := 0.7  # how far back the windscreen's slope reaches the roof, from the hinge
const CABIN_BEHIND_M := 0.3  # and runs this far behind the door, past the front seats
const FOOTWELL_DEPTH_M := 0.45  # how far the footwell runs forward under the dashboard
const FOOTWELL_HEIGHT_M := 0.38  # its ceiling (the dashboard's underside) above the floor
const FOOTWELL_IN_M := 0.3  # and how much narrower it is than the cabin (clear of the wheel arches)
const SEAT_AT := 0.62  # the seat's centre, as a share of hinge-to-cabin-rear
const SEAT_HEIGHT_M := 0.08  # low, legs out to the pedals: the kit cars are low (a sedan is 1.28 m)
const CABIN_FLOOR_DROP_M := 0.06  # the cabin floor sits this far below the door sill
const CABIN_FLOOR_ABOVE_SIDE_M := 0.02  # and at least this far above the body side's bottom edge
const CABIN_DASH_IN_M := 0.06  # the dashboard stops this far short of the cabin's side walls
const CABIN_FRONT_IN_M := 0.02  # the cabin's front wall sits this far behind the opening's front edge
const SEAT_DEPTH_M := 0.5
const SEAT_WIDTH_M := 0.5
const SEAT_BACK_M := 0.62
const BELT_SHARE := 0.55  # the window's bottom (the belt line), as a share of the door's height
const LEAN_M := 0.10  # how far the rear edge leans back from the belt to the top (dims door_lean_m)
const BAND_M := 0.12  # how tall a band of the side glass is read for the pillar's edge
const PILLAR_GAP_M := 0.03  # a gap in the side glass at least this long is a pillar
const PILLAR_M := 0.12  # the door's rear edge stays this far in front of a wall closing off the cab

static var _cache: Dictionary = {}  # key -> split result


## Whether the entry's body has front doors.
static func has_doors(entry: Dictionary) -> bool:
	return float((entry.get("dims", {}) as Dictionary).get("door_length_m", 0.0)) > 0.0


## The door box for `side` (-1 driver's, +1 passenger's) of `entry`'s body `mesh`:
## {z0, z1, y0, y1, x_in, x_out, side, hinge}; {} when the entry has no doors.
static func door_box(entry: Dictionary, mesh: ArrayMesh, side: float) -> Dictionary:
	if not has_doors(entry):
		return {}
	var d: Dictionary = entry["dims"]
	var length := float(d.get("length_m", 4.5))
	var half_w := float(d.get("width_m", 1.8)) * 0.5
	var z0 := -length * 0.5 + float(d.get("cabin_start_m", length * 0.3))
	var z1 := z0 + float(d["door_length_m"])
	var y0 := float(d.get("wheel_radius_m", 0.3)) * 0.6 + 0.05
	var y1 := _glass_top(mesh, side, half_w, z0, z1)
	if y1 <= y0:
		y1 = float(d.get("height_m", 1.4)) * 0.9
	var x_out := _side_extent(mesh, side, z0, z1, y0, y1, half_w)
	var top := y1 + TOP_ABOVE_GLASS_M
	# The rear edge runs straight up to the belt line, then leans back along the window frame.
	var belt := y0 + (top - y0) * BELT_SHARE
	var lean := float(d.get("door_lean_m", LEAN_M))
	var z_top := z1 + lean
	# Where the model has a pillar between the front and rear side windows, the door ends at its
	# front edge (the pillar stays on the body), low and high, and the lean follows it.
	var glass_low := _glass_bottom(mesh, side, half_w, z0, z1, y0)
	if glass_low < INF:
		belt = glass_low
		var low := _pillar_front(mesh, side, half_w, z0, z1, glass_low, glass_low + BAND_M)
		var high := _pillar_front(mesh, side, half_w, z0, z1, y1 - BAND_M, y1)
		if low < INF:
			z1 = low
			# A pillar may lean either way; a reading far off is a stray one.
			z_top = high if high < INF and absf(high - low) < 0.25 else low
	# A van's or truck's cab ends at the box: keep a pillar between the door and that wall.
	var wall := _cab_wall(mesh, z0, y1, half_w)
	if wall < INF:
		z1 = minf(z1, wall - PILLAR_M)
		z_top = minf(z_top, wall - PILLAR_M)

	return {"z0": z0, "z1": z1, "y0": y0, "y1": top, "belt": belt, "z_top": z_top, "x_in": side * (absf(x_out) - DEPTH_M),
		"x_out": x_out, "side": side, "hinge": Vector3(x_out, 0.0, z0)}


## The front of a box behind the cab (a van's or truck's): a wall behind the hinge that faces
## forward, rises above the cab's roofline and reaches the side; INF when there is none (a car's
## cabin runs on, and a light bar is neither tall nor wide enough).
static func _cab_wall(mesh: ArrayMesh, z0: float, top: float, half_w: float) -> float:
	var wall := INF
	for s in range(mini(mesh.get_surface_count(), SURFACES)):
		for tri: Array in _triangles(mesh, s):
			var n: Vector3 = (tri[0]["n"] as Vector3) + (tri[1]["n"] as Vector3) + (tri[2]["n"] as Vector3)
			if n.length_squared() < 1e-6 or n.normalized().z > -0.6:
				continue
			for v: Dictionary in tri:
				var p: Vector3 = v["p"]
				if p.z > z0 + 0.3 and p.y > top + 0.3 and absf(p.x) > half_w - DEPTH_M:  # a box rises well above the cab
					wall = minf(wall, p.z)
	return wall


## The bottom of the side glass over the door (the belt line): the lowest outward dark vertex
## there well above the sill; INF without side glass.
static func _glass_bottom(mesh: ArrayMesh, side: float, half_w: float, z0: float, z1: float, y0: float) -> float:
	var low := INF
	if mesh.get_surface_count() < 2:
		return low
	for tri: Array in _triangles(mesh, 1):
		if not _faces_out(tri, side):
			continue
		for v: Dictionary in tri:
			var p: Vector3 = v["p"]
			if p.z > z0 + 0.1 and p.z < z1 and side * p.x > half_w - DEPTH_M and p.y > y0 + 0.35:
				low = minf(low, p.y)
	return low


## The front edge of the pillar behind the front side window, between heights `lo` and `hi`: the
## end of the first gap (at least PILLAR_GAP_M) in the outward side glass, searched from the hinge
## to a little past the door's catalogue length; INF when the glass has no such gap there.
static func _pillar_front(mesh: ArrayMesh, side: float, half_w: float, z0: float, z1: float, lo: float, hi: float) -> float:
	# Each glass face's reach along the car within the band (the face clipped to it), merged: the
	# first gap after the front of the door is the pillar.
	var spans: Array = []
	for tri: Array in _triangles(mesh, 1):
		if not _faces_out(tri, side):
			continue
		var out_far := false
		for v: Dictionary in tri:
			if side * (v["p"] as Vector3).x > half_w - DEPTH_M:
				out_far = true
		if not out_far:
			continue
		var poly: Array = _clip(tri.duplicate(), Vector3(0, 1, 0), lo)[0]
		if poly.is_empty():
			continue
		poly = _clip(poly, Vector3(0, -1, 0), -hi)[0]
		if poly.is_empty():
			continue
		var a := INF
		var b := -INF
		for v: Dictionary in poly:
			a = minf(a, (v["p"] as Vector3).z)
			b = maxf(b, (v["p"] as Vector3).z)
		if b > z0 and a < z1 + 0.5:
			spans.append([a, b])
	spans.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var gap_at := INF
	var reach := -INF
	for sp: Array in spans:
		if reach > z0 + 0.3 and float(sp[0]) - reach >= PILLAR_GAP_M:
			gap_at = reach
			break
		reach = maxf(reach, float(sp[1]))
	# A pillar painted over unbroken glass (the kit sedans): the first body-coloured face across the
	# window band behind the front of the door.
	return minf(gap_at, _paint_across(mesh, side, half_w, z0, z1, lo, hi))


## The front edge of a body-coloured pillar crossing the window band (most of its height), clipped to
## [lo, hi]; INF when no painted face crosses the window there.
static func _paint_across(mesh: ArrayMesh, side: float, half_w: float, z0: float, z1: float, lo: float, hi: float) -> float:
	var first := INF
	for tri: Array in pillar_faces(mesh, side, half_w, z0, z1):
		var poly: Array = _clip(tri.duplicate(), Vector3(0, 1, 0), lo)[0]
		if poly.is_empty():
			continue
		poly = _clip(poly, Vector3(0, -1, 0), -hi)[0]
		for v: Dictionary in poly:
			first = minf(first, (v["p"] as Vector3).z)
	return first


## Painted outward faces behind the front of the door that cross most of the side window's height:
## the pillar between the front and rear windows.
static func pillar_faces(mesh: ArrayMesh, side: float, half_w: float, z0: float, z1: float) -> Array:
	var bottom := _glass_bottom(mesh, side, half_w, z0, z1, 0.0)
	var top := _glass_top(mesh, side, half_w, z0, z1)
	var out: Array = []
	if bottom == INF or top <= bottom:
		return out
	var need := (top - bottom) * 0.35  # a kit window can be two stacked panes, so half its height
	for tri: Array in _triangles(mesh, 0):
		if not _faces_out(tri, side):
			continue
		var lo_y := INF
		var hi_y := -INF
		var zmin := INF
		var zmax := -INF
		var near_side := true
		for v: Dictionary in tri:
			var p: Vector3 = v["p"]
			lo_y = minf(lo_y, p.y)
			hi_y = maxf(hi_y, p.y)
			zmin = minf(zmin, p.z)
			zmax = maxf(zmax, p.z)
			if side * p.x < half_w - DEPTH_M:
				near_side = false
		# A pillar is narrow along the car; long strips (the roof rail, a sill) are not pillars.
		if near_side and zmax - zmin < 0.25 and zmin > z0 + 0.3 and zmin < z1 + 0.5 and minf(hi_y, top) - maxf(lo_y, bottom) >= need:
			out.append(tri)
	return out


## Where the door's rear edge is at height `y`: straight up to the belt, then leaning back.
static func rear_z(box: Dictionary, y: float) -> float:
	var belt := float(box["belt"])
	if y <= belt:
		return float(box["z1"])
	var t := clampf((y - belt) / maxf(float(box["y1"]) - belt, 0.001), 0.0, 1.0)
	return lerpf(float(box["z1"]), float(box["z_top"]), t)


## The body split into {body, left, right: ArrayMesh, left_box, right_box: Dictionary}, cached per
## `key` (the caller's model and livery); {} when the entry has no doors.
static func split(entry: Dictionary, mesh: ArrayMesh, key: String) -> Dictionary:
	if not has_doors(entry) or mesh == null:
		return {}
	if _cache.has(key):
		return _cache[key]
	var boxes := {-1.0: door_box(entry, mesh, -1.0), 1.0: door_box(entry, mesh, 1.0)}
	var body: Array = []
	var doors := {-1.0: [], 1.0: []}
	for s in range(SURFACES):
		body.append(_Tris.new())
		doors[-1.0].append(_Tris.new())
		doors[1.0].append(_Tris.new())
	for s in range(mini(mesh.get_surface_count(), SURFACES)):
		for tri: Array in _triangles(mesh, s):
			var side := _door_side(tri, boxes)
			if side == 0.0:
				(body[s] as _Tris).add(tri)
				continue
			var inside: Array = []
			var outside: Array = []
			_cut(tri, boxes[side], inside, outside)
			for t: Array in inside:
				(doors[side][s] as _Tris).add(t)
			for t: Array in outside:
				(body[s] as _Tris).add(t)
	var out := {"left_box": boxes[-1.0], "right_box": boxes[1.0]}
	for side: float in [-1.0, 1.0]:
		var box: Dictionary = boxes[side]
		var door: Array = doors[side]
		_overlap(door, box)
		_add_card(door, box)
		out["left" if side < 0.0 else "right"] = _commit(door, mesh, box["hinge"])
	# Behind the openings, a cabin instead of a flat liner (1.4): the kit bodies are shells.
	var cabin := _add_cabin(body, entry, boxes[-1.0], boxes[1.0], mesh)
	out["driver_seat"] = cabin["driver_seat"]
	out["cabin"] = cabin["bounds"]
	out["body"] = _commit(body, mesh, Vector3.ZERO)
	_cache[key] = out
	return out


## ---- the box ----


## The top of the side glass on `side` over the door's length: the highest point of an outward
## dark (surface 1) face there; 0 when there is none.
static func _glass_top(mesh: ArrayMesh, side: float, half_w: float, z0: float, z1: float) -> float:
	var top := 0.0
	if mesh.get_surface_count() < 2:
		return top
	for tri: Array in _triangles(mesh, 1):
		if not _faces_out(tri, side):
			continue
		for v: Dictionary in tri:
			var p: Vector3 = v["p"]
			# Over the door itself, short of its rear: a box's roof beacons are dark too.
			if p.z >= z0 and p.z <= z1 - 0.1 and side * p.x > half_w - DEPTH_M:
				top = maxf(top, p.y)
	return top


## The lowest point of the body's sides along z0..z1 (vertices within 0.25 m of the side at
## `half_w`), or -INF when there are none.
static func _side_bottom(mesh: ArrayMesh, z0: float, z1: float, half_w: float) -> float:
	var lo := INF
	for s in range(mesh.get_surface_count()):
		var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for p in verts:
			if p.z >= z0 and p.z <= z1 and absf(p.x) > half_w - 0.25:
				lo = minf(lo, p.y)
	return lo if lo < INF else -INF


## How far out the side goes over the door (the body's outermost x there, signed by `side`).
static func _side_extent(mesh: ArrayMesh, side: float, z0: float, z1: float, y0: float, y1: float, half_w: float) -> float:
	var far := 0.0
	for s in range(mini(mesh.get_surface_count(), SURFACES)):
		for tri: Array in _triangles(mesh, s):
			if not _faces_out(tri, side):
				continue
			for v: Dictionary in tri:
				var p: Vector3 = v["p"]
				if p.z >= z0 and p.z <= z1 and p.y >= y0 and p.y <= y1:
					far = maxf(far, side * p.x)
	return side * (far if far > 0.0 else half_w)


## ---- splitting ----


## Which door's box a triangle may belong to: the side it faces, when some part of it is in that
## door's outer band, else 0.
static func _door_side(tri: Array, boxes: Dictionary) -> float:
	for side: float in [-1.0, 1.0]:
		var box: Dictionary = boxes[side]
		if box.is_empty() or not _faces_out(tri, side):
			continue
		var touches := false
		var minz := INF
		var maxz := -INF
		var miny := INF
		var maxy := -INF
		for v: Dictionary in tri:
			var p: Vector3 = v["p"]
			if side * p.x > side * float(box["x_in"]):
				touches = true
			minz = minf(minz, p.z)
			maxz = maxf(maxz, p.z)
			miny = minf(miny, p.y)
			maxy = maxf(maxy, p.y)
		if touches and maxz > float(box["z0"]) and minz < maxf(float(box["z1"]), float(box["z_top"])) and maxy > float(box["y0"]) and miny < float(box["y1"]):
			return side
	return 0.0


static func _faces_out(tri: Array, side: float) -> bool:
	var a: Vector3 = tri[0]["p"]
	var b: Vector3 = tri[1]["p"]
	var c: Vector3 = tri[2]["p"]
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		n = (tri[0]["n"] as Vector3)
	# Godot winds front faces clockwise, so the geometric normal is -(b - a) x (c - a); the stored
	# normal settles which way a face points when the winding is unknown.
	var stored: Vector3 = (tri[0]["n"] as Vector3) + (tri[1]["n"] as Vector3) + (tri[2]["n"] as Vector3)
	var normal := stored if stored.length_squared() > 1e-6 else -n
	return side * normal.normalized().x > FACING


## Cuts a triangle by the box's four planes: the pieces inside all four into `inside`, the rest
## into `outside` (each a triangle fan of its polygon).
static func _cut(tri: Array, box: Dictionary, inside: Array, outside: Array) -> void:
	var common := [
		[Vector3(0, 0, 1), float(box["z0"])],  # in front of the hinge is body
		[Vector3(0, 1, 0), float(box["y0"])],  # below the sill is body
		[Vector3(0, -1, 0), -float(box["y1"])],  # above the glass is body
	]
	var keep := _keep(tri.duplicate(), common, outside)
	if keep.is_empty():
		return
	# Below the belt the rear edge is vertical; above it, it leans back along the window frame.
	var belt := float(box["belt"])
	var halves := _clip(keep, Vector3(0, -1, 0), -belt)  # [below the belt, above it]
	var z1 := float(box["z1"])
	if not (halves[0] as Array).is_empty():
		_fan(_keep(halves[0], [[Vector3(0, 0, -1), -z1]], outside), inside)
	if not (halves[1] as Array).is_empty():
		# The plane through (belt, z1) and (top, z_top), keeping what is in front of it.
		var n := Vector3(0, float(box["z_top"]) - z1, -(float(box["y1"]) - belt)).normalized()
		var d := n.dot(Vector3(0, belt, z1))
		_fan(_keep(halves[1], [[n, d]], outside), inside)


## Clips `poly` by each plane in turn, fanning what falls outside into `outside`; returns what is
## left inside all of them ([] when nothing is).
static func _keep(poly: Array, planes: Array, outside: Array) -> Array:
	var keep := poly
	for pl: Array in planes:
		var parts := _clip(keep, pl[0], pl[1])
		if not (parts[1] as Array).is_empty():
			_fan(parts[1], outside)
		keep = parts[0]
		if keep.is_empty():
			return []
	return keep


## Splits a polygon (vertex dictionaries) by the plane n·p = d: [the part with n·p >= d, the rest].
static func _clip(poly: Array, n: Vector3, d: float) -> Array:
	var front: Array = []
	var back: Array = []
	var count := poly.size()
	for i in range(count):
		var a: Dictionary = poly[i]
		var b: Dictionary = poly[(i + 1) % count]
		var da := n.dot(a["p"]) - d
		var db := n.dot(b["p"]) - d
		if da >= 0.0:
			front.append(a)
		else:
			back.append(a)
		if (da >= 0.0) != (db >= 0.0):
			var t := da / (da - db)
			var m := _lerp_vertex(a, b, t)
			front.append(m)
			back.append(m)
	return [front if front.size() >= 3 else [], back if back.size() >= 3 else []]


static func _lerp_vertex(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	return {"p": (a["p"] as Vector3).lerp(b["p"], t), "n": (a["n"] as Vector3).lerp(b["n"], t).normalized(),
		"c": (a["c"] as Color).lerp(b["c"], t), "uv": (a["uv"] as Vector2).lerp(b["uv"], t)}


static func _fan(poly: Array, into: Array) -> void:
	for i in range(1, poly.size() - 1):
		into.append([poly[0], poly[i], poly[i + 1]])


## ---- the inside of the door and the opening ----


## Grows the door a little past its cut, and stands it a hair proud of the body, so a shut door
## covers the seam: the door and the body end on the same cut line, and from a rear angle a seated
## driver showed through the hairline between them.
static func _overlap(door: Array, box: Dictionary) -> void:
	var side := float(box["side"])
	var centre := Vector3(0.0, (float(box["y0"]) + float(box["y1"])) * 0.5, (float(box["z0"]) + float(box["z1"])) * 0.5)
	for s in range(SURFACES):
		var tris: Array = (door[s] as _Tris).tris
		for k in range(tris.size()):
			# New corners for each triangle: a cut's fan shares its corners between triangles, and
			# moving a shared corner in place moved it once per triangle.
			var moved: Array = []
			for v: Dictionary in tris[k]:
				var p: Vector3 = v["p"]
				var copy := v.duplicate()
				copy["p"] = Vector3(p.x + side * DOOR_PROUD_M, centre.y + (p.y - centre.y) * DOOR_GROW, centre.z + (p.z - centre.z) * DOOR_GROW)
				moved.append(copy)
			tris[k] = moved


## A dark card on the door's inside: its outer skin, flipped and pushed in, so the door has an
## inside when it swings open.
static func _add_card(door: Array, box: Dictionary) -> void:
	var side := float(box["side"])
	var card := _Tris.new()
	for s in range(SURFACES):
		for tri: Array in (door[s] as _Tris).tris:
			var flipped: Array = []
			for k in [0, 2, 1]:
				var v: Dictionary = tri[k]
				flipped.append({"p": (v["p"] as Vector3) - Vector3(side * CARD_INSET_M, 0, 0), "n": -(v["n"] as Vector3),
					"c": CARD_COLOR, "uv": v["uv"]})
			card.add(flipped)
	for tri: Array in card.tris:
		(door[1] as _Tris).add(tri)


## A dark cabin behind the openings (add-car-doors-and-pull-outs 1.4): an inward-facing box (floor,
## side walls, rear wall, headliner) from the dashboard to behind the front seats, with the back of
## the dashboard and the two front seats in it. Inward faces only, so from outside the near wall
## is culled and an open door shows into the cabin. Returns {driver_seat: Vector3 (the seat's
## top, where a driver's hips go), bounds: AABB}.
static func _add_cabin(body: Array, entry: Dictionary, left: Dictionary, right: Dictionary, mesh: ArrayMesh) -> Dictionary:
	var d: Dictionary = entry["dims"]
	var half_w := minf(absf(float(left["x_out"])), absf(float(right["x_out"]))) - CABIN_WALL_IN_M
	var floor_y := float(left["y0"]) - CABIN_FLOOR_DROP_M  # a step down over the sill, as in a real car
	# but never below the body's side, or the floor shows under it (the SUV, van and pickup).
	floor_y = maxf(floor_y, _side_bottom(mesh, float(left["z0"]), float(left["z1"]), half_w) + CABIN_FLOOR_ABOVE_SIDE_M)
	var roof_y := float(left["y1"]) - 0.02
	# The cabin starts just inside the opening: ahead of it the body narrows toward the
	# windscreen, and a cabin that started there poked its corners and dashboard out (the SUV).
	var z_front := float(left["z0"]) + CABIN_FRONT_IN_M
	# Nor may it be wider than the body along the opening down at the floor: under the sill a
	# body may be tucked in (the SUV's rocker).
	for side: float in [-1.0, 1.0]:
		var box: Dictionary = left if side < 0.0 else right
		var z0 := float(box["z0"])
		var y0 := float(box["y0"])
		var ext := absf(_side_extent(mesh, side, z0, float(box["z1"]), floor_y, y0 + 0.05, half_w + CABIN_WALL_IN_M))
		half_w = minf(half_w, ext - CABIN_WALL_IN_M)
	var z_rear := maxf(float(left["z1"]), float(left["z_top"])) + CABIN_BEHIND_M
	var wall := _cab_wall(mesh, float(left["z0"]), float(left["y1"]) - TOP_ABOVE_GLASS_M, float(d.get("width_m", 1.8)) * 0.5)
	if wall < INF:
		z_rear = minf(z_rear, wall - 0.05)  # a van's or truck's cab ends at the box
	z_rear = minf(z_rear, float(d.get("length_m", 4.5)) * 0.5 - 0.3)
	var lo := Vector3(-half_w, floor_y, z_front)
	var hi := Vector3(half_w, roof_y, z_rear)
	# The cabin's profile along the car: up the front to the belt, back under the windscreen to
	# the roof, along the roof, down the rear, along the floor.
	var belt := float(left["belt"])
	var screen_top := minf(z_front + CABIN_SCREEN_RUN_M, z_rear - 0.2)
	# Car sides lean in above the belt (tumblehome): the upper cabin is narrower than the lower.
	var half_top := maxf(half_w - CABIN_TOP_IN_M, half_w * 0.6)
	# The footwell runs forward under the dashboard, lower and narrower, so a driver's legs reach
	# the pedals instead of ending at the cabin's front wall (they looked cut short).
	var well_top := floor_y + FOOTWELL_HEIGHT_M
	var z_well := z_front - FOOTWELL_DEPTH_M
	var half_well := maxf(half_w - FOOTWELL_IN_M, half_w * 0.5)
	_prism(body[1], [Vector2(floor_y, z_front), Vector2(well_top, z_front), Vector2(belt, z_front), Vector2(belt, z_rear), Vector2(floor_y, z_rear)], half_w, CABIN_COLOR, [0, 2])
	_prism(body[1], [Vector2(floor_y, z_well), Vector2(well_top, z_well), Vector2(well_top, z_front), Vector2(floor_y, z_front)], half_well, CABIN_COLOR, [2])
	var room := Vector3(0.0, (floor_y + belt) * 0.5, (z_front + z_rear) * 0.5)
	for sgn: float in [-1.0, 1.0]:  # the front wall beside the footwell
		_inward_quad(body[1], [Vector3(sgn * half_well, floor_y, z_front), Vector3(sgn * half_w, floor_y, z_front), Vector3(sgn * half_w, well_top, z_front), Vector3(sgn * half_well, well_top, z_front)], room, CABIN_COLOR)
	# Above the belt the walls lean in to the roof (no shelf at the belt: a flat one read as a bar
	# across the cab).
	_leaning_prism(body[1], [Vector2(belt, z_front), Vector2(roof_y, screen_top), Vector2(roof_y, z_rear), Vector2(belt, z_rear)],
		belt, roof_y, half_w, half_top, CABIN_COLOR, [3])
	# The dashboard under the windscreen: its back (toward the seats) and its top only. Ends would
	# face out through the door's skin where the body narrows at the front (they showed as a grey
	# panel on the SUV), and nobody inside sees them.
	var dash_top := maxf(belt, well_top + 0.1)
	var dash_back := z_front + CABIN_DASH_M
	var dash_w := half_w - CABIN_DASH_IN_M  # in from the walls: the door's skin narrows here
	_inward_quad(body[1], [Vector3(-dash_w, well_top, dash_back), Vector3(dash_w, well_top, dash_back), Vector3(dash_w, dash_top, dash_back), Vector3(-dash_w, dash_top, dash_back)],
		Vector3(0.0, dash_top, dash_back + 1.0), CABIN_TRIM_COLOR)
	_inward_quad(body[1], [Vector3(-dash_w, dash_top, z_front), Vector3(dash_w, dash_top, z_front), Vector3(dash_w, dash_top, dash_back), Vector3(-dash_w, dash_top, dash_back)],
		Vector3(0.0, dash_top + 1.0, (z_front + dash_back) * 0.5), CABIN_TRIM_COLOR)
	# The front seats: a cushion and a back each, behind the hinge.
	var seat_z := float(left["z0"]) + (z_rear - float(left["z0"])) * SEAT_AT
	var seat_top := floor_y + SEAT_HEIGHT_M
	var driver := Vector3.ZERO
	for side: float in [-1.0, 1.0]:
		var cx := side * half_w * 0.48
		var sw := minf(SEAT_WIDTH_M, half_w * 0.8)
		_box_faces(body[1], Vector3(cx - sw * 0.5, floor_y, seat_z - SEAT_DEPTH_M * 0.5), Vector3(cx + sw * 0.5, seat_top, seat_z + SEAT_DEPTH_M * 0.5), false, CABIN_TRIM_COLOR)
		var back_z := seat_z + SEAT_DEPTH_M * 0.5
		_box_faces(body[1], Vector3(cx - sw * 0.5, seat_top, back_z), Vector3(cx + sw * 0.5, minf(seat_top + SEAT_BACK_M, roof_y - 0.08), back_z + 0.12), false, CABIN_TRIM_COLOR)
		if side < 0.0:
			driver = Vector3(cx, seat_top, seat_z)
	return {"driver_seat": driver, "bounds": AABB(lo, hi - lo)}


## A room shaped by `profile` ((y, z) points around the cabin's side, in order) extruded across
## -half_w..half_w, every face looking inward; the edges in `open_edges` get no face.
static func _prism(into: _Tris, profile: Array, half_w: float, colour: Color, open_edges: Array = []) -> void:
	var n := profile.size()
	var centre := Vector2.ZERO
	for p: Vector2 in profile:
		centre += p
	centre /= float(n)
	var mid := Vector3(0.0, centre.x, centre.y)
	# Around the profile: a quad across the width for each edge.
	for i in range(n):
		if open_edges.has(i):
			continue  # left open where another part of the cabin joins on
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % n]
		var q := [Vector3(-half_w, a.x, a.y), Vector3(half_w, a.x, a.y), Vector3(half_w, b.x, b.y), Vector3(-half_w, b.x, b.y)]
		_inward_quad(into, q, mid, colour)
	# The two side walls: fans of the profile at each end.
	for x: float in [-half_w, half_w]:
		for i in range(1, n - 1):
			var t := [Vector3(x, profile[0].x, profile[0].y), Vector3(x, profile[i].x, profile[i].y), Vector3(x, profile[i + 1].x, profile[i + 1].y)]
			_inward_tri(into, t, mid, colour)


## Like _prism, but the width narrows with height: `half_lo` at `y_lo` to `half_hi` at `y_hi`, so the
## side walls lean in.
static func _leaning_prism(into: _Tris, profile: Array, y_lo: float, y_hi: float, half_lo: float, half_hi: float, colour: Color, open_edges: Array = []) -> void:
	var width := func(y: float) -> float: return lerpf(half_lo, half_hi, clampf((y - y_lo) / maxf(y_hi - y_lo, 0.001), 0.0, 1.0))
	var n := profile.size()
	var centre := Vector2.ZERO
	for p: Vector2 in profile:
		centre += p
	centre /= float(n)
	var mid := Vector3(0.0, centre.x, centre.y)
	for i in range(n):
		if open_edges.has(i):
			continue
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % n]
		var wa: float = width.call(a.x)
		var wb: float = width.call(b.x)
		_inward_quad(into, [Vector3(-wa, a.x, a.y), Vector3(wa, a.x, a.y), Vector3(wb, b.x, b.y), Vector3(-wb, b.x, b.y)], mid, colour)
	for sgn: float in [-1.0, 1.0]:
		for i in range(1, n - 1):
			var pts: Array = []
			for k in [0, i, i + 1]:
				var p: Vector2 = profile[k]
				pts.append(Vector3(sgn * float(width.call(p.x)), p.x, p.y))
			_inward_tri(into, pts, mid, colour)


## A quad (two triangles) wound to face `inside`.
static func _inward_quad(into: _Tris, q: Array, inside: Vector3, colour: Color) -> void:
	_inward_tri(into, [q[0], q[1], q[2]], inside, colour)
	_inward_tri(into, [q[0], q[2], q[3]], inside, colour)


## A triangle whose front face looks toward `inside` (Godot draws clockwise-wound fronts: the
## front's normal is (c - a) x (b - a)).
static func _inward_tri(into: _Tris, t: Array, inside: Vector3, colour: Color) -> void:
	var a: Vector3 = t[0]
	var b: Vector3 = t[1]
	var c: Vector3 = t[2]
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot(inside - a) < 0.0:
		var swap := b
		b = c
		c = swap
		n = -n
	n = n.normalized()
	into.add([{"p": a, "n": n, "c": colour, "uv": Vector2.ZERO}, {"p": b, "n": n, "c": colour, "uv": Vector2.ZERO},
		{"p": c, "n": n, "c": colour, "uv": Vector2.ZERO}])


## Six faces of the box `lo`..`hi`, facing out (a solid), in `colour`.
static func _box_faces(into: _Tris, lo: Vector3, hi: Vector3, _inward: bool, colour: Color) -> void:
	var c := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z),
		Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]
	var centre := (lo + hi) * 0.5
	for f: Array in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [0, 1, 5, 4], [3, 7, 6, 2]]:
		var q := [c[f[0]], c[f[1]], c[f[2]], c[f[3]]]
		# Facing out: wind toward a point beyond the face, away from the box's centre.
		var face_mid: Vector3 = (q[0] + q[1] + q[2] + q[3]) * 0.25
		_inward_quad(into, q, face_mid + (face_mid - centre), colour)


## ---- mesh in and out ----


## The surface's triangles as [vertex, vertex, vertex] with {p, n, c, uv}.
static func _triangles(mesh: ArrayMesh, s: int) -> Array:
	var arrays := mesh.surface_get_arrays(s)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var col: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var order: PackedInt32Array = idx
	if order.is_empty():
		order.resize(pos.size())
		for i in range(pos.size()):
			order[i] = i
	var out: Array = []
	for t in range(0, order.size() - 2, 3):
		var tri: Array = []
		for k in range(3):
			var i := order[t + k]
			tri.append({"p": pos[i], "n": nrm[i] if i < nrm.size() else Vector3.ZERO,
				"c": col[i] if i < col.size() else Color.WHITE, "uv": uvs[i] if i < uvs.size() else Vector2.ZERO})
		out.append(tri)
	return out


## Four surfaces with the source mesh's materials, vertices moved by -`origin`. An empty surface
## gets one zero-area triangle so every part keeps the same four surfaces (paint is surface 0).
static func _commit(parts: Array, source: ArrayMesh, origin: Vector3) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for s in range(SURFACES):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tris: Array = (parts[s] as _Tris).tris
		if tris.is_empty():
			# A zero-area triangle on an existing vertex, so it can't draw a sliver anywhere.
			var at := _any_vertex(parts) - origin
			for k in range(3):
				st.set_normal(Vector3.UP)
				st.set_color(Color.WHITE)
				st.set_uv(Vector2.ZERO)
				st.add_vertex(at)
		for tri: Array in tris:
			for v: Dictionary in tri:
				st.set_normal(v["n"])
				st.set_color(v["c"])
				st.set_uv(v["uv"])
				st.add_vertex((v["p"] as Vector3) - origin)
		st.commit(mesh)
		if s < source.get_surface_count():
			mesh.surface_set_material(s, source.surface_get_material(s))
	return mesh


static func _any_vertex(parts: Array) -> Vector3:
	for p: _Tris in parts:
		if not p.tris.is_empty():
			return p.tris[0][0]["p"]
	return Vector3.ZERO


## Triangle count of a mesh (tests and budgets).
static func triangle_count(mesh: ArrayMesh) -> int:
	var n := 0
	for s in range(mesh.get_surface_count()):
		n += _triangles(mesh, s).size()
	return n


class _Tris:
	extends RefCounted
	var tris: Array = []

	func add(tri: Array) -> void:
		tris.append(tri)
