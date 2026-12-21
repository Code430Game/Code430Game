class_name HouseBuilder
extends RefCounted
## House geometry uses a frontage-aligned rectangle, with a common roof profile for
## attached units. The actual footprint still supplies the walls and collision.

const CONFIG: JSON = preload("res://assets/buildings/kit/houses.json")
const CLAPBOARD := 4
const SLATE := 5
const STUCCO := 6
const EPSILON := 0.0001


class Hint:
	var kind: String
	var storeys: float
	var front_edge: int
	var party_walls: PackedInt32Array
	var door: Vector2
	var setback_m: float
	var street: String


class Group:
	var key: String
	var axis: Vector2
	var depth: Vector2
	var eave_y: float
	var ridge_y: float
	var pitch: float
	var finish: Dictionary
	var allow_clapboard := true
	var paint_tint := Color.TRANSPARENT
	var _finish_source: String
	var _paint_source: String


class Form:
	var front: int
	var edges: Array[FacadeTiler.Edge]
	var axis: Vector2
	var side: Vector2
	var span: Rect2
	var eave_y: float
	var ridge_y: float
	var ridge_at: float
	var pitch: float
	var hip: Vector2
	var overhang_lo: Vector2
	var overhang_hi: Vector2
	var dormer: FacadeTiler.Edge
	var dormer_sill: float
	var dormer_top: float
	var pitched: bool

	## Height of the main roof at a plan point, including a hipped end if present.
	func roof_y(point: Vector2) -> float:
		var x := point.dot(axis)
		var y := ridge_y - absf(point.dot(side) - ridge_at) * pitch
		var ends := Vector2(span.position.x - overhang_lo.x, span.end.x + overhang_hi.x)
		if hip.x > EPSILON:
			y = minf(y, _hip_height(x - ends.x, hip.x))
		if hip.y > EPSILON:
			y = minf(y, _hip_height(ends.y - x, hip.y))
		return y

	func _hip_height(distance: float, inset: float) -> float:
		var end_y := ridge_y - maxf(ridge_at - span.position.y + overhang_lo.y,
			span.end.y + overhang_hi.y - ridge_at) * pitch
		return lerpf(end_y, ridge_y, distance / inset)


class Entry:
	var edge: FacadeTiler.Edge
	var door: Vector2
	var opening: Vector2
	var deck: Vector2
	var rise: float
	var grade_y: float
	var depth: float
	var steps_depth: float
	var steps_width: float
	var porch: bool

	## Centre of the lowest tread's outside edge, in map coordinates.
	func bottom_step() -> Vector2:
		return door + edge.outward * (depth + steps_depth)

	## Absolute height of the landing and entrance sill.
	func deck_y() -> float:
		return edge.building.ground_y + rise

	## Absolute step rise from the path to the deck.
	func stair_rise() -> float:
		return deck_y() - grade_y

	## One or two treads for a landing close to grade, or zero to use the kit staircase.
	func short_step_count() -> int:
		var step := float(CONFIG.data["short_step_rise_m"])
		var count := maxi(1, ceili(stair_rise() / step))
		return count if count <= 2 else 0

	## Oriented boxes for the landing, followed by each individual stair tread.
	func collision_boxes() -> Array[Array]:
		var ground_y := edge.building.ground_y
		var deck_bottom := minf(grade_y, deck_y() - float(CONFIG.data["deck_edge_m"]))
		var boxes: Array[Array] = [
			[_box_at((deck.x + deck.y) * 0.5, depth * 0.5, (deck_y() + deck_bottom) * 0.5 - ground_y),
				Vector3(deck.y - deck.x, deck_y() - deck_bottom, depth)],
		]
		var runs: Array = CONFIG.data["step_tread_fractions"]
		var heights: Array = CONFIG.data["step_height_fractions"]
		var count := short_step_count()
		if count == 1:
			runs = [1.0]
			heights = [1.0]
		elif count == 2:
			runs = [0.5, 1.0]
			heights = [1.0, 0.5]
		var door_offset := (opening.x + opening.y) * 0.5
		var start := 0.0
		for i: int in range(runs.size()):
			var end := steps_depth * float(runs[i])
			var height := stair_rise() * float(heights[i])
			boxes.append([_box_at(door_offset, depth + (start + end) * 0.5, grade_y + height * 0.5 - ground_y),
				Vector3(steps_width, height, end - start)])
			start = end
		return boxes

	func _box_at(offset: float, distance: float, height: float) -> Transform3D:
		var front_direction := Vector3(edge.outward.x, 0.0, edge.outward.y)
		return Transform3D(Basis(Vector3.UP.cross(front_direction), Vector3.UP, front_direction),
			FacadeTiler.edge_point(edge, offset, height, distance))


## Whether the pack or its legacy kind assigns a house facade.
static func is_house(b: BuildingBuilder.Building) -> bool:
	return b.house != null or (b.facade.style == "house" if b.facade != null
		else b.kind in BuildingBuilder.HOUSE_KINDS and b.kind != "residential")


