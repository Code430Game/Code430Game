class_name MapRenderer
extends RefCounted
## Renders the road graph and water into one texture, once, for the overview map and minimap.
##
## The texture covers the pack bbox at `metres_per_pixel`. Drawing happens in a
## SubViewport with a Node2D that draws polylines and polygons; after one frame the
## viewport texture is copied into an ImageTexture and the viewport is freed.
## world_to_pixel / pixel_to_world are pure so they can be tested headless.

const DEFAULT_METRES_PER_PIXEL := 2.0
const ROAD_WIDTH_PX := {"motorway": 4.0, "trunk": 4.0, "primary": 3.0, "secondary": 2.5, "tertiary": 2.0, "raceway": 4.0}
const DEFAULT_ROAD_WIDTH_PX := 1.5
const BACKGROUND := Color(0.09, 0.10, 0.12)
const WATER := Color(0.16, 0.32, 0.45)
const BUILDING := Color(0.20, 0.21, 0.24)
const PARKING := Color(0.25, 0.26, 0.29)  # lots: a shade lighter than buildings, under them
const GARAGE := Color(0.45, 0.62, 0.9)
const MAP_EDGE := Color(0.9, 0.35, 0.3, 0.85)  # where the map ends (add-map-horizon)
const MAP_EDGE_PX := 2.0
const GREEN := {"park": Color(0.17, 0.27, 0.17), "garden": Color(0.17, 0.27, 0.17), "grass": Color(0.16, 0.24, 0.16), "wood": Color(0.13, 0.23, 0.14), "scrub": Color(0.16, 0.24, 0.15)}  # underground garages: a dashed outline over the buildings (their marker is a PlaceIcons garage)

var metres_per_pixel: float = DEFAULT_METRES_PER_PIXEL
var min_x: float = 0.0
var min_z: float = 0.0
var size_px: Vector2i = Vector2i.ZERO
var texture: Texture2D
## Map shape jobs still running on the worker pool. A scene that closes mid-job never resumes
## render(), so its owner calls drain() on the way out: a job left uncollected crashed the engine
## at exit.
static var _pending: Array[int] = []
var _viewport: SubViewport  # holds the drawn map; freed with its host
## The map's edge runs (MapExtent.edges()), drawn over everything; empty: no edge line.
var edge: Array = []


## Sets the world bounds the texture covers (local metres).
func set_bounds(bounds: Vector4, mpp: float = DEFAULT_METRES_PER_PIXEL) -> void:
	metres_per_pixel = mpp
	min_x = bounds.x
	min_z = bounds.y
	size_px = Vector2i(int(ceil((bounds.z - bounds.x) / mpp)), int(ceil((bounds.w - bounds.y) / mpp)))


## World xz -> pixel coordinates in the texture.
func world_to_pixel(x: float, z: float) -> Vector2:
	return Vector2((x - min_x) / metres_per_pixel, (z - min_z) / metres_per_pixel)


## Pixel coordinates -> world xz.
func pixel_to_world(px: Vector2) -> Vector2:
	return Vector2(px.x * metres_per_pixel + min_x, px.y * metres_per_pixel + min_z)


## Width in pixels for a road class.
static func road_width_px(road_class: String) -> float:
	return ROAD_WIDTH_PX.get(road_class.replace("_link", ""), DEFAULT_ROAD_WIDTH_PX)


