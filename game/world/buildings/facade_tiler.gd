class_name FacadeTiler
extends RefCounted
## Fit window relief and trim to the extrusion's wall grid. Emit the pane projections
## and the storefront surfaces once, for the chunk mesh that stays at every distance.

const CONFIG: JSON = preload("res://assets/buildings/kit/facades.json")
const PRESETS: JSON = preload("res://core/settings/presets.json")

static var _preset: Dictionary = PRESETS.data["deck"]


const BATCH_COLOURS := 1
const BATCH_CUSTOM := 2


## Packed render inputs. Only the main thread turns these into rendering resources.
class RenderPart:
	var name: String
	var piece_name: String
	var buffer: PackedFloat32Array
	var flags: int
	var bounds: AABB
	var distance: float
	var fade: float

	## Create and upload one batch within the streamer's attachment budget.
	func make_node() -> MultiMeshInstance3D:
		var piece := KitPieces.get_piece(piece_name)
		if piece == null:
			return null
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = piece.mesh
		mm.custom_aabb = bounds
		mm.use_colors = (flags & BATCH_COLOURS) != 0
		mm.use_custom_data = (flags & BATCH_CUSTOM) != 0
		mm.instance_count = int(buffer.size() / float(FacadeTiler.batch_stride(flags)))
		mm.buffer = buffer
		var batch := MultiMeshInstance3D.new()
		batch.name = name
		batch.multimesh = mm
		batch.custom_aabb = bounds
		batch.visibility_range_end = distance
		batch.visibility_range_end_margin = fade
		batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		return batch


class Cell:
	var pieces: Dictionary[String, Array] = {}
	var window_data: Dictionary[String, Array] = {}
	var trim_data: Dictionary[String, Array] = {}
	var optional_batches: int
	var bounds: AABB

	func _add(piece: KitPieces.Piece, at: Transform3D, glass: Color, trim: Color) -> void:
		var piece_bounds: AABB = at * piece.bounds
		bounds = piece_bounds if pieces.is_empty() else bounds.merge(piece_bounds)
		if not pieces.has(piece.name):
			pieces[piece.name] = []
			if piece.has_glass:
				window_data[piece.name] = []
			if piece.trim_surface >= 0:
				trim_data[piece.name] = []
		pieces[piece.name].append(at)
		if piece.has_glass:
			window_data[piece.name].append(glass)
		if piece.trim_surface >= 0:
			trim_data[piece.name].append(trim)


class Layout:
	var levels: int
	var variant: int
	var profile: int
	var trim: Color
	var details := RoadMeshBuilder.ChunkTriangles.new()
	var cells: Dictionary[Vector2i, Cell]


## The mounted leaf and frame, in entrance-local coordinates, also used by an interior exit.
class DoorAssembly:
	var pieces: Dictionary[String, Transform3D] = {}
	var trim: Color
	var glass: Color
	var paint := Color.WHITE

	## Fit the same kit parts against an interior wall and below its ceiling.
	func place_inside(foot: Vector3, outward: Vector3, ceiling: float) -> Node3D:
		var exit := Node3D.new()
		exit.transform = Transform3D(Basis(Vector3.UP.cross(outward), Vector3.UP, outward), foot)
		var bounds := AABB()
		for name: String in pieces:
			var area: AABB = pieces[name] * KitPieces.get_piece(name).bounds
			bounds = area if bounds.size.is_zero_approx() else bounds.merge(area)
		var fit := minf(1.0, ceiling / bounds.end.y)
		for name: String in pieces:
			var part := MeshInstance3D.new()
			part.name = name
			var piece := KitPieces.get_piece(name)
			part.mesh = piece.mesh
			if piece.trim_surface >= 0:
				var base := piece.mesh.surface_get_material(piece.trim_surface)
				var colour := paint if KitPieces.role_of(name) == "door" else trim
				var finish := KitPieces.trim_material(piece, colour)
				for surface: int in range(piece.mesh.get_surface_count()):
					if piece.mesh.surface_get_material(surface) == base:
						part.set_surface_override_material(surface, finish)
			if piece.has_glass:
				part.set_instance_shader_parameter("door_window", Vector4(glass.r, glass.g, glass.b, glass.a))
			part.transform = pieces[name]
			part.position.z += float(CONFIG.data["joint_m"]) - bounds.position.z
			part.scale.y *= fit
			exit.add_child(part)
		return exit


class Edge:
	var building: BuildingBuilder.Building
	var a: Vector2
	var b: Vector2
	var length: float
	var along: Vector2
	var outward: Vector2
	var index: int
	var party_checked: bool = false
	# X is the overlap along this edge and Y is the neighbour's world height interval.
	var party: Array[Rect2] = []

	func _init(owner: BuildingBuilder.Building, start: Vector2, end: Vector2, winding: float, edge_index: int = -1) -> void:
		building = owner
		index = edge_index
		a = start
		b = end
		length = a.distance_to(b)
		along = (b - a).normalized()
		outward = Vector2(along.y, -along.x) * winding

	func _bounds() -> Rect2:
		return Rect2(a, Vector2.ZERO).expand(b)


var chunks: Dictionary[Vector2i, Dictionary] = {}
var entrances: Dictionary[String, DoorAssembly] = {}
var optional_batch_limit: int = int(CONFIG.data["batches_per_cell"])
var _edges: Dictionary[Vector2i, Array] = {}
var _building_edges: Dictionary[BuildingBuilder.Building, Array] = {}
var _roads: RoadGraph


## Index neighbouring edges once for shared-wall detection.
func _init(buildings: Array[BuildingBuilder.Building], roads: RoadGraph = null) -> void:
	_roads = roads
	var gap := float(CONFIG.data["party_gap_m"])
	for building: BuildingBuilder.Building in buildings:
		if building.rings.is_empty() or building.kind in BuildingBuilder.CANOPY_KINDS:
			continue
		var edges := ring_edges(building)
		_building_edges[building] = edges
		for edge: Edge in edges:
			var bounds := edge._bounds().grow(gap)
			var low := _party_cell_at(bounds.position)
			var high := _party_cell_at(bounds.end)
			for x: int in range(low.x, high.x + 1):
				for z: int in range(low.y, high.y + 1):
					var cell := Vector2i(x, z)
					if not _edges.has(cell):
						_edges[cell] = []
					_edges[cell].append(edge)


## Snapshot the active graphics preset on the main thread before streaming chunks.
static func read_preset() -> void:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		_preset = PRESETS.data.get(Settings.current_preset_name, PRESETS.data["deck"])


## Maximum distance from a chunk's facade footprint at which to queue its kit.
static func stream_distance() -> float:
	if disabled:
		return -1.0  # --no-facades: no chunk is ever close enough
	return float(_preset["facade_lod0_m"]) + float(_preset["facade_fade_m"]) + float(CONFIG.data["stream_lead_m"])


## --no-facades (benchmarks): buildings keep their plain walls, no kit facades stream in.
static var disabled := false


## Main-thread facade upload budget, independent of road and shape streaming.
static func attach_budget_usec() -> int:
	return roundi(float(_preset["facade_attach_budget_ms"]) * 1000.0)


## Load the facade pieces once during the testbed's loading screen.
static func warm_assets() -> void:
	for name: String in _warm_names():
		KitPieces.get_piece(name)