## Index of the street-facing edge, with a deterministic fallback for legacy packs.
static func front_edge(b: BuildingBuilder.Building) -> int:
	var ring := b.rings[0]
	if b.house != null and b.house.front_edge >= 0 and b.house.front_edge < ring.size():
		return b.house.front_edge
	if b.entrance != null and b.entrance.edge >= 0 and b.entrance.edge < ring.size():
		return b.entrance.edge
	var best := 0
	for i: int in range(1, ring.size()):
		if ring[i].distance_squared_to(ring[(i + 1) % ring.size()]) > ring[best].distance_squared_to(ring[(best + 1) % ring.size()]):
			best = i
	return best


## Imported party-wall indices plus the reciprocals discovered while joining a row.
static func party_walls(b: BuildingBuilder.Building) -> PackedInt32Array:
	if b.house != null:
		return b.shared_house_edges if not b.shared_house_edges.is_empty() else b.house.party_walls
	return PackedInt32Array()


## Nominal eave level, rounded to whole floors for a cottage whose half-storey is in the roof.
static func wall_top(b: BuildingBuilder.Building) -> float:
	if b.house == null:
		return b.ground_y + b.height_m
	var storeys := 1.0 if b.house.kind in ["bungalow", "cottage"] else maxf(1.0, b.house.storeys)
	return b.ground_y + storeys * float(CONFIG.data["storey_m"])


## Groups only the attached house hints, reusing the facade tiler's spatial party-wall index.
static func group_attached(buildings: Array[BuildingBuilder.Building]) -> void:
	var attached: Array[BuildingBuilder.Building] = []
	for b: BuildingBuilder.Building in buildings:
		b.house_group = null
		b.shared_house_edges.clear()
		if b.house != null and b.house.kind in ["semi", "terrace"]:
			b.shared_house_edges = b.house.party_walls.duplicate()
			attached.append(b)
	var index := FacadeTiler.new(attached)
	var parents: Dictionary[BuildingBuilder.Building, BuildingBuilder.Building] = {}
	var overlap := float(CONFIG.data["party_overlap_ratio"])
	for b: BuildingBuilder.Building in attached:
		parents[b] = b
	for b: BuildingBuilder.Building in attached:
		var edges := index.edges_for(b)
		for edge: FacadeTiler.Edge in edges:
			if edge.index not in b.house.party_walls:
				if not b.house.party_walls.is_empty():
					continue
				var front := edges[front_edge(b)]
				if absf(edge.outward.dot(front.along)) < float(CONFIG.data["gable_facing_cos"]):
					continue
			var adjacent := index.party_neighbours(edge)
			for other: FacadeTiler.Edge in adjacent:
				var span: Rect2 = adjacent[other]
				if span.position.y >= wall_top(b) or span.end.y <= b.ground_y:
					continue
				var both_tagged := edge.index in b.house.party_walls and other.index in other.building.house.party_walls
				if not both_tagged and span.size.x < maxf(edge.length, other.length) * overlap:
					continue
				if edge.index not in b.shared_house_edges:
					b.shared_house_edges.append(edge.index)
				if other.index not in other.building.shared_house_edges:
					other.building.shared_house_edges.append(other.index)
				var left := _root(parents, b)
				var right := _root(parents, other.building)
				if left != right:
					if left.id < right.id:
						parents[right] = left
					else:
						parents[left] = right
	var groups: Dictionary[BuildingBuilder.Building, Group] = {}
	for b: BuildingBuilder.Building in attached:
		var owner := _root(parents, b)
		var group: Group = groups.get(owner)
		if group == null:
			group = Group.new()
			group.key = owner.id
			group.axis = index.edges_for(owner)[front_edge(owner)].along
			if group.axis.is_zero_approx():
				group.axis = BuildingBuilder.oriented_box(owner.rings[0]).get("axis", Vector2.RIGHT)
			group.depth = Vector2(INF, -INF)
			group.eave_y = -INF
			group.finish = _weighted(CONFIG.data["wall_finishes"], _sample(owner.id, "wall"))
			groups[owner] = group
		var finish := _tagged_finish(b)
		if not finish.is_empty() and (group._finish_source.is_empty() or b.id < group._finish_source):
			group.finish = finish
			group._finish_source = b.id
		var tint := _tagged_paint(b)
		if tint != Color.TRANSPARENT and (group._paint_source.is_empty() or b.id < group._paint_source):
			group.paint_tint = tint
			group._paint_source = b.id
		var depth_axis := Vector2(-group.axis.y, group.axis.x)
		var range_m := _axis_range(b.rings[0], depth_axis)
		group.depth = Vector2(minf(group.depth.x, range_m.x), maxf(group.depth.y, range_m.y))
		group.eave_y = maxf(group.eave_y, wall_top(b))
		group.allow_clapboard = group.allow_clapboard and _can_use_clapboard(b)
		b.house_group = group
	for group: Group in groups.values():
		if not group.allow_clapboard and int(group.finish["texture"]) == CLAPBOARD:
			group.finish = _seeded_wall(group.key, false)
		var half := (group.depth.y - group.depth.x) * 0.5
		group.pitch = _pitch(group.key, "gable_pitch", half)
		group.ridge_y = group.eave_y + half * group.pitch


static func _root(parents: Dictionary, b: BuildingBuilder.Building) -> BuildingBuilder.Building:
	var root := b
	while parents[root] != root:
		root = parents[root]
	while parents[b] != b:
		var next: BuildingBuilder.Building = parents[b]
		parents[b] = root
		b = next
	return root


