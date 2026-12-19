class_name FacadeTiler
extends RefCounted
## Split the outer walls at openings and shared spans, then fit whole kit bays into
## each run. Keep the generated wall behind each replaced panel in the same 64 m cell
## as its kit piece so both have the same distance origin at the LOD switch.

const CONFIG: JSON = preload("res://assets/buildings/kit/facades.json")
const PRESETS: JSON = preload("res://core/settings/presets.json")

static var _preset: Dictionary = PRESETS.data["deck"]

enum PanelKind { WALL, WINDOW, SHOP }


const BATCH_COLOURS := 1
const BATCH_CUSTOM := 2


## Packed render inputs. Only the main thread turns these into rendering resources.
class RenderPart:
	var name: String
	var piece_name: String
	var buffer: PackedFloat32Array
	var flags: int
	var surface: Array
	var bounds: AABB
	var distance: Vector2
	var fade: Vector2

	## Create and upload one render part within the streamer's attachment budget.
	func make_node(material: Material) -> GeometryInstance3D:
		var instance: GeometryInstance3D
		if not piece_name.is_empty():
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
			batch.multimesh = mm
			instance = batch
		else:
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
			var extrusion := MeshInstance3D.new()
			extrusion.mesh = mesh
			extrusion.material_override = material
			instance = extrusion
		instance.name = name
		instance.custom_aabb = bounds
		instance.visibility_range_begin = distance.x
		instance.visibility_range_end = distance.y
		instance.visibility_range_begin_margin = fade.x
		instance.visibility_range_end_margin = fade.y
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		return instance


class Cell:
	var pieces: Dictionary[String, Array] = {}
	var window_data: Dictionary[String, Array] = {}
	var trim_data: Dictionary[String, Array] = {}
	var fallback: RoadMeshBuilder.ChunkTriangles = RoadMeshBuilder.ChunkTriangles.new()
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


class PanelSpan:
	var span: Vector2
	var cell: Cell
	var bay: int
	var kind: PanelKind


class Layout:
	var levels: int
	var variant: int
	var profile: int
	var trim: Color
	var panels: Dictionary[int, Array] = {} # edge * levels + floor -> sorted PanelSpans
	var cells: Dictionary[Vector2i, Cell]


## The mounted leaf and frame, in entrance-local coordinates, also used by an interior exit.
class DoorAssembly:
	var pieces: Dictionary[String, Transform3D] = {}
	var trim: Color
	var glass: Color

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
				part.set_surface_override_material(piece.trim_surface, KitPieces.trim_material(piece, trim))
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
	var party_checked: bool = false
	var party: Array[Vector2] = []

	func _init(owner: BuildingBuilder.Building, start: Vector2, end: Vector2, winding: float) -> void:
		building = owner
		a = start
		b = end
		length = a.distance_to(b)
		along = (b - a).normalized()
		outward = Vector2(along.y, -along.x) * winding

	func _bounds() -> Rect2:
		return Rect2(a, Vector2.ZERO).expand(b)


var chunks: Dictionary[Vector2i, Dictionary] = {}
var entrances: Dictionary[String, DoorAssembly] = {}
var _edges: Dictionary[Vector2i, Array] = {}
var _building_edges: Dictionary[BuildingBuilder.Building, Array] = {}
var _required: Dictionary[String, bool] = {}


## Index neighbouring edges once, including houses whose facades stay generated.
func _init(buildings: Array[BuildingBuilder.Building]) -> void:
	var gap := float(CONFIG.data["party_gap_m"])
	for family: Dictionary in (CONFIG.data["families"] as Dictionary).values():
		_required[family["door_frame"]] = true
	for door: String in CONFIG.data["doors"]:
		_required[door] = true
	for building: BuildingBuilder.Building in buildings:
		if building.rings.is_empty() or building.kind in BuildingBuilder.CANOPY_KINDS:
			continue
		var edges := _ring_edges(building)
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
	return float(_preset["facade_lod0_m"]) + float(_preset["facade_fade_m"]) + float(CONFIG.data["stream_lead_m"])