## Show one tiny instance of every warmed piece, in every batch format and with the batches'
## distance fade, in front of `origin` under `parent`. Godot compiles a material's pipelines
## when its first instance enters the scene; doing it here, behind the loading screen, keeps
## that cost (a 92 ms frame for the first chimney on the Deck) out of driving. Free the
## returned node after a couple of frames.
static func warm_render(parent: Node3D, origin: Transform3D) -> Node3D:
	var root := Node3D.new()
	root.name = "FacadeShaderWarmup"
	parent.add_child(root)
	var scale := float(CONFIG.data["warmup_scale"])
	var ahead := origin.origin - origin.basis.z * float(CONFIG.data["warmup_distance_m"])
	for name: String in _warm_names():
		var piece := KitPieces.get_piece(name)
		if piece == null:
			continue
		for flags: int in [0, BATCH_COLOURS, BATCH_CUSTOM, BATCH_COLOURS | BATCH_CUSTOM]:
			var part := RenderPart.new()
			part.name = "%s_%d" % [name, flags]
			part.piece_name = name
			part.flags = flags
			part.bounds = AABB(ahead - Vector3.ONE, Vector3.ONE * 2.0)
			part.distance = float(CONFIG.data["warmup_distance_m"]) * 4.0
			part.fade = float(CONFIG.data["warmup_distance_m"])
			var at := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), ahead)
			var row := PackedFloat32Array([at.basis.x.x, at.basis.y.x, at.basis.z.x, at.origin.x,
				at.basis.x.y, at.basis.y.y, at.basis.z.y, at.origin.y,
				at.basis.x.z, at.basis.y.z, at.basis.z.z, at.origin.z])
			if flags & BATCH_COLOURS:
				row.append_array([1.0, 1.0, 1.0, 1.0])
			if flags & BATCH_CUSTOM:
				row.append_array([0.0, 0.0, 0.0, 0.0])
			part.buffer = row
			var node := part.make_node()
			if node != null:
				root.add_child(node)
	return root


static func _warm_names() -> Array[String]:
	var names: Dictionary[String, bool] = {}
	for family: Dictionary in CONFIG.data["families"].values():
		for key: String in family:
			if key == "wall_texture":
				continue
			var pick: Variant = family[key]
			for name: String in pick if pick is Array else [pick]:
				names[name] = true
	for name: String in CONFIG.data["doors"]:
		names[name] = true
		names[name + KitPieces.HOUSE_SUFFIX] = true
	for finish: Dictionary in HouseBuilder.CONFIG.data["wall_finishes"]:
		var window: String = CONFIG.data["families"][finish["family"]]["window"]
		names[window + KitPieces.HOUSE_SUFFIX] = true
	for key: String in ["post", "steps"]:
		names[HouseBuilder.CONFIG.data[key]] = true
	# Generated house boxes too: the chimney loads three brick textures on first use, which
	# cost a 92 ms frame on the Deck when the first chimney streamed in mid-drive.
	for name: String in KitPieces.HOUSE_BOXES:
		names[name] = true
	var result: Array[String] = []
	result.assign(names.keys())
	return result


## Whether the facade style has a kit treatment.
static func can_dress(b: BuildingBuilder.Building) -> bool:
	if b.rings.is_empty() or b.kind in BuildingBuilder.CANOPY_KINDS or b.height_m <= 0.0:
		return false
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	return HouseBuilder.is_house(b) or not _family(facade).is_empty()


## Whether this tiler can build a layout for the building.
func dresses(b: BuildingBuilder.Building) -> bool:
	return _building_edges.has(b) and can_dress(b)


static func _family(facade: BuildingBuilder.Facade) -> Dictionary:
	var style: Dictionary = CONFIG.data["styles"].get(facade.style, {})
	var families: Array = style.get("families", [])
	return {} if families.is_empty() else CONFIG.data["families"][families[posmod(facade.variant, families.size())]]


## Texture index for non-house styles, or -1 for curtain walls.
static func wall_texture(facade: BuildingBuilder.Facade) -> int:
	return int(_family(facade).get("wall_texture", -1))


## Return equal-width bays, choosing the smaller count when halfway between two sizes.
static func bay_count(length: float) -> int:
	var target := float(CONFIG.data["bay_m"])
	return maxi(1, ceili(length / target - 0.5))


## Split real height evenly across tagged levels or the existing estimated storey height.
static func storey_count(height: float, levels: float) -> int:
	return maxi(1, roundi(levels if levels > 0.0 else height / BuildingBuilder.STOREY_M))


## Place relief pieces and generate the permanent window and storefront surfaces.
func dress(b: BuildingBuilder.Building, chunk: Vector2i, openings: Array,
		cuts: Array[BuildingRoadClearance.Prism], flat_roof: bool, house: HouseBuilder.Form = null,
		entry: HouseBuilder.Entry = null) -> Layout:
	if not _building_edges.has(b) or b.height_m <= 0.0:
		return null
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	if HouseBuilder.is_house(b):
		if house == null:
			var box := BuildingBuilder.oriented_box(b.rings[0])
			house = HouseBuilder.form_for(b, box, BuildingBuilder.roof_style_for(b, box))
			entry = HouseBuilder.entry_for(b, openings, cuts)
		return _dress_house(b, chunk, facade, house, entry, openings, cuts)
	var family := _family(facade)
	if family.is_empty():
		return null
	var style: Dictionary = CONFIG.data["styles"][facade.style]
	var edges: Array[Edge] = _building_edges[b]
	var layout := Layout.new()
	layout.levels = storey_count(b.height_m, b.levels)
	layout.variant = facade.variant
	layout.profile = BuildingBuilder.FACADE_STYLES[facade.style]
	layout.trim = FacadeWindows.trim_colour(facade.style, facade.variant)
	var height := b.height_m / layout.levels
	layout.cells = _chunk_cells(chunk)
	var seed := hash(b.id)
	var first_bay := 0
	for index: int in range(edges.size()):
		var edge: Edge = edges[index]
		if is_zero_approx(edge.length):
			continue
		var spans := edge_spans(b, index)
		var shops := _shop_spans(edges, index, spans)
		for floor_index: int in range(layout.levels):
			var bottom := b.ground_y + floor_index * height
			var blocked := garage_spans(edge, spans, openings, floor_index, bottom)
			blocked.append_array(_party_spans_at_height(edge, bottom, bottom + height))
			if floor_index == 0:
				var door := Vector2.ZERO
				if b.entrance != null and b.entrance.edge == index:
					door = entrance_span(edge, spans, blocked)
					var door_height := _door_height(edge, door, shops, height)
					if door.x < door.y and _mount_entrance(family, b, facade, door,
							door_height, cuts, layout) == null:
						door = Vector2.ZERO
				_storefronts(layout, edge, family, shops, blocked, door, height, first_bay, cuts)
				blocked.append(door)
				blocked.append_array(shops)
			_dress_row(layout, edge, style, family, blocked, bottom, height, floor_index,
				first_bay, hash(Vector2i(seed, index)), cuts)
		_trims(layout, edges, index, family, spans, openings, height, seed, cuts)
		first_bay += bay_count(edge.length)
	if flat_roof:
		_roof(layout, edges, b, family, cuts)
	# Courtyards use the same kit glass in the permanent mesh, with no relief batches.
	var edge_index := edges.size()
	for ring_index: int in range(1, b.rings.size()):
		for edge: Edge in ring_edges(b, ring_index):
			for floor_index: int in range(layout.levels):
				var bottom := b.ground_y + floor_index * height
				_dress_row(layout, edge, style, family, [], bottom, height, floor_index,
					first_bay, hash(Vector2i(seed, edge_index)), cuts, false)
			first_bay += bay_count(edge.length)
			edge_index += 1
	return layout


## Resolve a usable interior entrance without tiling its chunk or making any world batches.
func entrance_only(b: BuildingBuilder.Building, openings: Array,
		cuts: Array[BuildingRoadClearance.Prism]) -> DoorAssembly:
	if b.entrance == null or not can_dress(b) or not _building_edges.has(b):
		return null
	var edges: Array[Edge] = _building_edges[b]
	if b.entrance.edge < 0 or b.entrance.edge >= edges.size():
		return null
	var edge := edges[b.entrance.edge]
	var reserved := edge_spans(b, b.entrance.edge)
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	var house := HouseBuilder.is_house(b)
	var entry := HouseBuilder.entry_for(b, openings, cuts) if house else null
	var height := float(HouseBuilder.CONFIG.data["door_height_m"]) if house else b.height_m / storey_count(b.height_m, b.levels)
	var bottom := b.ground_y + (entry.rise if entry != null else 0.0)
	var blocked := garage_spans(edge, reserved, openings, 0, bottom)
	blocked.append_array(_party_spans_at_height(edge, bottom, bottom + height))
	var span := entry.opening if entry != null else entrance_span(edge, reserved, blocked)
	if span.x >= span.y:
		return null
	if house:
		return _mount_entrance({"door_frame": HouseBuilder.CONFIG.data["door_frame"]}, b, facade,
			span, height, cuts, null, entry)
	var shops := _shop_spans(edges, b.entrance.edge, reserved)
	return _mount_entrance(_family(facade), b, facade, span, _door_height(edge, span, shops, height), cuts)