static func _axis_range(ring: PackedVector2Array, axis: Vector2) -> Vector2:
	var span := Vector2(INF, -INF)
	for p: Vector2 in ring:
		var offset := p.dot(axis)
		span = Vector2(minf(span.x, offset), maxf(span.y, offset))
	return span


## Seeded slate tint, shared by the units of an attached group.
static func roof_tint(b: BuildingBuilder.Building) -> Color:
	return Color.html(_weighted(CONFIG.data["roof_tints"], _sample(_key(b), "slate"))["colour"])


## Tiled wall finish, shared by the units of an attached group.
static func wall_finish(b: BuildingBuilder.Building) -> Dictionary:
	if b.house_group != null:
		return b.house_group.finish
	var finish := _tagged_finish(b)
	var allow_clapboard := _can_use_clapboard(b)
	if not finish.is_empty() and (allow_clapboard or int(finish["texture"]) != CLAPBOARD):
		return finish
	return _seeded_wall(b.id, allow_clapboard)


static func _can_use_clapboard(b: BuildingBuilder.Building) -> bool:
	var storeys := maxf(b.levels, b.house.storeys if b.house != null else b.height_m / float(CONFIG.data["storey_m"]))
	return (b.kind not in BuildingBuilder.APARTMENT_KINDS and storeys <= float(CONFIG.data["clapboard_max_storeys"])
		and b.footprint_area() <= float(CONFIG.data["clapboard_max_area_m2"]))


static func _seeded_wall(key: String, allow_clapboard: bool) -> Dictionary:
	var choices: Array = CONFIG.data["wall_finishes"]
	if allow_clapboard:
		return _weighted(choices, _sample(key, "wall"))
	var eligible: Array[Dictionary] = []
	var total := 0.0
	for choice: Dictionary in choices:
		if int(choice["texture"]) != CLAPBOARD:
			total += float(choice["weight"])
			eligible.append(choice)
	return _weighted(eligible, _sample(key, "wall") * total)


static func _tagged_finish(b: BuildingBuilder.Building) -> Dictionary:
	var texture: int = int(CONFIG.data["tagged_walls"].get(b.material.strip_edges().to_lower(), -1))
	if texture >= 0:
		for finish: Dictionary in CONFIG.data["wall_finishes"]:
			if int(finish["texture"]) == texture:
				return finish
	return {}


static func _tagged_paint(b: BuildingBuilder.Building) -> Color:
	if b.facade != null and b.facade.colour != Color.TRANSPARENT:
		return b.facade.colour
	return BuildingBuilder.parse_colour(b.colour)


## Seeded paint tint for a painted wall or gable.
static func paint(b: BuildingBuilder.Building, texture: int) -> Color:
	if texture not in [CLAPBOARD, STUCCO]:
		return Color.WHITE
	var tagged := b.house_group.paint_tint if b.house_group != null else _tagged_paint(b)
	if tagged == Color.TRANSPARENT:
		return _palette(_key(b), "paint", "paint")
	var closest := Color.WHITE
	var distance := INF
	for html: String in CONFIG.data["paint"]:
		var colour := Color.html(html)
		var delta := Vector3(colour.r - tagged.r, colour.g - tagged.g, colour.b - tagged.b)
		if delta.length_squared() < distance:
			distance = delta.length_squared()
			closest = colour
	return closest


## Seeded door paint, individual to each entrance.
static func door_paint(b: BuildingBuilder.Building) -> Color:
	return _palette(b.id, "door", "door_paint")


## Per-triangle shader encoding for textured slate, walls and painted gables.
static func texture_id(texture: int, colour: Color) -> Vector2:
	return Vector2(BuildingBuilder.KIT_WALL_FLAG + texture,
		0.0 if colour == Color.WHITE else BuildingBuilder.FACADE_TINT_FLAG)


## World-space wall texture repeat dimensions.
static func wall_repeat(texture: int) -> Vector2:
	var repeat: Array = CONFIG.data["clapboard_repeat_m" if texture == CLAPBOARD else "wall_repeat_m"]
	return Vector2(repeat[0], repeat[1])


static func _key(b: BuildingBuilder.Building) -> String:
	return b.house_group.key if b.house_group != null else b.id


static func _sample(key: String, salt: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key + ":" + salt)
	return rng.randf()


static func _weighted(choices: Array, roll: float) -> Dictionary:
	for choice: Dictionary in choices:
		roll -= float(choice["weight"])
		if roll < 0.0:
			return choice
	return choices.back()


static func _palette(key: String, salt: String, name: String) -> Color:
	var colours: Array = CONFIG.data[name]
	return Color.html(colours[mini(colours.size() - 1, floori(_sample(key, salt) * colours.size()))])


static func _pitch(key: String, name: String, half: float) -> float:
	var limits: Array = CONFIG.data[name]
	return minf(lerpf(limits[0], limits[1], _sample(key, "pitch")),
		BuildingBuilder.ROOF_RISE_MAX_M / maxf(half, EPSILON))


## Shape selection for footprints admitted by the existing pitched-roof limits.
static func roof_kind(b: BuildingBuilder.Building, box: Dictionary) -> String:
	match b.house.kind:
		"detached", "terrace", "cottage":
			return "gable"
		"semi":
			return "semi"
		"bungalow":
			var ratio := float(box["half_long"]) / maxf(float(box["half_short"]), EPSILON)
			return "gable" if ratio >= float(CONFIG.data["bungalow_gable_ratio"]) else "hip"
	return "hip"