## Main-thread facade upload budget, independent of road and shape streaming.
static func attach_budget_usec() -> int:
	return roundi(float(_preset["facade_attach_budget_ms"]) * 1000.0)


## Load the facade pieces once during the testbed's loading screen.
static func warm_assets() -> void:
	var names: Dictionary[String, bool] = {}
	for family: Dictionary in CONFIG.data["families"].values():
		for pick: Variant in family.values():
			for name: String in pick if pick is Array else [pick]:
				names[name] = true
	for name: String in CONFIG.data["doors"]:
		names[name] = true
	for name: String in names:
		KitPieces.get_piece(name)


## Whether the facade style has a kit treatment.
static func can_dress(b: BuildingBuilder.Building) -> bool:
	if b.rings.is_empty() or b.kind in BuildingBuilder.CANOPY_KINDS or b.height_m <= 0.0:
		return false
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	return not _family(facade).is_empty()


static func _family(facade: BuildingBuilder.Facade) -> Dictionary:
	var style: Dictionary = CONFIG.data["styles"].get(facade.style, {})
	var families: Array = style.get("families", [])
	return {} if families.is_empty() else CONFIG.data["families"][families[posmod(facade.variant, families.size())]]


## Return equal-width bays, choosing the smaller count when halfway between two sizes.
static func bay_count(length: float) -> int:
	var target := float(CONFIG.data["bay_m"])
	return ceili(length / target - 0.5) if length >= target else 0


## Split real height evenly across tagged levels or the existing estimated storey height.
static func storey_count(height: float, levels: float) -> int:
	return maxi(1, roundi(levels if levels > 0.0 else height / BuildingBuilder.STOREY_M))


## Place the kit pieces and return the wall panels they replace in the near mesh.
func dress(b: BuildingBuilder.Building, chunk: Vector2i, openings: Array,
		cuts: Array[BuildingRoadClearance.Prism], flat_roof: bool) -> Layout:
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	var family := _family(facade)
	if family.is_empty() or not _building_edges.has(b) or b.height_m <= 0.0:
		return null
	var style: Dictionary = CONFIG.data["styles"][facade.style]
	var edges: Array[Edge] = _building_edges[b]
	var layout := Layout.new()
	layout.levels = storey_count(b.height_m, b.levels)
	layout.variant = facade.variant
	layout.profile = BuildingBuilder.FACADE_STYLES[facade.style]
	layout.trim = FacadeWindows.trim_colour(facade.style, facade.variant)
	var height := b.height_m / layout.levels
	if not chunks.has(chunk):
		var cells: Dictionary[Vector2i, Cell] = {}
		chunks[chunk] = cells
	layout.cells = chunks[chunk]
	var seed := hash(b.id)
	var first_bay := 0
	for index: int in range(edges.size()):
		var edge: Edge = edges[index]
		if is_zero_approx(edge.length):
			continue
		var shared := _party_spans(edge)
		var spans := _edge_spans(b, index)
		for floor_index: int in range(layout.levels):
			var bottom := b.ground_y + floor_index * height
			var blocked := _garage_spans(edge, spans, openings, floor_index, bottom)
			var door := Vector2.ZERO
			if floor_index == 0 and b.entrance != null and b.entrance.edge == index:
				door = _entrance_span(edge, spans, blocked + shared)
				if door.x < door.y and _mount_entrance(family, b, facade, door, height, cuts, layout) == null:
					door = Vector2.ZERO
			var panels := _dress_row(layout, edge, style, family, spans, shared, blocked, door,
				bottom, height, floor_index, first_bay, hash(Vector2i(seed, index)), cuts)
			if not panels.is_empty():
				layout.panels[index * layout.levels + floor_index] = panels
		if bay_count(edge.length) > 0:
			_trims(layout, edges, index, family, shared, spans, openings, height, seed, cuts)
		first_bay += maxi(1, bay_count(edge.length))
	if flat_roof:
		_roof(layout, edges, b, family, cuts)
	# The clearance builder has already cut elevated road openings out of the original
	# extrusion. Keep that geometry whole, with the surviving kit pieces mounted proud.
	if not cuts.is_empty():
		layout.panels.clear()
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
	var reserved := _edge_spans(b, b.entrance.edge)
	var blocked := _garage_spans(edge, reserved, openings, 0, b.ground_y)
	var span := _entrance_span(edge, reserved, blocked + _party_spans(edge))
	if span.x >= span.y:
		return null
	var facade := b.facade if b.facade != null else BuildingBuilder.fallback_facade(b)
	return _mount_entrance(_family(facade), b, facade, span,
		b.height_m / storey_count(b.height_m, b.levels), cuts)


