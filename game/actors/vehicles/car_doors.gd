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
const CARD_INSET_M := 0.05  # the door's inner card sits this far inside its outer skin
const LINER_INSET_M := 0.12  # the liner behind an open door sits this far inside the side
const CARD_COLOR := Color(0.12, 0.12, 0.13)
const LINER_COLOR := Color(0.05, 0.05, 0.06)
const SURFACES := 4
const BELT_SHARE := 0.55  # the window's bottom (the belt line), as a share of the door's height
const LEAN_M := 0.10  # how far the rear edge leans back from the belt to the top (dims door_lean_m)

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
	return {"z0": z0, "z1": z1, "y0": y0, "y1": top, "belt": belt, "z_top": z1 + lean, "x_in": side * (absf(x_out) - DEPTH_M),
		"x_out": x_out, "side": side, "hinge": Vector3(x_out, 0.0, z0)}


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
		_add_liner(body, door, box)
		_add_card(door, box)
		out["left" if side < 0.0 else "right"] = _commit(door, mesh, box["hinge"])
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
			if p.z >= z0 and p.z <= z1 and side * p.x > half_w - DEPTH_M:
				top = maxf(top, p.y)
	return top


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


## A dark panel facing out behind the opening: the door's own outer skin pushed inside the side,
## so it fills the opening's exact shape (a sloped pillar, a curved sill) and an open door shows
## the cabin's dark instead of through the car.
static func _add_liner(body: Array, door: Array, box: Dictionary) -> void:
	var side := float(box["side"])
	var push := Vector3(side * LINER_INSET_M, 0, 0)
	for s in range(SURFACES):
		for tri: Array in (door[s] as _Tris).tris:
			if (tri[0]["c"] as Color) == CARD_COLOR:
				continue  # the card is the door's inside, not its skin
			var moved: Array = []
			for v: Dictionary in tri:
				moved.append({"p": (v["p"] as Vector3) - push, "n": v["n"], "c": LINER_COLOR, "uv": v["uv"]})
			(body[1] as _Tris).add(moved)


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