## Eave level the extrusion uses: the group's on a pitched group, the full height when the
## pitched roof is refused (except bungalows), else the nominal wall top. Matches form_for.
static func eave_for(b: BuildingBuilder.Building, box: Dictionary, style: String) -> float:
	if b.house == null:
		return wall_top(b)
	var custom := BuildingBuilder.can_pitch(b, box)
	if not custom:
		return wall_top(b) if b.house.kind == "bungalow" else b.ground_y + b.height_m
	if b.house_group != null and style != "flat" and not box.is_empty():
		return b.house_group.eave_y
	return wall_top(b)


## Eave level of a house's extrusion, from its own footprint (see eave_for).
static func eave_of(b: BuildingBuilder.Building) -> float:
	var box := BuildingBuilder.oriented_box(b.rings[0])
	return eave_for(b, box, BuildingBuilder.roof_style_for(b, box))


## Compute the form once for the extrusion and its windows.
static func form_for(b: BuildingBuilder.Building, box: Dictionary, style: String) -> Form:
	var form := Form.new()
	form.front = front_edge(b)
	form.eave_y = eave_for(b, box, style)
	var custom := b.house != null and BuildingBuilder.can_pitch(b, box)
	form.ridge_y = form.eave_y
	form.pitched = style != "flat" and not box.is_empty()
	if not form.pitched:
		return form
	form.edges = FacadeTiler.ring_edges(b)
	var front := form.edges[form.front]
	var group := b.house_group if custom else null
	var party := party_walls(b)
	if not custom or front.along.is_zero_approx():
		form.axis = box["axis"]
	elif group != null and not group.axis.is_zero_approx():
		form.axis = group.axis
	elif b.house.kind == "detached":
		form.axis = -front.outward
	else:
		form.axis = front.along
	form.side = Vector2(-form.axis.y, form.axis.x)
	var x := _axis_range(b.rings[0], form.axis)
	var z := _axis_range(b.rings[0], form.side)
	form.span = Rect2(Vector2(x.x, z.x), Vector2(x.y - x.x, z.y - z.x))
	var eave := float(CONFIG.data["eave_m"])
	form.overhang_lo = Vector2.ONE * eave
	form.overhang_hi = Vector2.ONE * eave
	var hip_ends := Vector2.ONE if style in ["hip", "semi"] else Vector2.ZERO
	for index: int in party:
		if index < 0 or index >= form.edges.size():
			continue
		var normal := form.edges[index].outward
		var along := normal.dot(form.axis)
		if absf(along) >= absf(normal.dot(form.side)):
			if along < 0.0:
				form.overhang_lo.x = 0.0
				hip_ends.x = 0.0
			else:
				form.overhang_hi.x = 0.0
				hip_ends.y = 0.0
		elif normal.dot(form.side) < 0.0:
			form.overhang_lo.y = 0.0
		else:
			form.overhang_hi.y = 0.0
	var depth := group.depth if group != null else z
	var half := (depth.y - depth.x) * 0.5
	form.ridge_at = (depth.x + depth.y) * 0.5
	form.pitch = group.pitch if group != null else _pitch(b.id, "hip_pitch" if style == "hip" else "gable_pitch", half)
	if not custom:
		form.pitch = clampf(half * float(CONFIG.data["legacy_pitch"]),
			float(CONFIG.data["legacy_min_rise_m"]), BuildingBuilder.ROOF_RISE_MAX_M) / maxf(half, EPSILON)
	form.eave_y = group.eave_y if group != null else form.eave_y
	form.ridge_y = group.ridge_y if group != null else form.eave_y + half * form.pitch
	var length := form.span.size.x + form.overhang_hi.x + form.overhang_lo.x
	var inset := minf(half * float(CONFIG.data["hip_inset_ratio"]), length / maxf(1.0, hip_ends.x + hip_ends.y))
	form.hip = hip_ends * inset
	if custom and b.house.kind == "cottage":
		_add_dormer(form, front)
	return form


static func _add_dormer(form: Form, front: FacadeTiler.Edge) -> void:
	var mid := (front.a + front.b) * 0.5
	var inward := -front.outward
	var p := mid + inward * float(CONFIG.data["dormer_inset_m"])
	var half := minf(front.length, float(CONFIG.data["dormer_width_m"])) * 0.5
	form.dormer = FacadeTiler.Edge.new(front.building, p - front.along * half, p + front.along * half,
		signf(front.outward.dot(Vector2(front.along.y, -front.along.x))))
	form.dormer_sill = form.roof_y(p)
	form.dormer_top = form.dormer_sill + float(CONFIG.data["dormer_height_m"])