static func _edge_spans(b: BuildingBuilder.Building, edge: int) -> Array[BuildingBuilder.ReservedSpan]:
	var spans: Array[BuildingBuilder.ReservedSpan] = []
	for span: BuildingBuilder.ReservedSpan in b.reserved:
		if span.edge == edge:
			spans.append(span)
	return spans


## Show the kit and generated wall pairs directly in a preview.
static func add_to_chunk(chunk: Node3D, cells: Dictionary, material: Material, far_end: float,
		preset: Dictionary = {}) -> void:
	var parts := render_parts(cells, far_end, preset)
	if parts.is_empty():
		return
	var root := Node3D.new()
	root.name = "facade_kit"
	for part: RenderPart in parts:
		var instance := part.make_node(material)
		if instance != null:
			root.add_child(instance)
	chunk.add_child(root)


## Prepare render parts from the tiler's live cells in a preview or unit test.
static func render_parts(cells: Dictionary, far_end: float,
		preset: Dictionary = {}) -> Array[RenderPart]:
	return cached_render_parts(pack_cells(cells), far_end, preset)


## Convert tile placements to Godot multimesh buffers and bounded wall uploads for disk.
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
		for point: Vector3 in cell.fallback.vertices:
			bounds = bounds.expand(point)
		packed[coord] = {"bounds": bounds, "batches": batches, "walls": pack_walls(cell.fallback)}
	return packed


## Pack triangle positions, normals, colours and UVs without making rendering resources.
static func pack_walls(faces: RoadMeshBuilder.ChunkTriangles) -> Array:
	var parts: Array = []
	var limit := int(CONFIG.data["wall_triangles_per_upload"]) * 3
	for start: int in range(0, faces.vertices.size(), limit):
		var end := mini(start + limit, faces.vertices.size())
		var normals := PackedVector3Array()
		normals.resize(end - start)
		for i: int in range(start, end, 3):
			var normal := (faces.vertices[i + 2] - faces.vertices[i]).cross(
				faces.vertices[i + 1] - faces.vertices[i]).normalized()
			for vertex: int in range(3):
				normals[i - start + vertex] = normal
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = faces.vertices.slice(start, end)
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = faces.colors.slice(start, end)
		arrays[Mesh.ARRAY_TEX_UV] = faces.uvs.slice(start, end)
		arrays[Mesh.ARRAY_TEX_UV2] = faces.uv2s.slice(start, end)
		parts.append(arrays)
	return parts


## Unpack render descriptors from cached buffers without touching the rendering server.
static func cached_render_parts(cells: Dictionary, far_end: float,
		preset: Dictionary = {}) -> Array[RenderPart]:
	var parts: Array[RenderPart] = []
	var graphics := _preset if preset.is_empty() else preset
	var distance: float = graphics["facade_lod0_m"]
	var margin: float = graphics["facade_fade_m"]
	for coord: Vector2i in cells:
		var cell: Dictionary = cells[coord]
		var bounds: AABB = cell["bounds"]
		var walls: Array = cell["walls"]
		for i: int in range(walls.size()):
			var extrusion := RenderPart.new()
			extrusion.name = "facade_%d_%d_%d_lod1" % [coord.x, coord.y, i]
			extrusion.surface = walls[i]
			extrusion.bounds = bounds
			extrusion.distance = Vector2(distance, far_end)
			extrusion.fade = Vector2(margin, margin)
			parts.append(extrusion)
		var batches: Dictionary = cell["batches"]
		for piece_name: String in batches:
			var batch := RenderPart.new()
			batch.name = "%s_%d_%d_lod0" % [piece_name, coord.x, coord.y]
			batch.piece_name = piece_name
			batch.flags = batches[piece_name][0]
			batch.buffer = batches[piece_name][1]
			batch.bounds = bounds
			batch.distance = Vector2(0.0, distance)
			batch.fade = Vector2(0.0, margin)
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