## Reserved openings declared for an outer wall.
static func edge_spans(b: BuildingBuilder.Building, edge: int) -> Array[BuildingBuilder.ReservedSpan]:
	var spans: Array[BuildingBuilder.ReservedSpan] = []
	for span: BuildingBuilder.ReservedSpan in b.reserved:
		if span.edge == edge:
			spans.append(span)
	return spans


## Show the kit relief directly in a preview.
static func add_to_chunk(chunk: Node3D, cells: Dictionary, preset: Dictionary = {}) -> void:
	var parts := cached_render_parts(pack_cells(cells), preset)
	if parts.is_empty():
		return
	var root := Node3D.new()
	root.name = "facade_kit"
	for part: RenderPart in parts:
		var instance := part.make_node()
		if instance != null:
			root.add_child(instance)
	chunk.add_child(root)


## Convert relief placements to Godot MultiMesh buffers for disk.
static func pack_cells(cells: Dictionary) -> Dictionary:
	var packed := {}
	for coord: Vector2i in cells:
		var cell: Cell = cells[coord]
		if cell.pieces.is_empty():
			continue
		var bounds := cell.bounds
		var batches := {}
		for piece_name: String in cell.pieces:
			var colours: Array = cell.trim_data.get(piece_name, [])
			var windows: Array = cell.window_data.get(piece_name, [])
			var flags := (0 if colours.is_empty() else BATCH_COLOURS) | (0 if windows.is_empty() else BATCH_CUSTOM)
			batches[piece_name] = [flags, _batch_buffer(cell.pieces[piece_name], colours, windows)]
		packed[coord] = {"bounds": bounds, "batches": batches}
	return packed


## Pack a single chunk surface with normals, ready for upload on the chunk worker.
static func pack_walls(faces: RoadMeshBuilder.ChunkTriangles) -> Array:
	if faces.is_empty():
		return []
	var normals := PackedVector3Array()
	normals.resize(faces.vertices.size())
	for i: int in range(0, faces.vertices.size(), 3):
		var normal := (faces.vertices[i + 2] - faces.vertices[i]).cross(
			faces.vertices[i + 1] - faces.vertices[i]).normalized()
		for vertex: int in range(3):
			normals[i + vertex] = normal
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces.vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = faces.colors
	arrays[Mesh.ARRAY_TEX_UV] = faces.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = faces.uv2s
	return [arrays]


## Unpack render descriptors from cached buffers without touching the rendering server.
static func cached_render_parts(cells: Dictionary, preset: Dictionary = {}) -> Array[RenderPart]:
	var parts: Array[RenderPart] = []
	var graphics := _preset if preset.is_empty() else preset
	var distance: float = graphics["facade_lod0_m"]
	var margin: float = graphics["facade_fade_m"]
	for coord: Vector2i in cells:
		var cell: Dictionary = cells[coord]
		var bounds: AABB = cell["bounds"]
		var batches: Dictionary = cell["batches"]
		for piece_name: String in batches:
			if KitPieces.high_only(piece_name) and not bool(graphics.get("house_dressing", false)):
				continue
			var batch := RenderPart.new()
			batch.name = "%s_%d_%d_lod0" % [piece_name, coord.x, coord.y]
			batch.piece_name = piece_name
			batch.flags = batches[piece_name][0]
			batch.buffer = batches[piece_name][1]
			batch.bounds = bounds
			batch.distance = distance
			batch.fade = margin
			parts.append(batch)
	return parts


## Count the floats per instance in a Godot transform/colour/custom-data buffer.
static func batch_stride(flags: int) -> int:
	return 12 + (4 if (flags & BATCH_COLOURS) != 0 else 0) + (4 if (flags & BATCH_CUSTOM) != 0 else 0)


static func _batch_buffer(transforms: Array, colours: Array, windows: Array) -> PackedFloat32Array:
	# MultiMesh TRANSFORM_3D stores the transform rows, then optional colour and custom data.
	var stride := 12 + (0 if colours.is_empty() else 4) + (0 if windows.is_empty() else 4)
	var buffer := PackedFloat32Array()
	buffer.resize(transforms.size() * stride)
	for i: int in range(transforms.size()):
		var at: Transform3D = transforms[i]
		var offset := i * stride
		for row: int in range(3):
			var start := offset + row * 4
			buffer[start] = at.basis.x[row]
			buffer[start + 1] = at.basis.y[row]
			buffer[start + 2] = at.basis.z[row]
			buffer[start + 3] = at.origin[row]
		offset += 12
		if not colours.is_empty():
			_write_colour(buffer, offset, colours[i])
			offset += 4
		if not windows.is_empty():
			_write_colour(buffer, offset, windows[i])
	return buffer


static func _write_colour(buffer: PackedFloat32Array, offset: int, channels: Color) -> void:
	buffer[offset] = channels.r
	buffer[offset + 1] = channels.g
	buffer[offset + 2] = channels.b
	buffer[offset + 3] = channels.a


static func _party_cell_at(point: Vector2) -> Vector2i:
	var size := float(CONFIG.data["party_index_m"])
	return Vector2i(floori(point.x / size), floori(point.y / size))


static func _cell_at(point: Vector2) -> Vector2i:
	var size := float(CONFIG.data["cell_m"])
	return Vector2i(floori(point.x / size), floori(point.y / size))


## Ordered wall edges of the requested ring, preserving the pack's edge indices.
static func ring_edges(building: BuildingBuilder.Building, ring_index: int = 0) -> Array[Edge]:
	var result: Array[Edge] = []
	var ring := building.rings[ring_index]
	var winding := -1.0 if Geometry2D.is_polygon_clockwise(ring) else 1.0
	if ring_index > 0:
		winding = -winding
	for i: int in range(ring.size()):
		result.append(Edge.new(building, ring[i], ring[(i + 1) % ring.size()], winding, i))
	return result


## Indexed outer walls of a building included in this tiler.
func edges_for(building: BuildingBuilder.Building) -> Array[Edge]:
	return _building_edges[building]


func _party_spans(edge: Edge) -> Array[Rect2]:
	if not edge.party_checked:
		edge.party.assign(party_neighbours(edge).values())
		edge.party_checked = true
	return edge.party


## Neighbouring party edges with their horizontal overlap and vertical extent.
func party_neighbours(edge: Edge) -> Dictionary[Edge, Rect2]:
	var matches: Dictionary[Edge, Rect2] = {}
	var seen: Dictionary[Edge, bool] = {}
	var bounds := edge._bounds()
	var low := _party_cell_at(bounds.position)
	var high := _party_cell_at(bounds.end)
	for x: int in range(low.x, high.x + 1):
		for z: int in range(low.y, high.y + 1):
			for other: Edge in _edges.get(Vector2i(x, z), []):
				if other.building == edge.building or seen.has(other):
					continue
				seen[other] = true
				if other.outward.dot(edge.outward) > -float(CONFIG.data["party_parallel_cos"]):
					continue
				var gap := float(CONFIG.data["party_gap_m"])
				var span := TerrainBuilder.strip_edge_span(edge.a, edge.b, other.a, other.along,
					gap, 0.0, other.length) * edge.length
				var neighbour := other.building
				var top := neighbour.ground_y + neighbour.height_m
				if HouseBuilder.is_house(neighbour):
					top = HouseBuilder.eave_of(neighbour)
				if span.y - span.x >= float(CONFIG.data["party_min_overlap_m"]) and top > neighbour.ground_y:
					matches[other] = Rect2(span.x, neighbour.ground_y,
						span.y - span.x, top - neighbour.ground_y)
	return matches