## Add the slate slopes, footprint wall infill and the centered cottage dormer.
static func pitched_mesh(b: BuildingBuilder.Building, form: Form, out: RoadMeshBuilder.ChunkTriangles) -> void:
	var lo := form.span.position - form.overhang_lo
	var hi := form.span.end + form.overhang_hi
	var ridge_at := clampf(form.ridge_at, lo.y, hi.y)
	var a := _roof_point(form, lo.x, lo.y)
	var d := _roof_point(form, lo.x, hi.y)
	var c := _roof_point(form, hi.x, hi.y)
	var e := _roof_point(form, hi.x, lo.y)
	var first := _roof_point(form, lo.x + form.hip.x, ridge_at)
	var last := _roof_point(form, hi.x - form.hip.y, ridge_at)
	var tint := roof_tint(b)
	var thickness := float(CONFIG.data["roof_thickness_m"])
	_roof_quad(out, a, e, last, first, tint, thickness)
	_roof_quad(out, c, d, first, last, tint, thickness)
	if form.hip.x > EPSILON:
		_roof_triangle(out, d, a, first, tint, thickness)
	if form.hip.y > EPSILON:
		_roof_triangle(out, e, c, last, tint, thickness)

	# Finish the exposed perimeter of the shell. A gable rake follows both slopes
	# to the ridge, while a hip has one straight eave edge at the end.
	if form.overhang_lo.y > 0.0:
		_roof_fascia(out, a, e, _point3(-form.side, 0.0), tint, thickness)
	if form.overhang_hi.y > 0.0:
		_roof_fascia(out, c, d, _point3(form.side, 0.0), tint, thickness)
	if form.overhang_lo.x > 0.0:
		if form.hip.x > EPSILON:
			_roof_fascia(out, d, a, _point3(-form.axis, 0.0), tint, thickness)
		else:
			_roof_fascia(out, d, first, _point3(-form.axis, 0.0), tint, thickness)
			_roof_fascia(out, first, a, _point3(-form.axis, 0.0), tint, thickness)
	if form.overhang_hi.x > 0.0:
		if form.hip.y > EPSILON:
			_roof_fascia(out, e, c, _point3(form.axis, 0.0), tint, thickness)
		else:
			_roof_fascia(out, e, last, _point3(form.axis, 0.0), tint, thickness)
			_roof_fascia(out, last, c, _point3(form.axis, 0.0), tint, thickness)

	var texture := int(wall_finish(b)["texture"])
	var painted_gable := (texture in [0, 1] and _can_use_clapboard(b)
		and _sample(b.id, "gable") < float(CONFIG.data["gable_clapboard_rate"]))
	var gable := CLAPBOARD if painted_gable else texture
	var gable_colour := _palette(b.id, "gable_paint", "gable_paint") if painted_gable else paint(b, gable)
	for edge: FacadeTiler.Edge in form.edges:
		var end := is_gable(form, edge)
		var finish := gable if end else texture
		var colour := gable_colour if end else paint(b, texture)
		var across := (edge.b - edge.a).dot(form.side)
		var split := (form.ridge_at - edge.a.dot(form.side)) / across if absf(across) > EPSILON else INF
		if split > EPSILON and split < 1.0 - EPSILON:
			_rim(out, form, edge, edge.a, edge.a.lerp(edge.b, split), finish, colour)
			_rim(out, form, edge, edge.a.lerp(edge.b, split), edge.b, finish, colour)
		else:
			_rim(out, form, edge, edge.a, edge.b, finish, colour)
	if form.dormer != null:
		_dormer_mesh(out, b, form, gable, gable_colour, tint, thickness)


## Whether this wall faces a gable end, rather than a slope or hip.
static func is_gable(form: Form, edge: FacadeTiler.Edge) -> bool:
	var end := edge.outward.dot(form.axis)
	var facing := float(CONFIG.data["gable_facing_cos"])
	return (end < -facing and form.hip.x < EPSILON) or (end > facing and form.hip.y < EPSILON)


static func _roof_point(form: Form, x: float, z: float) -> Vector3:
	var p := form.axis * x + form.side * z
	return _point3(p, form.roof_y(p))


static func _rim(out: RoadMeshBuilder.ChunkTriangles, form: Form, edge: FacadeTiler.Edge,
		a: Vector2, b: Vector2, texture: int, colour: Color) -> void:
	# The main walls rise to the shared eave. A gable or staggered unit fills the space above.
	var base := form.eave_y
	var ay := maxf(base, form.roof_y(a))
	var by := maxf(base, form.roof_y(b))
	_wall_quad(out, edge, _point3(a, base), _point3(b, base), _point3(b, by), _point3(a, ay),
		colour, texture)


static func _dormer_mesh(out: RoadMeshBuilder.ChunkTriangles, b: BuildingBuilder.Building,
		form: Form, texture: int, colour: Color, tint: Color, thickness: float) -> void:
	var front := form.dormer
	var a := _point3(front.a, form.dormer_top)
	var c := _point3(front.b, form.dormer_top)
	var peak := (a + c) * 0.5 + Vector3.UP * float(CONFIG.data["dormer_rise_m"])
	var distance := absf(form.ridge_at - ((front.a + front.b) * 0.5).dot(form.side))
	var back := _point3(-front.outward * distance, 0.0)
	var aa := _point3(front.a, form.dormer_sill)
	var cc := _point3(front.b, form.dormer_sill)
	_wall_quad(out, front, aa, cc, c, a, colour, texture)
	_wall_triangle(out, front, a, c, peak, colour, texture)
	_wall_quad(out, FacadeTiler.Edge.new(b, front.a - front.outward * distance, front.a, 1.0),
		aa + back, aa, a, a + back, colour, texture)
	_wall_quad(out, FacadeTiler.Edge.new(b, front.b, front.b - front.outward * distance, 1.0),
		cc, cc + back, c + back, c, colour, texture)
	_roof_quad(out, a, peak, peak + back, a + back, tint, thickness)
	_roof_quad(out, peak, c, c + back, peak + back, tint, thickness)
	var outward := _point3(front.outward, 0.0)
	_roof_fascia(out, a, peak, outward, tint, thickness)
	_roof_fascia(out, peak, c, outward, tint, thickness)
	_roof_fascia(out, a, a + back, _point3(-front.along, 0.0), tint, thickness)
	_roof_fascia(out, c, c + back, _point3(front.along, 0.0), tint, thickness)
	# The rear gable closes the dormer where the main ridge is lower than its peak.
	var rear := FacadeTiler.Edge.new(b, front.b - front.outward * distance, front.a - front.outward * distance, 1.0)
	_wall_triangle(out, rear, c + back, a + back, peak + back, colour, texture)
	_wall_quad(out, rear, cc + back, aa + back, a + back, c + back, colour, texture)