static func _ring_edges(building: BuildingBuilder.Building) -> Array[Edge]:
	var result: Array[Edge] = []
	var ring := building.rings[0]
	var winding := -1.0 if Geometry2D.is_polygon_clockwise(ring) else 1.0
	for i: int in range(ring.size()):
		result.append(Edge.new(building, ring[i], ring[(i + 1) % ring.size()], winding))
	return result


func _party_spans(edge: Edge) -> Array[Vector2]:
	if edge.party_checked:
		return edge.party
	edge.party_checked = true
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
				if span.y - span.x >= float(CONFIG.data["party_min_overlap_m"]):
					edge.party.append(span)
	return edge.party


static func _garage_spans(edge: Edge, reserved: Array[BuildingBuilder.ReservedSpan],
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


static func _entrance_span(edge: Edge, reserved: Array[BuildingBuilder.ReservedSpan],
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
		span: Vector2, height: float, cuts: Array[BuildingRoadClearance.Prism], layout: Layout = null) -> DoorAssembly:
	var doors: Array = CONFIG.data["doors"]
	var door := KitPieces.get_piece(doors[posmod(hash(b.id), doors.size())])
	var frame := KitPieces.get_piece(family["door_frame"])
	if door == null or frame == null:
		return null
	var centre := b.entrance.point
	var outward := b.entrance.outward.normalized()
	var width := span.y - span.x
	var h_scale := height / frame.dims.y
	var frame_at := _panel_transform(frame, centre, outward, b.ground_y, width, height)
	var door_at := _panel_transform(door, centre, outward, b.ground_y,
		door.dims.x * width / frame.dims.x, door.dims.y * h_scale)
	# Centre both meshes on the authored wall plane, with the leaf slightly forward.
	frame_at.origin -= frame_at.basis.z * frame.bounds.get_center().z
	door_at.origin -= door_at.basis.z * (door.bounds.get_center().z - float(CONFIG.data["joint_m"]))
	if not _clear(frame, frame_at, cuts) or not _clear(door, door_at, cuts):
		return null
	var foot := Vector3(centre.x, b.ground_y, centre.y)
	var towards_street := Vector3(outward.x, 0.0, outward.y)
	var local := Transform3D(Basis(Vector3.UP.cross(towards_street), Vector3.UP, towards_street), foot).inverse()
	var assembly := DoorAssembly.new()
	assembly.pieces[frame.name] = local * frame_at
	assembly.pieces[door.name] = local * door_at
	assembly.trim = FacadeWindows.trim_colour(facade.style, facade.variant)
	assembly.glass = FacadeWindows.instance_data(facade.variant, 0, 0,
		BuildingBuilder.FACADE_STYLES[facade.style], FacadeWindows.DOOR)
	if layout != null:
		var cell := _get_cell(layout, centre)
		cell._add(frame, frame_at, assembly.glass, assembly.trim)
		cell._add(door, door_at, assembly.glass, assembly.trim)
		entrances[b.id] = assembly
	return assembly


func _dress_row(layout: Layout, edge: Edge, style: Dictionary, family: Dictionary,
		reserved: Array[BuildingBuilder.ReservedSpan], shared: Array[Vector2], blocked: Array[Vector2],
		door: Vector2, bottom: float, height: float, floor_index: int, first_bay: int, seed: int,
		cuts: Array[BuildingRoadClearance.Prism]) -> Array[PanelSpan]:
	var tiles: Array[PanelSpan] = []
	var shops: Array[Vector2] = []
	if floor_index == 0:
		for span: BuildingBuilder.ReservedSpan in reserved:
			if span.kind == "storefront":
				shops.append(Vector2(span.from_m, span.to_m))
	var breaks: Array[float] = [0.0, edge.length]
	for spans: Array[Vector2] in [shared, blocked, shops, [door] as Array[Vector2]]:
		for span: Vector2 in spans:
			breaks.append(clampf(span.x, 0.0, edge.length))
			breaks.append(clampf(span.y, 0.0, edge.length))
	breaks.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed  # stack the pattern vertically on the same unbroken runs
	for i: int in range(breaks.size() - 1):
		var lo := breaks[i]
		var hi := breaks[i + 1]
		var middle := (lo + hi) * 0.5
		if hi - lo <= float(CONFIG.data["joint_m"]) or _contains_any(blocked, middle):
			continue
		if _contains(door, middle):
			if is_equal_approx(lo, door.x):
				_cover(tiles, _get_cell(layout, edge.building.entrance.point), door, first_bay, PanelKind.WALL)
			continue
		if bay_count(edge.length) == 0:
			continue
		var party := _contains_any(shared, middle)
		var shop := not party and _contains_any(shops, middle)
		var count := maxi(1, bay_count(hi - lo))
		var step := (hi - lo) / count
		var bay := 0
		while bay < count:
			var piece_name := str(family.get("wall", ""))
			var bays := 1
			var windows := float(style.get("ground_windows" if floor_index == 0 else "upper_windows", 0.0))
			var window_roll := rng.randf()
			var width_roll := rng.randf()
			if party:
				piece_name = str(family.get("party_wall", piece_name))
			elif shop:
				piece_name = family["shop"]
			elif window_roll < windows:
				piece_name = str(family.get("window", ""))
				if bay + 1 < count and family.has("wide_window") and width_roll < float(style["wide_windows"]):
					piece_name = family["wide_window"]
					bays = 2
			elif floor_index == 0 and family.has("base_trim"):
				piece_name = family["base_trim"]
			elif floor_index == layout.levels - 1 and family.has("top_trim"):
				piece_name = family["top_trim"]
			if piece_name == family.get("wall") and family.has("wide_wall") and bay + 1 < count:
				piece_name = family["wide_wall"]
				bays = 2
			var span := Vector2(lo + bay * step, lo + (bay + bays) * step)
			bay += bays
			var piece := KitPieces.get_piece(piece_name) if not piece_name.is_empty() else null
			if piece == null:
				continue
			var centre := edge.a + edge.along * ((span.x + span.y) * 0.5)
			var at := _panel_transform(piece, centre, edge.outward, bottom, span.y - span.x, height)
			if not cuts.is_empty():
				at.origin -= at.basis.z * piece.bounds.position.z
			var midpoint := (span.x + span.y) * 0.5
			var edge_bays := maxi(1, bay_count(edge.length))
			var window_bay := first_bay + clampi(floori(midpoint / edge.length * edge_bays), 0, edge_bays - 1)
			var glass := FacadeWindows.instance_data(layout.variant, floor_index, window_bay,
				layout.profile, FacadeWindows.SHOP if shop else 0) if piece.has_glass else Color()
			var cell := _place(layout, piece, at, centre, cuts, glass)
			if cell != null:
				var kind := PanelKind.SHOP if shop else (PanelKind.WINDOW if piece.has_glass else PanelKind.WALL)
				_cover(tiles, cell, span, window_bay, kind)
				if floor_index == 0 and not shop and not party and piece_name == family.get("wall") and family.has("base_guard"):
					var guard := KitPieces.get_piece(family["base_guard"])
					if guard != null:
						var guard_at := _panel_transform(guard, centre, edge.outward, bottom, span.y - span.x, minf(height, guard.dims.y))
						guard_at.origin += at.basis.z * maxf(0.0, piece.bounds.end.z)
						_place(layout, guard, guard_at, centre, cuts)
	return tiles


static func _cover(tiles: Array[PanelSpan], cell: Cell, span: Vector2, bay: int, kind: PanelKind) -> void:
	if (kind == PanelKind.WALL and not tiles.is_empty() and tiles[-1].kind == kind
			and tiles[-1].cell == cell and is_equal_approx(tiles[-1].span.y, span.x)):
		tiles[-1].span.y = span.y
	else:
		var panel := PanelSpan.new()
		panel.span = span
		panel.cell = cell
		panel.bay = bay
		panel.kind = kind
		tiles.append(panel)


func _trims(layout: Layout, edges: Array[Edge], index: int, family: Dictionary,
		shared: Array[Vector2], reserved: Array[BuildingBuilder.ReservedSpan], openings: Array,
		height: float, seed: int, cuts: Array[BuildingRoadClearance.Prism]) -> void:
	var edge := edges[index]
	var b := edge.building
	var roof_y := b.ground_y + b.height_m
	var cornice := KitPieces.get_piece(family["cornice"])
	var band := minf(float(CONFIG.data["cornice_height_m"]), height)
	var blocked := _garage_spans(edge, reserved, openings, layout.levels - 1, roof_y - band)
	var count := bay_count(edge.length)
	var step := edge.length / count
	for i: int in range(count):
		var offset := (i + 0.5) * step
		if cornice != null and not _contains_any(shared, offset) and not _overlaps_any(blocked, Vector2(i * step, (i + 1) * step)):
			var centre := edge.a + edge.along * offset
			var at := _panel_transform(cornice, centre, edge.outward, roof_y - band, step, band)
			_place(layout, cornice, at, centre, cuts)
	var previous := edges[posmod(index - 1, edges.size())]
	var winding := edge.outward.dot(Vector2(edge.along.y, -edge.along.x))
	if previous.along.cross(edge.along) * winding < float(CONFIG.data["corner_min_turn"]):
		return
	if _contains_any(shared, 0.0) or _contains_any(_party_spans(previous), previous.length):
		return
	for span: BuildingBuilder.ReservedSpan in b.reserved:
		if ((span.edge == index and span.from_m <= 0.0)
				or (span.edge == posmod(index - 1, edges.size()) and span.to_m >= previous.length - float(CONFIG.data["joint_m"]))):
			return
	var outward := (edge.outward + previous.outward).normalized()
	var corner_width := float(CONFIG.data["corner_width_m"])
	var profile: String = family.get("corner", "")
	if not profile.is_empty():
		var corner := KitPieces.get_piece(profile)
		for row: int in range(layout.levels if corner != null else 0):
			_corner(layout, corner, edge.a, outward, b.ground_y + row * height, corner_width, height, cuts)
	var caps: Array = family["cornice_corners"]
	var cap := KitPieces.get_piece(caps[posmod(seed + index, caps.size())])
	if cap != null:
		_corner(layout, cap, edge.a, outward, roof_y - band, corner_width, band, cuts)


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
		cuts: Array[BuildingRoadClearance.Prism], glass: Color = Color()) -> Cell:
	if not _clear(piece, at, cuts):
		return null
	var cell := _get_cell(layout, centre)
	var optional_count := 0
	if not cell.pieces.has(piece.name) and not _required.has(piece.name):
		for name: String in cell.pieces:
			if not _required.has(name):
				optional_count += 1
		if optional_count >= int(CONFIG.data["batches_per_cell"]) - _required.size():
			return null
	cell._add(piece, at, glass, layout.trim)
	return cell


static func _get_cell(layout: Layout, centre: Vector2) -> Cell:
	var coord := _cell_at(centre)
	if not layout.cells.has(coord):
		layout.cells[coord] = Cell.new()
	return layout.cells[coord]


static func _clear(piece: KitPieces.Piece, at: Transform3D,
		cuts: Array[BuildingRoadClearance.Prism]) -> bool:
	if not cuts.is_empty():
		# The road clip may open the cut through the roof of a low building.
		var bounds: AABB = at * piece.bounds
		for cut: BuildingRoadClearance.Prism in cuts:
			if bounds.end.y >= cut.bounds.position.y and bounds.intersects(AABB(
					cut.bounds.position, Vector3(cut.bounds.size.x, INF, cut.bounds.size.z))):
				return false
	return true


static func _contains(span: Vector2, offset: float) -> bool:
	return span.x < span.y and offset >= span.x and offset <= span.y


static func _contains_any(spans: Array[Vector2], offset: float) -> bool:
	for span: Vector2 in spans:
		if _contains(span, offset):
			return true
	return false



static func _overlaps_any(spans: Array[Vector2], interval: Vector2) -> bool:
	for span: Vector2 in spans:
		if span.x < interval.y and span.y > interval.x:
			return true
	return false