func _party_spans_at_height(edge: Edge, bottom: float, top: float) -> Array[Vector2]:
	var spans: Array[Vector2] = []
	var neighbours := _party_spans(edge)
	if neighbours.is_empty() and edge.index in HouseBuilder.party_walls(edge.building):
		spans.append(Vector2(0.0, edge.length))
	# Rect2 stores single-precision world coordinates. A neighbour ending exactly
	# at the storey boundary should not hide a window on the next storey.
	var joint := float(CONFIG.data["joint_m"])
	for span: Rect2 in neighbours:
		if span.position.y < top - joint and span.end.y > bottom + joint:
			spans.append(Vector2(span.position.x, span.end.x))
	return spans


## Wall spans occupied by garage portals and garage access.
static func garage_spans(edge: Edge, reserved: Array[BuildingBuilder.ReservedSpan],
		openings: Array, floor_index: int, bottom: float) -> Array[Vector2]:
	var blocked: Array[Vector2] = []
	if floor_index == 0:
		for span: BuildingBuilder.ReservedSpan in reserved:
			if span.kind == "garage_portal":
				blocked.append(Vector2(span.from_m, span.to_m))
	for opening: BuildingBuilder.Opening in openings:
		if opening.top > bottom:
			var span := TerrainBuilder.strip_edge_span(edge.a, edge.b, opening.start, opening.along,
				opening.half, -opening.approach, opening.length) * edge.length
			if span.x < span.y:
				blocked.append(span)
	return blocked


## Fit an entrance opening around its mapped centre within the available wall.
static func entrance_span(edge: Edge, reserved: Array[BuildingBuilder.ReservedSpan],
		blocked: Array[Vector2]) -> Vector2:
	var centre := (edge.building.entrance.point - edge.a).dot(edge.along)
	var half := minf(centre, edge.length - centre)
	var width := float(CONFIG.data["entrance_width_m"])
	for span: BuildingBuilder.ReservedSpan in reserved:
		if span.kind == "entrance" and centre >= span.from_m and centre <= span.to_m:
			width = span.to_m - span.from_m
			break
	half = minf(half, width * 0.5)
	for span: Vector2 in blocked:
		if _contains(span, centre):
			return Vector2.ZERO
		half = minf(half, minf(absf(centre - span.x), absf(centre - span.y)))
	return Vector2(centre - half, centre + half) if half > 0.0 else Vector2.ZERO


func _mount_entrance(family: Dictionary, b: BuildingBuilder.Building, facade: BuildingBuilder.Facade,
		span: Vector2, height: float, cuts: Array[BuildingRoadClearance.Prism], layout: Layout = null,
		entry: HouseBuilder.Entry = null) -> DoorAssembly:
	var doors: Array = CONFIG.data["doors"]
	var house := HouseBuilder.is_house(b)
	var door_name: String = doors[posmod(hash(b.id), doors.size())]
	if house:
		door_name += KitPieces.HOUSE_SUFFIX
	var door := KitPieces.get_piece(door_name)
	var frame := KitPieces.get_piece(family["door_frame"])
	if door == null or frame == null:
		return null
	var centre := entry.door if entry != null else b.entrance.point
	var outward := entry.edge.outward if entry != null else b.entrance.outward.normalized()
	var bottom := entry.deck_y() if entry != null else b.ground_y
	var width := span.y - span.x
	var h_scale := height / frame.dims.y
	var frame_at := _panel_transform(frame, centre, outward, bottom, width, height)
	var door_at := _panel_transform(door, centre, outward, bottom,
		door.dims.x * width / frame.dims.x, door.dims.y * h_scale)
	# Mount the assembly proud of the continuous extrusion with shallow relief.
	var scale := float(CONFIG.data["window_relief_scale"])
	frame_at.basis.z *= scale
	door_at.basis.z *= scale
	var joint := float(CONFIG.data["joint_m"]) * scale
	frame_at.origin -= frame_at.basis.z * frame.bounds.position.z
	door_at.origin -= door_at.basis.z * (door.bounds.position.z - joint)
	if house:
		door_at.origin += Vector3(outward.x, 0.0, outward.y) * float(HouseBuilder.CONFIG.data["door_face_offset_m"])
		# Centre on the actual leaf bounds and level its bottom with the landing.
		door_at.origin -= door_at.basis.x * (door.bounds.get_center().x - door.dims.x * 0.5)
		door_at.origin -= door_at.basis.y * door.bounds.position.y
	if not _clear(frame, frame_at, cuts) or not _clear(door, door_at, cuts):
		return null
	var foot := Vector3(centre.x, bottom, centre.y)
	var towards_street := Vector3(outward.x, 0.0, outward.y)
	var local := Transform3D(Basis(Vector3.UP.cross(towards_street), Vector3.UP, towards_street), foot).inverse()
	var assembly := DoorAssembly.new()
	assembly.pieces[frame.name] = local * frame_at
	assembly.pieces[door.name] = local * door_at
	assembly.trim = FacadeWindows.trim_colour(facade.style, facade.variant)
	assembly.paint = HouseBuilder.door_paint(b) if house else Color.WHITE
	assembly.glass = FacadeWindows.instance_data(facade.variant, 0, 0,
		BuildingBuilder.FACADE_STYLES.get(facade.style, BuildingBuilder.TREATMENT_PUNCHED), FacadeWindows.DOOR)
	if layout != null:
		var cell := _get_cell(layout, centre)
		cell._add(frame, frame_at, assembly.glass, assembly.trim)
		cell._add(door, door_at, assembly.glass, assembly.paint)
		entrances[b.id] = assembly
	return assembly


## Project an older pack's mapped shop bay back onto its original footprint edge.
static func mapped_shop_span(building: BuildingBuilder.Building, a: Vector2, b: Vector2) -> BuildingBuilder.ReservedSpan:
	var ring := building.rings[0]
	var snap := float(CONFIG.data["storefront"]["mapped_span_snap_m"])
	for i: int in range(ring.size()):
		var start := ring[i]
		var end := ring[(i + 1) % ring.size()]
		var length := start.distance_to(end)
		if is_zero_approx(length):
			continue
		if Geometry2D.get_closest_point_to_segment(a, start, end).distance_to(a) > snap or Geometry2D.get_closest_point_to_segment(b, start, end).distance_to(b) > snap:
			continue
		var along := (end - start) / length
		var offsets := Vector2((a - start).dot(along), (b - start).dot(along))
		var span := BuildingBuilder.ReservedSpan.new()
		span.edge = i
		span.from_m = clampf(minf(offsets.x, offsets.y), 0.0, length)
		span.to_m = clampf(maxf(offsets.x, offsets.y), 0.0, length)
		span.kind = "storefront"
		return span
	return null


func _shop_spans(edges: Array[Edge], index: int,
		reserved: Array[BuildingBuilder.ReservedSpan]) -> Array[Vector2]:
	var edge := edges[index]
	var spans: Array[Vector2] = []
	for span: BuildingBuilder.ReservedSpan in reserved:
		if span.kind == "storefront":
			spans.append(Vector2(clampf(span.from_m, 0.0, edge.length), clampf(span.to_m, 0.0, edge.length)))
	if not spans.is_empty():
		return spans
	if _roads == null:
		return spans
	var prev := edges[posmod(index - 1, edges.size())]
	var next := edges[(index + 1) % edges.size()]
	var gap := float(CONFIG.data["party_gap_m"])
	var bottom := edge.building.ground_y
	var top := bottom + edge.building.height_m / storey_count(edge.building.height_m, edge.building.levels)
	if not _contains_any(_party_spans_at_height(prev, bottom, top), maxf(0.0, prev.length - gap)) or not _contains_any(_party_spans_at_height(next, bottom, top), minf(gap, next.length)):
		return spans
	var centre := (edge.a + edge.b) * 0.5
	var cfg: Dictionary = CONFIG.data["storefront"]
	var road := _roads.nearest_edge(Vector3(centre.x, edge.building.ground_y, centre.y),
		float(cfg["street_reach_m"]), float(cfg["street_max_dy_m"]))
	if road.is_empty():
		return spans
	var street: RoadGraph.RoadEdge = road["edge"]
	if street.road_class not in cfg["street_classes"]:
		return spans
	var segment: int = road["segment"]
	var d := street.polyline[segment + 1] - street.polyline[segment]
	var hit: Vector3 = road["point"]
	if absf(Vector2(d.x, d.z).normalized().dot(edge.along)) >= float(cfg["street_parallel_cos"]) and (Vector2(hit.x, hit.z) - centre).dot(edge.outward) > 0.0:
		spans.append(Vector2(0.0, edge.length))
	return spans