static func _wall_quad(out: RoadMeshBuilder.ChunkTriangles, edge: FacadeTiler.Edge,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color, texture: int) -> void:
	_wall_triangle(out, edge, a, b, c, colour, texture)
	_wall_triangle(out, edge, a, c, d, colour, texture)


static func _wall_triangle(out: RoadMeshBuilder.ChunkTriangles, edge: FacadeTiler.Edge,
		a: Vector3, b: Vector3, c: Vector3, colour: Color, texture: int) -> void:
	var repeat := wall_repeat(texture)
	var along := _point3(edge.along, 0.0)
	_triangle(out, a, b, c, _point3(edge.outward, 0.0), colour,
		Vector2(a.dot(along), a.y) / repeat, Vector2(b.dot(along), b.y) / repeat,
		Vector2(c.dot(along), c.y) / repeat, texture_id(texture, colour))


# The roof liner follows the entire slope. A horizontal strip just at the eave
# leaves the plane transparent to cameras below the rakes or pitched overhangs.
static func _roof_quad(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3,
		c: Vector3, d: Vector3, tint: Color, thickness: float) -> void:
	_roof_triangle(out, a, b, c, tint, thickness)
	_roof_triangle(out, a, c, d, tint, thickness)


static func _roof_triangle(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3,
		c: Vector3, tint: Color, thickness: float) -> void:
	slate_tri(out, a, b, c, tint)
	var down := Vector3.DOWN * thickness
	var trim := Vector2(BuildingBuilder.TRIM_UV2, 0)
	_triangle(out, a + down, b + down, c + down, Vector3.DOWN, tint,
		Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, trim)


static func _roof_fascia(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3,
		outward: Vector3, tint: Color, thickness: float) -> void:
	var down := Vector3.DOWN * thickness
	var trim := Vector2(BuildingBuilder.TRIM_UV2, 0)
	_triangle(out, a, b, b + down, outward, tint, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, trim)
	_triangle(out, a, b + down, a + down, outward, tint, Vector2.ZERO, Vector2.ONE, Vector2.DOWN, trim)


## Slate triangle, wound upwards and tiled along its plane.
static func slate_tri(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3,
		c: Vector3, tint: Color) -> void:
	var cross := (c - a).cross(b - a)
	if absf(cross.y) < EPSILON * EPSILON:
		return
	var normal := cross.normalized() * signf(cross.y)
	var across := Vector3.UP.cross(normal).normalized()
	if across.is_zero_approx():
		across = Vector3.RIGHT
	var slope := normal.cross(across)
	var size: Array = CONFIG.data["slate_repeat_m"]
	var uv_x := across / float(size[0])
	var uv_y := slope / float(size[1])
	_triangle(out, a, b, c, Vector3.UP, tint, Vector2(a.dot(uv_x), a.dot(uv_y)),
		Vector2(b.dot(uv_x), b.dot(uv_y)), Vector2(c.dot(uv_x), c.dot(uv_y)), texture_id(SLATE, tint))


static func _triangle(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3, c: Vector3,
		normal: Vector3, colour: Color, ua: Vector2, ub: Vector2, uc: Vector2, flags: Vector2) -> void:
	var cross := (c - a).cross(b - a)
	if cross.length_squared() < EPSILON * EPSILON:
		return
	if cross.dot(normal) >= 0.0:
		out.add_triangle_uv(a, b, c, colour, ua, ub, uc, flags)
	else:
		out.add_triangle_uv(a, c, b, colour, ua, uc, ub, flags)


static func _point3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## Sample the landing and the toe of the stairs before the chunk or facade workers run.
static func grade_entry(b: BuildingBuilder.Building, openings: Array, sample_height: Callable) -> void:
	b.house_entry_grades = Vector2.INF
	var entry := entry_for(b, openings, [])
	if entry == null:
		return
	var toe := entry.bottom_step()
	var toe_y: float = sample_height.call(toe.x, toe.y)
	var landing_y := toe_y if is_finite(toe_y) else -INF
	for offset: float in [entry.deck.x, (entry.opening.x + entry.opening.y) * 0.5, entry.deck.y]:
		for depth: float in [0.0, entry.depth]:
			var p := FacadeTiler.edge_point(entry.edge, offset, 0.0, depth)
			var y: float = sample_height.call(p.x, p.z)
			if is_finite(y):
				landing_y = maxf(landing_y, y)
	if is_finite(landing_y):
		b.house_entry_grades = Vector2(landing_y, toe_y if is_finite(toe_y) else b.ground_y)