## Draws the map into `texture`. Must be called from a node in the tree; awaits one frame.
## Place markers (services, garages) aren't baked in: the maps draw them with PlaceIcons at
## screen size so they stay sharp at any zoom (add-map-legend).
## A turf's hatching: diagonal lines every `step` pixels, kept to the inside of the ring `pts`.
static func turf_hatch(pts: PackedVector2Array, step: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if pts.size() < 3:
		return out
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var line := PackedVector2Array([Vector2(x, r.end.y), Vector2(x + r.size.y, r.position.y)])
		for seg in Geometry2D.intersect_polyline_with_polygon(line, pts):
			if seg.size() >= 2:
				out.append(seg)
		x += step
	return out


func render(host: Node, graph: RoadGraph, water: Array[WaterBuilder.WaterPolygon], buildings: Array[BuildingBuilder.Building] = [], lots: Array = [], green: Array = [], turfs: Array = []) -> void:
	# The shapes are worked out on a worker thread (tens of thousands of footprints froze the game
	# for ~7 s on the Deck when this ran inside _draw); the canvas then draws a few big arrays.
	var layers := {}
	var tree := host.get_tree()
	# The task gets copies of the numbers it needs, never `self`: a test (or a scene change) can drop
	# this renderer while the task still runs.
	var frame := Vector3(min_x, min_z, metres_per_pixel)
	var task := WorkerThreadPool.add_task(MapRenderer._build_into.bind(layers, frame, graph, water, buildings, lots, green), false, "map texture layers")
	_pending.append(task)
	while _pending.has(task) and not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	if not _pending.has(task):
		return  # drain() already collected it: the scene closed
	_pending.erase(task)
	WorkerThreadPool.wait_for_task_completion(task)
	if not is_instance_valid(host) or not host.is_inside_tree():
		return  # the scene closed while the shapes were worked out
	last_layers_ms = int(layers.get("ms", 0))
	var viewport := SubViewport.new()
	viewport.size = size_px
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	var canvas := MapCanvas.new()
	canvas.renderer = self
	canvas.layers = layers
	canvas.turfs = turfs
	viewport.add_child(canvas)
	host.add_child(viewport)
	await RenderingServer.frame_post_draw
	if not is_instance_valid(viewport):
		return
	# The viewport keeps what it drew (UPDATE_ONCE): its texture is the map, with no copy back
	# from the GPU. It stays in the tree for as long as the map is used.
	texture = viewport.get_texture()
	_viewport = viewport


## The map's shapes in texture pixels, ready to draw: one triangle array for the ground layers
## (green, lots, buildings in that order), one for water, the underground garages' outlines, and
## the roads as line segments grouped by width and colour. `frame` is (min_x, min_z, metres per
## pixel). Static and pure, so it runs on a worker thread.
static func build_layers(frame: Vector3, graph: RoadGraph, water: Array[WaterBuilder.WaterPolygon], buildings: Array[BuildingBuilder.Building], lots: Array, green: Array) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var under := Triangles.new()
	for area: Dictionary in green:
		var gp := _to_pixels_2d(frame, area["vertices"])
		var tris: PackedInt32Array = area["triangles"]
		var col: Color = GREEN.get(area["kind"], GREEN["grass"])
		for t in range(0, tris.size() - 2, 3):
			under.add(gp[tris[t]], gp[tris[t + 1]], gp[tris[t + 2]], col)
	var garages: Array[PackedVector2Array] = []
	for lot: ParkingLotBuilder.Lot in lots:
		var pts := _to_pixels_2d(frame, lot.outer)
		if lot.kind == "underground":
			garages.append(pts)  # drawn on top of the buildings
			continue
		var idx := Geometry2D.triangulate_polygon(pts)
		for t in range(0, idx.size(), 3):
			under.add(pts[idx[t]], pts[idx[t + 1]], pts[idx[t + 2]], PARKING)
	for b in buildings:
		var pts := _to_pixels_2d(frame, b.roof_vertices)
		for t in range(0, b.roof_triangles.size(), 3):
			under.add(pts[b.roof_triangles[t]], pts[b.roof_triangles[t + 1]], pts[b.roof_triangles[t + 2]], BUILDING)
	var wet := Triangles.new()
	for w in water:
		var pts := PackedVector2Array()
		for v in w.vertices:
			pts.append(_px(frame, v.x, v.y))
		for t in range(0, w.triangles.size(), 3):
			wet.add(pts[w.triangles[t]], pts[w.triangles[t + 1]], pts[w.triangles[t + 2]], WATER)
	var roads := {}  # "width|colour" -> {"width", "color", "segments": PackedVector2Array}
	for eid in graph.sorted_edge_ids():
		var e: RoadGraph.RoadEdge = graph.edges[eid]
		var color: Color = (RoadGraphDebugView.DEBUG_COLORS.get(e.road_class, Color.WHITE) as Color).darkened(0.25)
		var width := MapRenderer.road_width_px(e.road_class)
		var key := "%s|%s" % [width, color.to_html()]
		if not roads.has(key):
			roads[key] = {"width": width, "color": color, "segments": PackedVector2Array()}
		var seg: PackedVector2Array = roads[key]["segments"]
		for i in range(e.polyline.size() - 1):
			seg.append(_px(frame, e.polyline[i].x, e.polyline[i].z))
			seg.append(_px(frame, e.polyline[i + 1].x, e.polyline[i + 1].z))
		roads[key]["segments"] = seg
	var road_list: Array = roads.values()
	road_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["width"] < b["width"])  # wide roads on top
	return {"under": under, "garages": garages, "water": wet, "roads": road_list, "ms": Time.get_ticks_msec() - t0}


## Waits for every map shape job still running (called when the scene that started them leaves).
static func drain() -> void:
	for task in _pending:
		WorkerThreadPool.wait_for_task_completion(task)
	_pending.clear()