## Height interval above ground shared by generated fascia and mounted signs.
static func fascia_heights(building: BuildingBuilder.Building) -> Vector2:
	var cfg: Dictionary = CONFIG.data["storefront"]
	var height := building.height_m / storey_count(building.height_m, building.levels)
	return Vector2(maxf(0.0, minf(float(cfg["head_m"]), height - float(cfg["fascia_min_m"]))), height)


static func _door_height(edge: Edge, span: Vector2, shops: Array[Vector2], height: float) -> float:
	var head := fascia_heights(edge.building).x
	return head if head > 0.0 and _overlaps_any(shops, span) else height


func _storefronts(layout: Layout, edge: Edge, family: Dictionary, shops: Array[Vector2],
		blocked: Array[Vector2], door: Vector2, height: float, first_bay: int,
		cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var cfg: Dictionary = CONFIG.data["storefront"]
	var head := fascia_heights(edge.building).x
	var sill := minf(float(cfg["sill_m"]), head * 0.5)
	var frame_depth := float(cfg["frame_depth_m"])
	var texture := 3 if int(family.get("wall_texture", 3)) == 3 else 2
	var trim := Vector2(BuildingBuilder.KIT_TRIM_FLAG + texture, 0.0)
	for shop: Vector2 in shops:
		for run: Vector2 in _unblocked(shop, blocked):
			var box := AABB(edge_point(edge, run.x, 0.0, 0.0), Vector3.ZERO)
			box = box.expand(edge_point(edge, run.y, height, frame_depth))
			box = box.expand(edge_point(edge, run.x, 0.0, frame_depth))
			box = box.expand(edge_point(edge, run.y, 0.0, 0.0))
			if hits_road(box.grow(float(CONFIG.data["joint_m"])), cuts):
				continue
			_shop_strip(layout, edge, run, Vector2(head, height), trim)
			for glass_run: Vector2 in _unblocked(run, [door]):
				_shop_strip(layout, edge, glass_run, Vector2(0.0, sill), trim)
				if head > sill:
					_shop_glazing(layout, edge, glass_run, Vector2(sill, head), trim, first_bay)


static func _unblocked(span: Vector2, blocked: Array[Vector2]) -> Array[Vector2]:
	var runs: Array[Vector2] = []
	if span.y > span.x:
		runs.append(span)
	for cut: Vector2 in blocked:
		if cut.x >= cut.y:
			continue
		var rest: Array[Vector2] = []
		for run: Vector2 in runs:
			if cut.x >= run.y or cut.y <= run.x:
				rest.append(run)
			else:
				if run.x < cut.x:
					rest.append(Vector2(run.x, cut.x))
				if cut.y < run.y:
					rest.append(Vector2(cut.y, run.y))
		runs = rest
	return runs


static func _shop_glazing(layout: Layout, edge: Edge, run: Vector2, vertical: Vector2,
		trim: Vector2, first_bay: int) -> void:
	var cfg: Dictionary = CONFIG.data["storefront"]
	var width := run.y - run.x
	var bays := ceili(width / float(cfg["mullion_max_spacing_m"]))
	var smaller := floori(width / float(cfg["mullion_min_spacing_m"]))
	if smaller > 0 and smaller < bays:
		# When the span lies between feasible bay counts, pick the closer spacing.
		var undersize := float(cfg["mullion_min_spacing_m"]) - width / bays
		var oversize := width / smaller - float(cfg["mullion_max_spacing_m"])
		if oversize < undersize:
			bays = smaller
	var step := width / bays
	var half_mullion := minf(float(cfg["mullion_width_m"]), step) * 0.5
	var depth := float(cfg["glass_depth_m"])
	for i: int in range(bays):
		var lo := run.x + step * i
		var hi := run.x + step * (i + 1)
		_shop_strip(layout, edge, Vector2(maxf(run.x, lo - half_mullion), lo + half_mullion), vertical, trim)
		var a := edge_point(edge, hi - half_mullion, vertical.x, depth)
		var b := edge_point(edge, lo + half_mullion, vertical.x, depth)
		var up := Vector3.UP * (vertical.y - vertical.x)
		var bay := floori((lo + hi) * 0.5 / edge.length * bay_count(edge.length))
		var window := FacadeWindows.instance_data(layout.variant, 0, first_bay + bay, layout.profile, FacadeWindows.SHOP)
		if edge.along.cross(edge.outward) > 0.0:
			FacadeWindows.add_pane(layout.details, a, b, b + up, Vector2.RIGHT, Vector2.ZERO, Vector2.DOWN, window)
			FacadeWindows.add_pane(layout.details, a, b + up, a + up, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE, window)
		else:
			FacadeWindows.add_pane(layout.details, b, a, a + up, Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, window)
			FacadeWindows.add_pane(layout.details, b, a + up, b + up, Vector2.ZERO, Vector2.ONE, Vector2.DOWN, window)
	_shop_strip(layout, edge, Vector2(run.y - half_mullion, run.y), vertical, trim)


static func _shop_strip(layout: Layout, edge: Edge, run: Vector2, vertical: Vector2, trim: Vector2) -> void:
	if vertical.y <= vertical.x:
		return
	var depth := float(CONFIG.data["storefront"]["frame_depth_m"])
	var a := edge_point(edge, run.x, vertical.x, depth)
	var b := edge_point(edge, run.y, vertical.x, depth)
	var up := Vector3.UP * (vertical.y - vertical.x)
	var back := -Vector3(edge.outward.x, 0.0, edge.outward.y) * depth
	var centre := (a + b + up + back) * 0.5
	_trim_quad(layout, a, b, b + up, a + up, centre, trim)
	_trim_quad(layout, a, a + up, a + up + back, a + back, centre, trim)
	_trim_quad(layout, b, b + back, b + up + back, b + up, centre, trim)
	_trim_quad(layout, a, a + back, b + back, b, centre, trim)
	_trim_quad(layout, a + up, b + up, b + up + back, a + up + back, centre, trim)


static func _trim_quad(layout: Layout, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		centre: Vector3, trim: Vector2) -> void:
	var uv := Vector2(a.distance_to(b), b.distance_to(c)) / float(CONFIG.data["bay_m"])
	var u := Vector2(uv.x, 0)
	var v := Vector2(0, uv.y)
	if (c - a).cross(b - a).dot(a - centre) < 0.0:
		layout.details.add_triangle_uv(a, c, b, layout.trim, Vector2.ZERO, uv, u, trim)
		layout.details.add_triangle_uv(a, d, c, layout.trim, Vector2.ZERO, v, uv, trim)
	else:
		layout.details.add_triangle_uv(a, b, c, layout.trim, Vector2.ZERO, u, uv, trim)
		layout.details.add_triangle_uv(a, c, d, layout.trim, Vector2.ZERO, uv, v, trim)


## Point in a wall frame, with height relative to grade and outward depth.
static func edge_point(edge: Edge, offset: float, height: float, depth: float) -> Vector3:
	var p := edge.a + edge.along * offset + edge.outward * depth
	return Vector3(p.x, edge.building.ground_y + height, p.y)


func _dress_row(layout: Layout, edge: Edge, style: Dictionary, family: Dictionary,
		blocked: Array[Vector2], bottom: float, height: float, floor_index: int, first_bay: int,
		seed: int, cuts: Array[BuildingRoadClearance.Prism], relief: bool = true) -> void:
	if not family.has("window") or edge.length < float(CONFIG.data["window_min_wall_m"]):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed  # Stack the window pattern vertically.
	var count := bay_count(edge.length)
	var step := edge.length / count
	var bay := 0
	while bay < count:
		var window_roll := rng.randf()
		var width_roll := rng.randf()
		var windows := float(style["ground_windows" if floor_index == 0 else "upper_windows"])
		var span := Vector2(bay * step, (bay + 1) * step)
		if not _overlaps_any(blocked, span):
			var name: String = family["window"]
			var wide := Vector2(span.x, span.y + step)
			if bay + 1 < count and family.has("wide_window") and width_roll < float(style["wide_windows"]) and not _overlaps_any(blocked, wide):
				name = family["wide_window"]
				span = wide
			var centre := edge.a + edge.along * ((span.x + span.y) * 0.5)
			if window_roll < windows or edge.length < float(CONFIG.data["bay_m"]):
				var piece := KitPieces.get_piece(name)
				if piece != null:
					var at := _panel_transform(piece, centre, edge.outward, bottom, span.y - span.x, height)
					at.basis.z *= float(CONFIG.data["window_relief_scale"])
					at.origin += at.basis.z * -piece.bounds.position.z
					at.origin += Vector3(edge.outward.x, 0.0, edge.outward.y) * float(CONFIG.data["joint_m"])
					var window := FacadeWindows.instance_data(layout.variant, floor_index,
						first_bay + floori((span.x + span.y) * 0.5 / step), layout.profile)
					if (_place(layout, piece, at, centre, cuts, window) != null if relief else _clear(piece, at, cuts)):
						_project_window(layout.details, piece, at, edge, window)
				bay += roundi((span.y - span.x) / step)
				continue
			if relief and floor_index == 0 and family.has("base_guard"):
				var guard := KitPieces.get_piece(family["base_guard"])
				if guard != null:
					var at := _panel_transform(guard, centre, edge.outward, bottom, step, minf(height, guard.dims.y))
					_place(layout, guard, at, centre, cuts)
		bay += 1


static func _project_window(out: RoadMeshBuilder.ChunkTriangles, piece: KitPieces.Piece,
		at: Transform3D, edge: Edge, window: Color) -> void:
	var glass := piece.glass_faces
	var vertices: PackedVector3Array = glass[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = glass[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = glass[Mesh.ARRAY_INDEX]
	var normal := Vector3(edge.outward.x, 0.0, edge.outward.y)
	var depth := normal.dot(Vector3(edge.a.x, 0.0, edge.a.y)) + float(CONFIG.data["joint_m"])
	var projection := Transform3D(
		Basis(Vector3.RIGHT - normal * normal.x, Vector3.UP, Vector3.BACK - normal * normal.z),
		normal * depth) * at
	for i: int in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		FacadeWindows.add_pane(out, projection * vertices[a], projection * vertices[b],
			projection * vertices[c], uv[a], uv[b], uv[c], window)


func _trims(layout: Layout, edges: Array[Edge], index: int, family: Dictionary,
		reserved: Array[BuildingBuilder.ReservedSpan], openings: Array,
		height: float, seed: int, cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var edge := edges[index]
	var b := edge.building
	var roof_y := b.ground_y + b.height_m
	var cornice := KitPieces.get_piece(family["cornice"])
	var band := minf(float(CONFIG.data["cornice_height_m"]), height)
	var band_bottom := roof_y - band
	var shared := _party_spans_at_height(edge, band_bottom, roof_y)
	var blocked := garage_spans(edge, reserved, openings, layout.levels - 1, band_bottom)
	var count := bay_count(edge.length)
	var step := edge.length / count
	for i: int in range(count):
		var offset := (i + 0.5) * step
		if cornice != null and not _contains_any(shared, offset) and not _overlaps_any(blocked, Vector2(i * step, (i + 1) * step)):
			var centre := edge.a + edge.along * offset
			var at := _panel_transform(cornice, centre, edge.outward, band_bottom, step, band)
			_place(layout, cornice, at, centre, cuts)
	var previous := edges[posmod(index - 1, edges.size())]
	var winding := edge.outward.dot(Vector2(edge.along.y, -edge.along.x))
	if previous.along.cross(edge.along) * winding < float(CONFIG.data["corner_min_turn"]):
		return
	for span: BuildingBuilder.ReservedSpan in b.reserved:
		if ((span.edge == index and span.from_m <= 0.0)
				or (span.edge == posmod(index - 1, edges.size()) and span.to_m >= previous.length - float(CONFIG.data["joint_m"]))):
			return
	var outward := (edge.outward + previous.outward).normalized()
	var corner_width := minf(float(CONFIG.data["corner_width_m"]), minf(edge.length, previous.length))
	var profile: String = family.get("corner", "")
	if not profile.is_empty():
		var corner := KitPieces.get_piece(profile)
		for row: int in range(layout.levels if corner != null else 0):
			var bottom := b.ground_y + row * height
			if not _corner_blocked(edge, previous, bottom, bottom + height):
				_corner(layout, corner, edge.a, outward, bottom, corner_width, height, cuts)
	var caps: Array = family["cornice_corners"]
	var cap := KitPieces.get_piece(caps[posmod(seed + index, caps.size())])
	if cap != null and not _corner_blocked(edge, previous, band_bottom, roof_y):
		_corner(layout, cap, edge.a, outward, band_bottom, corner_width, band, cuts)


func _corner_blocked(edge: Edge, previous: Edge, bottom: float, top: float) -> bool:
	return _contains_any(_party_spans_at_height(edge, bottom, top), 0.0) or _contains_any(
		_party_spans_at_height(previous, bottom, top), previous.length)


func _corner(layout: Layout, piece: KitPieces.Piece, vertex: Vector2, outward: Vector2,
		bottom: float, width: float, height: float, cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var right := Vector2(outward.y, -outward.x)
	var basis := Basis(Vector3(right.x, 0.0, right.y) * (width / piece.dims.x),
		Vector3.UP * (height / piece.dims.y), Vector3(outward.x, 0.0, outward.y) * (width / piece.dims.z))
	var centre := piece.bounds.get_center()
	var at := Transform3D(basis, Vector3(vertex.x, bottom, vertex.y) - basis * Vector3(centre.x, 0.0, centre.z))
	_place(layout, piece, at, vertex, cuts)


func _roof(layout: Layout, edges: Array[Edge], b: BuildingBuilder.Building, family: Dictionary,
		cuts: Array[BuildingRoadClearance.Prism]) -> void:
	if edges.size() != 4 or b.rings.size() != 1:
		return
	for i: int in range(edges.size()):
		if not is_zero_approx(edges[i].along.dot(edges[(i + 1) % edges.size()].along)):
			return
	var piece := KitPieces.get_piece(family["roof"])
	if piece == null:
		return
	var edge := edges[0]
	var depth := edges[1].length
	var columns := maxi(1, roundi(edge.length / piece.dims.x))
	var rows := maxi(1, roundi(depth / piece.dims.z))
	if rows * columns > int(CONFIG.data["roof_tile_limit"]):
		return
	var dx := edge.length / columns
	var dz := depth / rows
	var right := Vector2(edge.outward.y, -edge.outward.x)
	var basis := Basis(Vector3(right.x, 0.0, right.y) * (dx / piece.dims.x),
		Vector3.UP, Vector3(edge.outward.x, 0.0, edge.outward.y) * (dz / piece.dims.z))
	var y := b.ground_y + b.height_m + float(CONFIG.data["joint_m"])
	for x: int in range(columns):
		for z: int in range(rows):
			var centre := edge.a + edge.along * ((x + 0.5) * dx) - edge.outward * ((z + 0.5) * dz)
			var p := centre - (right * dx - edge.outward * dz) * 0.5
			_place(layout, piece, Transform3D(basis, Vector3(p.x, y, p.y)), centre, cuts)


static func _panel_transform(piece: KitPieces.Piece, centre: Vector2,
		outward: Vector2, bottom: float, width: float, height: float) -> Transform3D:
	# +X right, +Z toward the street. Align the kit mounting plane with the original frontage.
	var right := Vector2(outward.y, -outward.x)
	var basis := Basis(Vector3(right.x, 0.0, right.y) * (width / piece.dims.x),
		Vector3.UP * (height / piece.dims.y), Vector3(outward.x, 0.0, outward.y))
	var lift := float(CONFIG.data["joint_m"])
	var origin := Vector3(centre.x, bottom, centre.y) - basis.x * piece.dims.x * 0.5 + basis.z * lift
	return Transform3D(basis, origin)


func _place(layout: Layout, piece: KitPieces.Piece, at: Transform3D, centre: Vector2,
		cuts: Array[BuildingRoadClearance.Prism], glass: Color = Color(), colour: Color = Color.TRANSPARENT) -> Cell:
	if not _clear(piece, at, cuts):
		return null
	var cell := _get_cell(layout, centre)
	if not cell.pieces.has(piece.name) and not required_piece(piece.name):
		if cell.optional_batches >= optional_batch_limit:
			return null
		cell.optional_batches += 1
	cell._add(piece, at, glass, layout.trim if colour == Color.TRANSPARENT else colour)
	return cell


## Whether an opening or stair batch is exempt from the optional dressing limit.
static func required_piece(name: String) -> bool:
	return KitPieces.role_of(name) in ["window", "window_wide", "door", "door_frame", "stairs"] or name == HouseBuilder.CONFIG.data["post"]


static func _get_cell(layout: Layout, centre: Vector2) -> Cell:
	var coord := _cell_at(centre)
	if not layout.cells.has(coord):
		layout.cells[coord] = Cell.new()
	return layout.cells[coord]


static func _clear(piece: KitPieces.Piece, at: Transform3D,
		cuts: Array[BuildingRoadClearance.Prism]) -> bool:
	return cuts.is_empty() or not hits_road(at * piece.bounds, cuts)


## Whether a piece would protrude into a road-clearance cut.
static func hits_road(bounds: AABB, cuts: Array[BuildingRoadClearance.Prism]) -> bool:
	for cut: BuildingRoadClearance.Prism in cuts:
		var cut_bounds := cut.bounds
		if cut.open_to_sky:
			cut_bounds.size.y = maxf(cut_bounds.size.y, bounds.end.y - cut_bounds.position.y)
		if bounds.intersects(cut_bounds):
			return true
	return false


static func _contains(span: Vector2, offset: float) -> bool:
	return span.x < span.y and offset >= span.x and offset <= span.y


static func _contains_any(spans: Array[Vector2], offset: float) -> bool:
	for span: Vector2 in spans:
		if _contains(span, offset):
			return true
	return false



static func _overlaps_any(spans: Array[Vector2], interval: Vector2) -> bool:
	for span: Vector2 in spans:
		if span.x < span.y and span.x < interval.y and span.y > interval.x:
			return true
	return false


func _chunk_cells(chunk: Vector2i) -> Dictionary[Vector2i, Cell]:
	if not chunks.has(chunk):
		var cells: Dictionary[Vector2i, Cell] = {}
		chunks[chunk] = cells
	return chunks[chunk]


func _dress_house(b: BuildingBuilder.Building, chunk: Vector2i, facade: BuildingBuilder.Facade,
		form: HouseBuilder.Form, entry: HouseBuilder.Entry, openings: Array,
		cuts: Array[BuildingRoadClearance.Prism]) -> Layout:
	var cfg: Dictionary = HouseBuilder.CONFIG.data
	var family: Dictionary = CONFIG.data["families"][HouseBuilder.wall_finish(b)["family"]]
	var piece := KitPieces.get_piece(family["window"] + KitPieces.HOUSE_SUFFIX)
	var layout := Layout.new()
	layout.cells = _chunk_cells(chunk)
	layout.levels = maxi(1, floori((HouseBuilder.wall_top(b) - b.ground_y) / float(cfg["storey_m"]) + 0.001))
	layout.variant = facade.variant
	layout.profile = BuildingBuilder.TREATMENT_PUNCHED
	layout.trim = FacadeWindows.trim_colour("house", facade.variant)
	var edges: Array[Edge] = _building_edges[b]
	if b.entrance != null and b.entrance.edge >= 0 and b.entrance.edge < edges.size():
		var wall := edges[b.entrance.edge]
		var spans := edge_spans(b, wall.index)
		var sill := b.ground_y + (entry.rise if entry != null else 0.0)
		var door_height := float(cfg["door_height_m"])
		var blocked := garage_spans(wall, spans, openings, 0, sill)
		blocked.append_array(_party_spans_at_height(wall, sill, sill + door_height))
		var door := entry.opening if entry != null else entrance_span(wall, spans, blocked)
		if door.y > door.x:
			_mount_entrance({"door_frame": cfg["door_frame"]}, b, facade,
				door, door_height, cuts, layout, entry)
	if entry != null:
		_house_entry(layout, entry, cuts)
	var front := edges[form.front]
	var shutters := HouseBuilder.has_shutters(b)
	var first_bay := 0
	for edge: Edge in edges:
		if edge.length < float(CONFIG.data["window_min_wall_m"]):
			continue
		var bays := maxi(1, roundi(edge.length / float(cfg["window_spacing_m"])))
		for floor_index: int in range(layout.levels):
			var bottom := b.ground_y + floor_index * float(cfg["storey_m"])
			var blocked := garage_spans(edge, edge_spans(b, edge.index), openings, floor_index, bottom)
			blocked.append_array(_party_spans_at_height(edge, bottom, bottom + float(cfg["storey_m"])))
			var width := minf(float(cfg["window_width_m"]), edge.length - 2.0 * float(cfg["window_end_margin_m"]))
			var offsets: PackedFloat32Array
			var balanced := false
			if floor_index == 0 and b.entrance != null and b.entrance.edge == edge.index:
				var door := entrance_span(edge, edge_spans(b, edge.index), blocked)
				var centre := (door.x + door.y) * 0.5
				if door.y > door.x:
					var half := maxf((door.y - door.x) * 0.5, entry.steps_width * 0.5 if entry != null else 0.0)
					half += float(cfg["window_door_clearance_m"])
					blocked.append(Vector2(centre - half, centre + half))
					if edge == front:
						balanced = true
						offsets = _balanced_house_bays(edge.length, centre, width, blocked, cfg)
			if not balanced:
				var stride := 1 if edge == front else int(cfg["rear_bay_stride" if edge.outward.dot(front.outward) < -0.5 else "side_bay_stride"])
				for bay: int in range(0 if stride == 1 else mini(1, bays - 1), bays, stride):
					var offset := edge.length * (bay + 0.5) / bays
					if not _overlaps_any(blocked, Vector2(offset - width * 0.5, offset + width * 0.5)):
						offsets.append(offset)
			var sill := bottom + float(cfg["window_ground_sill_m" if floor_index == 0 else "window_upper_sill_m"])
			for offset: float in offsets:
				_house_window(layout, edge, piece, offset, sill, width,
					float(cfg["window_opening_height_m"]), floor_index,
					first_bay + mini(bays - 1, floori(offset * bays / edge.length)), shutters, cuts)
		if form.dormer != null and HouseBuilder.is_gable(form, edge):
			var mid := (edge.a + edge.b) * 0.5
			var width := float(cfg["window_width_m"])
			var half := edge.along * width * 0.5
			var sill := form.eave_y + float(cfg["window_end_margin_m"])
			var room := minf(form.roof_y(mid - half), form.roof_y(mid + half)) - sill
			var height := minf(float(cfg["window_opening_height_m"]), room - float(cfg["window_end_margin_m"]))
			if height > width * 0.5 and not _overlaps_any(_party_spans_at_height(edge, sill, sill + height), Vector2(edge.length * 0.5 - width, edge.length * 0.5 + width)):
				_house_window(layout, edge, piece, edge.length * 0.5, sill, width, height, 1,
					first_bay + bays / 2, shutters, cuts)
		first_bay += bays
	if form.dormer != null:
		var margin := float(cfg["window_end_margin_m"])
		_house_window(layout, form.dormer, piece, form.dormer.length * 0.5,
			form.dormer_sill + margin, minf(float(cfg["window_width_m"]), form.dormer.length - 2.0 * margin),
			form.dormer_top - form.dormer_sill - 2.0 * margin, 1, first_bay, shutters, cuts)
	for ring_index: int in range(1, b.rings.size()):
		for edge: Edge in ring_edges(b, ring_index):
			if edge.length < float(CONFIG.data["window_min_wall_m"]):
				continue
			var width := minf(float(cfg["window_width_m"]), edge.length - 2.0 * float(cfg["window_end_margin_m"]))
			var offsets := _house_run_bays(Vector2(0.0, edge.length), width, [], float(cfg["window_spacing_m"]))
			for floor_index: int in range(layout.levels):
				var sill := b.ground_y + floor_index * float(cfg["storey_m"])
				sill += float(cfg["window_ground_sill_m" if floor_index == 0 else "window_upper_sill_m"])
				for bay: int in range(offsets.size()):
					_house_window(layout, edge, piece, offsets[bay], sill, width,
						float(cfg["window_opening_height_m"]), floor_index, first_bay + bay, false, cuts, false)
			first_bay += offsets.size()
	_house_chimney(layout, b, form, cuts)
	return layout


func _balanced_house_bays(length: float, door: float, width: float,
		blocked: Array[Vector2], cfg: Dictionary) -> PackedFloat32Array:
	var margin := float(cfg["window_end_margin_m"])
	var left := _house_run_bays(Vector2(margin, door), width, blocked, float(cfg["window_spacing_m"]))
	var right := _house_run_bays(Vector2(door, length - margin), width, blocked, float(cfg["window_spacing_m"]))
	# Keep the windows nearest the door when one side can accommodate many more.
	var offsets := PackedFloat32Array()
	for i: int in range(maxi(0, left.size() - right.size() - 1), left.size()):
		offsets.append(left[i])
	for i: int in range(mini(right.size(), left.size() + 1)):
		offsets.append(right[i])
	return offsets


static func _house_run_bays(span: Vector2, width: float, blocked: Array[Vector2],
		spacing: float) -> PackedFloat32Array:
	var offsets := PackedFloat32Array()
	for run: Vector2 in _unblocked(span, blocked):
		var length := run.y - run.x
		if length < width:
			continue
		var count := maxi(1, roundi(length / spacing))
		for i: int in range(count):
			offsets.append(run.x + length * (i + 0.5) / count)
	return offsets


func _house_window(layout: Layout, edge: Edge, piece: KitPieces.Piece, offset: float,
		sill: float, width: float, height: float, storey: int, bay: int, shutters: bool,
		cuts: Array[BuildingRoadClearance.Prism], relief: bool = true) -> void:
	if piece == null or width <= 0.0 or height <= 0.0:
		return
	var centre := edge.a + edge.along * offset
	var depth := piece.bounds.size.z * float(CONFIG.data["window_relief_scale"])
	var at := _fit_piece(piece, centre, edge.outward, sill, Vector3(width, height, depth))
	at.origin += Vector3(edge.outward.x, 0.0, edge.outward.y) * float(CONFIG.data["joint_m"])
	var window := FacadeWindows.instance_data(layout.variant, storey, bay, layout.profile)
	if not _clear(piece, at, cuts):
		return
	if relief:
		_place(layout, piece, at, centre, cuts, window)
	_project_window(layout.details, piece, at, edge, window)
	if shutters:
		var cfg: Dictionary = HouseBuilder.CONFIG.data
		var shutter := KitPieces.get_piece(KitPieces.HOUSE_SHUTTER)
		var shutter_width := float(cfg["shutter_width_m"])
		var dims := Vector3(shutter_width, height, float(cfg["shutter_depth_m"]))
		for side: float in [-1.0, 1.0]:
			var x := offset + side * (width + shutter_width) * 0.5
			if x - shutter_width * 0.5 < 0.0 or x + shutter_width * 0.5 > edge.length:
				continue
			var pos := edge.a + edge.along * x
			_place(layout, shutter, _fit_piece(shutter, pos, edge.outward, sill, dims),
				pos, cuts, Color(), Color.html(cfg["shutter_colour"]))


func _house_entry(layout: Layout, entry: HouseBuilder.Entry,
		cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var cfg: Dictionary = HouseBuilder.CONFIG.data
	var edge := entry.edge
	if entry.short_step_count() == 0:
		var steps := KitPieces.get_piece(cfg["steps"])
		var landing := entry.door + edge.outward * entry.depth
		var at := _fit_piece(steps, landing, edge.outward, entry.grade_y,
			Vector3(entry.steps_width, entry.stair_rise(), entry.steps_depth))
		_place(layout, steps, at, landing, cuts)
	if not entry.porch:
		return
	var post := KitPieces.get_piece(cfg["post"])
	var rail := KitPieces.get_piece(KitPieces.HOUSE_RAIL)
	var post_width := float(cfg["post_width_m"])
	var foot := entry.deck_y()
	var height := HouseBuilder.canopy_lip(entry) - entry.rise
	var rail_height := float(cfg["rail_height_m"])
	var bar := float(cfg["rail_bar_m"])
	var centre := (entry.opening.x + entry.opening.y) * 0.5
	var step_span := Vector2(centre - entry.steps_width * 0.5 - post_width * 0.5,
		centre + entry.steps_width * 0.5 + post_width * 0.5)
	var runs := _unblocked(entry.deck + Vector2(post_width, -post_width) * 0.5, [step_span])
	var depth := entry.depth - post_width
	for end: float in [entry.deck.x + post_width * 0.5, entry.deck.y - post_width * 0.5]:
		if _contains(step_span, end):
			continue
		var rear := edge.a + edge.along * end
		# The canopy is higher by the wall: fit the rear posts to its underside at their outer face.
		var rear_height := HouseBuilder.canopy_height_at(entry, post_width) - entry.rise
		var upright := _fit_piece(post, rear, edge.outward, foot,
			Vector3(post_width, rear_height, post_width))
		_place(layout, post, upright, rear, cuts)
		var mid := rear + edge.outward * depth * 0.5
		for level: float in [bar, rail_height]:
			var rail_at := _fit_piece(rail, mid, edge.along, foot + level, Vector3(depth, bar, bar))
			_place(layout, rail, rail_at, mid, cuts, Color(), layout.trim)
	for run: Vector2 in runs:
		var gaps := ceili((run.y - run.x) / float(cfg["post_spacing_m"]))
		for i: int in range(gaps + 1):
			var offset := lerpf(run.x, run.y, float(i) / maxi(1, gaps))
			var pos := edge.a + edge.along * offset + edge.outward * depth
			var upright := _fit_piece(post, pos, edge.outward, foot,
				Vector3(post_width, height, post_width))
			_place(layout, post, upright, pos, cuts)
			if i > 0:
				var length := (run.y - run.x) / gaps
				pos -= edge.along * length * 0.5
				for level: float in [bar, rail_height]:
					var rail_at := _fit_piece(rail, pos, edge.outward, foot + level, Vector3(length, bar, bar))
					_place(layout, rail, rail_at, pos, cuts, Color(), layout.trim)


func _house_chimney(layout: Layout, b: BuildingBuilder.Building, form: HouseBuilder.Form,
		cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var point := HouseBuilder.chimney_point(b, form)
	if point == Vector2.INF:
		return
	var cfg: Dictionary = HouseBuilder.CONFIG.data
	var piece := KitPieces.get_piece(KitPieces.HOUSE_CHIMNEY)
	var size: Array = cfg["chimney_size_m"]
	var top := form.roof_y(point) + float(cfg["chimney_above_m"])
	var bottom := form.roof_y(point) - float(cfg["chimney_embed_m"])
	var at := _fit_piece(piece, point - form.side * float(size[1]) * 0.5, form.side, bottom,
		Vector3(size[0], top - bottom, size[1]))
	_place(layout, piece, at, point, cuts)


static func _fit_piece(piece: KitPieces.Piece, centre: Vector2, outward: Vector2,
		bottom: float, size: Vector3) -> Transform3D:
	var scale := size / piece.bounds.size
	var normal := Vector3(outward.x, 0.0, outward.y)
	var basis := Basis(Vector3.UP.cross(normal) * scale.x, Vector3.UP * scale.y, normal * scale.z)
	var anchor := Vector3(piece.bounds.get_center().x, piece.bounds.position.y, piece.bounds.position.z)
	return Transform3D(basis, Vector3(centre.x, bottom, centre.y) - basis * anchor
		+ normal * float(CONFIG.data["joint_m"]))