## Lay out the front porch or stoop around the mounted door on its actual wall.
static func entry_for(b: BuildingBuilder.Building, openings: Array,
		cuts: Array[BuildingRoadClearance.Prism]) -> Entry:
	if b.entrance == null or b.rings.is_empty() or not is_house(b):
		return null
	var index := b.entrance.edge
	if index < 0 or index >= b.rings[0].size() or index in party_walls(b):
		return null
	var ring := b.rings[0]
	var winding := -1.0 if Geometry2D.is_polygon_clockwise(ring) else 1.0
	var edge := FacadeTiler.Edge.new(b, ring[index], ring[(index + 1) % ring.size()], winding, index)
	var reserved := FacadeTiler.edge_spans(b, index)
	var blocked := FacadeTiler.garage_spans(edge, reserved, openings, 0, b.ground_y)
	var opening := FacadeTiler.entrance_span(edge, reserved, blocked)
	if opening.y <= opening.x:
		return null
	var entry := Entry.new()
	entry.edge = edge
	entry.opening = opening
	var offset := (opening.x + opening.y) * 0.5
	entry.door = edge.a + edge.along * offset
	entry.porch = (b.house != null and index == b.house.front_edge
		and b.house.kind in ["detached", "semi", "cottage"]
		and b.house.setback_m >= float(CONFIG.data["porch_setback_m"]))
	entry.depth = float(CONFIG.data["porch_depth_m" if entry.porch else "stoop_landing_m"])
	entry.steps_depth = float(CONFIG.data["steps_depth_m"])
	entry.steps_width = minf(float(CONFIG.data["steps_width_m"]), 2.0 * minf(offset, edge.length - offset))
	var heights: Array = CONFIG.data["step_up_m"]
	entry.rise = lerpf(heights[0], heights[1], _sample(b.id, "steps"))
	entry.grade_y = b.ground_y
	if b.house_entry_grades.is_finite():
		entry.grade_y = b.house_entry_grades.y
		var low_deck_y := b.house_entry_grades.x + float(CONFIG.data["minimum_deck_clearance_m"])
		if b.ground_y <= low_deck_y:
			entry.rise = low_deck_y - b.ground_y
	var fractions: Array = CONFIG.data["porch_width_fraction"]
	var width := edge.length * lerpf(fractions[0], fractions[1], _sample(b.id, "porch"))
	if not entry.porch:
		width = maxf(opening.y - opening.x, entry.steps_width) + 2.0 * float(CONFIG.data["stoop_side_margin_m"])
	width = minf(edge.length, maxf(width, maxf(opening.y - opening.x, entry.steps_width)))
	var left := clampf(offset - width * 0.5, 0.0, edge.length - width)
	entry.deck = Vector2(left, left + width)
	var base := minf(0.0, entry.grade_y - b.ground_y)
	var clear := AABB(FacadeTiler.edge_point(edge, left, base, 0.0), Vector3.ZERO)
	var top := _canopy_wall_height(entry)
	for p: Vector3 in [FacadeTiler.edge_point(edge, left, top, entry.depth + entry.steps_depth),
			FacadeTiler.edge_point(edge, left + width, top, entry.depth + entry.steps_depth),
			FacadeTiler.edge_point(edge, left + width, base, 0.0)]:
		clear = clear.expand(p)
	return null if FacadeTiler.hits_road(clear.grow(EPSILON), cuts) else entry


## Build the porch deck and the shed canopy in the permanent chunk mesh.
static func entry_mesh(out: RoadMeshBuilder.ChunkTriangles, entry: Entry) -> void:
	var edge := entry.edge
	var colour := Color.html(CONFIG.data["deck_colour"])
	var size := Vector3(entry.deck.y - entry.deck.x, float(CONFIG.data["deck_edge_m"]), entry.depth)
	var centre := FacadeTiler.edge_point(edge, (entry.deck.x + entry.deck.y) * 0.5,
		entry.rise - size.y * 0.5, entry.depth * 0.5)
	var trim := Vector2(BuildingBuilder.TRIM_UV2, 0)
	BuildingBuilder.add_box(centre, size, edge.along, colour, trim, out)
	if entry.short_step_count() > 0:
		var boxes := entry.collision_boxes()
		var concrete := Color.html(CONFIG.data["short_step_colour"])
		for i: int in range(1, boxes.size()):
			var at: Transform3D = boxes[i][0]
			BuildingBuilder.add_box(at.origin, boxes[i][1], edge.along, concrete, trim, out)
	var depth := entry.depth if entry.porch else float(CONFIG.data["stoop_canopy_depth_m"])
	var head := _canopy_wall_height(entry)
	var lip := canopy_lip(entry)
	var a := FacadeTiler.edge_point(edge, entry.deck.x, head, 0.0)
	var b := FacadeTiler.edge_point(edge, entry.deck.y, head, 0.0)
	var c := FacadeTiler.edge_point(edge, entry.deck.y, lip, depth)
	var d := FacadeTiler.edge_point(edge, entry.deck.x, lip, depth)
	var tint := roof_tint(edge.building)
	var thickness := float(CONFIG.data["canopy_clearance_m"])
	var facade := edge.building.facade
	var paint_colour := FacadeWindows.trim_colour("house", facade.variant if facade != null else hash(edge.building.id))
	_roof_quad(out, a, b, c, d, tint, thickness)
	_roof_fascia(out, b, c, _point3(edge.along, 0.0), paint_colour, thickness)
	_roof_fascia(out, c, d, _point3(edge.outward, 0.0), paint_colour, thickness)
	_roof_fascia(out, d, a, _point3(-edge.along, 0.0), paint_colour, thickness)
	if not entry.porch:
		_stoop_brackets(out, entry, head - thickness, lip - thickness, depth, paint_colour)