## The worker task: a static callable (a lambda would keep this renderer's instance bound, and
## the engine crashed on exit when a test dropped the renderer while the task ran).
static func _build_into(out: Dictionary, frame: Vector3, graph: RoadGraph, water: Array[WaterBuilder.WaterPolygon], buildings: Array[BuildingBuilder.Building], lots: Array, green: Array) -> void:
	out.merge(build_layers(frame, graph, water, buildings, lots, green))


static func _to_pixels_2d(frame: Vector3, vertices: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(vertices.size())
	for i in vertices.size():
		out[i] = _px(frame, vertices[i].x, vertices[i].y)
	return out


static func _px(frame: Vector3, x: float, z: float) -> Vector2:
	return Vector2((x - frame.x) / frame.z, (z - frame.y) / frame.z)


var last_layers_ms: int = 0  # how long the worker took to work out the shapes (for the log)


## Filled triangles collected for one draw call, skipping slivers and non-finite corners. The
## canvas re-triangulates anything given to draw_colored_polygon and prints "Invalid polygon
## data, triangulation failed" for triangles it rejects (hundreds per map redraw).
class Triangles:
	extends RefCounted
	var points := PackedVector2Array()
	var colors := PackedColorArray()

	func add(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
		if not (a.is_finite() and b.is_finite() and c.is_finite()) or absf((b - a).cross(c - a)) < 0.5:
			return
		points.append(a)
		points.append(b)
		points.append(c)
		colors.append(col)
		colors.append(col)
		colors.append(col)

	## Draws them in one call, already triangulated (nothing re-checked).
	func draw_on(item: RID) -> void:
		if not points.is_empty():
			RenderingServer.canvas_item_add_triangle_array(item, PackedInt32Array(), points, colors)


## Draws the prepared layers in texture pixel space.
class MapCanvas:
	extends Node2D
	var renderer: MapRenderer
	var layers: Dictionary = {}
	var turfs: Array = []  # Turf (add-hostile-gang): a hatched fill and an edge over everything

	## A faction's turf: hatching in its colour and a solid edge, drawn last so it reads on the
	## minimap's crop as well as the full map.
	func _draw_turf(t: Turf) -> void:
		var pts := PackedVector2Array()
		for p in t.ring:
			pts.append(renderer.world_to_pixel(p.x, p.y))
		if pts.size() < 3:
			return
		var col := PlaceIcons.color("turf")
		var fill := Triangles.new()
		var idx := Geometry2D.triangulate_polygon(pts)
		for i in range(0, idx.size(), 3):
			fill.add(pts[idx[i]], pts[idx[i + 1]], pts[idx[i + 2]], Color(col, 0.18))
		fill.draw_on(get_canvas_item())
		for seg in MapRenderer.turf_hatch(pts, 6.0):
			draw_polyline(seg, Color(col, 0.45), 1.0, true)
		var edge := pts.duplicate()
		edge.append(pts[0])
		draw_polyline(edge, col, 2.0, true)

	func _draw() -> void:
		var t_start := Time.get_ticks_usec()
		draw_rect(Rect2(Vector2.ZERO, Vector2(renderer.size_px)), BACKGROUND)
		(layers["under"] as Triangles).draw_on(get_canvas_item())
		var t_under := Time.get_ticks_usec()
		for ring: PackedVector2Array in layers["garages"]:
			for i in range(ring.size()):
				draw_dashed_line(ring[i], ring[(i + 1) % ring.size()], GARAGE, 1.5, 4.0)
		var t_gar := Time.get_ticks_usec()
		(layers["water"] as Triangles).draw_on(get_canvas_item())
		var t_wat := Time.get_ticks_usec()
		var nseg := 0
		for road: Dictionary in layers["roads"]:
			draw_multiline(road["segments"], road["color"], road["width"], true)
			nseg += (road["segments"] as PackedVector2Array).size() / 2
		var t_road := Time.get_ticks_usec()
		print("map draw: under %d tris %.0f ms, garages %d %.0f ms, water %.0f ms, roads %d segments in %d groups %.0f ms" % [
			(layers["under"] as Triangles).points.size() / 3, (t_under - t_start) / 1000.0, (layers["garages"] as Array).size(), (t_gar - t_under) / 1000.0,
			(t_wat - t_gar) / 1000.0, nseg, (layers["roads"] as Array).size(), (t_road - t_wat) / 1000.0])
		for t: Turf in turfs:
			_draw_turf(t)
		for e: Dictionary in renderer.edge:
			var a: Vector2 = e["a"]
			var b: Vector2 = e["b"]
			draw_line(renderer.world_to_pixel(a.x, a.y), renderer.world_to_pixel(b.x, b.y), MapRenderer.MAP_EDGE, MapRenderer.MAP_EDGE_PX, true)