static func _stoop_brackets(out: RoadMeshBuilder.ChunkTriangles, entry: Entry,
		head: float, lip: float, depth: float, paint_colour: Color) -> void:
	var edge := entry.edge
	var width := float(CONFIG.data["stoop_bracket_width_m"])
	if entry.deck.y - entry.deck.x < width * 2.0:
		return
	var reach := float(CONFIG.data["stoop_bracket_depth_fraction"])
	var along := _point3(edge.along, 0.0)
	var across := width * along
	var trim := Vector2(BuildingBuilder.TRIM_UV2, 0)
	for offset: float in [entry.deck.x, entry.deck.y - width]:
		var a := FacadeTiler.edge_point(edge, offset, head, 0.0)
		var b := FacadeTiler.edge_point(edge, offset, head - float(CONFIG.data["stoop_bracket_height_m"]), 0.0)
		var c := FacadeTiler.edge_point(edge, offset, lerpf(head, lip, reach), depth * reach)
		_triangle(out, a, b, c, -along, paint_colour, Vector2.ZERO, Vector2.DOWN, Vector2.RIGHT, trim)
		_triangle(out, a + across, b + across, c + across, along, paint_colour, Vector2.ZERO, Vector2.DOWN, Vector2.RIGHT, trim)
		var centre := (a + b + c) / 3.0
		for side: Array in [[a, b], [b, c], [c, a]]:
			var p: Vector3 = side[0]
			var q: Vector3 = side[1]
			var normal := (p - centre + q - centre) * 0.5
			_triangle(out, p, q, q + across, normal, paint_colour, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, trim)
			_triangle(out, p, q + across, p + across, normal, paint_colour, Vector2.ZERO, Vector2.ONE, Vector2.DOWN, trim)

static func _canopy_wall_height(entry: Entry) -> float:
	return entry.rise + float(CONFIG.data["door_height_m"]) + float(CONFIG.data["canopy_clearance_m"])


## Height of the shed roof's outside edge, for fitting the porch posts.
static func canopy_lip(entry: Entry) -> float:
	var depth := entry.depth if entry.porch else float(CONFIG.data["stoop_canopy_depth_m"])
	return maxf(entry.rise + float(CONFIG.data["canopy_min_headroom_m"]),
		_canopy_wall_height(entry) - depth * float(CONFIG.data["canopy_pitch"]))


## Height of the shed roof at a distance out from the wall (it slopes from the wall to the lip).
static func canopy_height_at(entry: Entry, distance: float) -> float:
	var depth := entry.depth if entry.porch else float(CONFIG.data["stoop_canopy_depth_m"])
	return lerpf(_canopy_wall_height(entry), canopy_lip(entry), clampf(distance / maxf(depth, EPSILON), 0.0, 1.0))


## Seeded eligibility for High's exterior shutters.
static func has_shutters(b: BuildingBuilder.Building) -> bool:
	return int(wall_finish(b)["texture"]) == CLAPBOARD and _sample(b.id, "shutters") < float(CONFIG.data["shutter_rate"])


## Choose a detached roof or one side of a party wall for a chimney.
static func chimney_point(b: BuildingBuilder.Building, form: Form) -> Vector2:
	if b.house == null or not form.pitched:
		return Vector2.INF
	if b.house.kind == "detached" and _sample(b.id, "chimney") < float(CONFIG.data["chimney_detached_rate"]):
		var along := form.span.position.x + form.span.size.x * _sample(b.id, "chimney_position")
		var inset := float(CONFIG.data["chimney_size_m"][0])
		along = clampf(along, form.span.position.x + inset, form.span.end.x - inset)
		var p := form.axis * along + form.side * form.ridge_at
		return p if Geometry2D.is_point_in_polygon(p, b.rings[0]) else Vector2.INF
	if b.house.kind in ["terrace", "semi"]:
		var ring := b.rings[0]
		for index: int in party_walls(b):
			if index < 0 or index >= ring.size():
				continue
			var a := ring[index]
			var c := ring[(index + 1) % ring.size()]
			# One unit owns an adjoining wall, using the group axis as a common direction.
			if (c - a).normalized().cross(form.axis) < -float(CONFIG.data["gable_facing_cos"]) and _sample(b.id + str(index), "party_chimney") < float(CONFIG.data["chimney_attached_rate"]):
				var cross := (c - a).dot(form.side)
				if absf(cross) > EPSILON:
					return a.lerp(c, clampf((form.ridge_at - a.dot(form.side)) / cross, 0.0, 1.0))
	return Vector2.INF
