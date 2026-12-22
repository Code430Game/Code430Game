class_name Minimap
extends Control
## Corner minimap: a crop of the map texture around the player, rotated so the way the
## player faces points up: the camera's look direction on foot (also the aim), the car's
## heading when driving. One textured quad per frame, no extra rendering.
##
## On a garage level (GarageBuilder.level_at) it draws that garage's floor instead: outline,
## stalls, ramps and columns, closer in, until the player is back near the top of a ramp.

const VIEW_RADIUS_M := 180.0
const GARAGE_VIEW_RADIUS_M := 60.0
const PLAYER_MARKER_PX := 8.0
const BORDER := Color(0.85, 0.85, 0.85, 0.7)
const COMPASS_INSET_PX := 12.0
const COMPASS_COLOR := Color(1.0, 1.0, 1.0, 0.9)
const GARAGE_FLOOR := Color(0.2, 0.21, 0.24)
const GARAGE_STALL := Color(0.7, 0.7, 0.66, 0.8)
## The map's grid rotation (MapGrid), so N points to true north on a turned grid.
var grid_rotation_deg: float = 0.0

const GARAGE_RAMP := Color(0.34, 0.36, 0.4)
const GARAGE_COLUMN := Color(0.5, 0.5, 0.48)
const POLICE_BLUE := Color(0.2, 0.45, 1.0)
const POLICE_RED := Color(1.0, 0.18, 0.2)
const POLICE_FLASH_S := 0.25  # half a red-blue flash cycle
const BLIP_EDGE_PX := 6.0  # markers keep this far inside the border
const DASHES := 6  # dashes in the searching helicopter's ring

const OBJECTIVE_GOLD := Color(1.0, 0.82, 0.2)
const GIVER_BLUE := Color(0.3, 0.8, 1.0)

var renderer: MapRenderer
var player: Node3D
## Where "up" comes from: a Callable returning a world xz forward vector (the scene gives the
## camera's look on foot), or empty to use the player's own facing (a car's heading).
var heading_source: Callable = Callable()
## Moving markers set each frame by the scene: [{"at": Vector3, "color": Color, "shape": String,
## "flash": bool}]. Shapes: "cross" (the default; ambulances on a call), "dot" (police cars and
## officers) and "helicopter" (a ring round a dot). Police colours flash red and blue when
## `flash` is set; a police marker off the edge is pinned to the edge so the chase reads.
## `seen` (default true): a police dot is solid while that unit sees the player and hollow
## otherwise; `searching`: the helicopter's ring is dashed while it circles where it lost them
## (update-police-pursuit 1.3). "pickup" (add-pickups): a pulsing diamond in the tone's
## accent with a cross for health or a bar for armour; never pinned to the edge.
## "objective" (add-story-pack): the active mission's place, a pulsing gold ring pinned to
## the edge when out of view; "giver": where a mission is offered, a small blue ring, only in view.
var blips: Array = []
## Fixed places (Services.Place: services and garages), drawn with PlaceIcons, upright, only
## while inside the map (add-map-legend).
var places: Array = []
## The pack's garages (MapPack.garages), for the floor view while the player is inside one.
var garages: Array[GarageBuilder.Garage] = []
## The garage being drawn, or null for the street map; updated each frame.
var garage: GarageBuilder.Garage


func _process(_delta: float) -> void:
	var previous := garage
	garage = GarageBuilder.level_at(garages, player.global_position) if player != null and not garages.is_empty() else null
	if garage != null and garage != previous:
		PlayLog.event("garage_entered", {"id": garage.id, "driving": player is VehicleBody3D}, player.global_position)
	queue_redraw()


## The forward direction the map turns to: `heading_source` when set, else the player's facing.
func heading() -> Vector3:
	if heading_source.is_valid():
		var h: Vector3 = heading_source.call()
		h.y = 0.0
		if h.length_squared() > 1e-6:
			return h.normalized()
	return -player.global_basis.z if player != null else Vector3.FORWARD


## Rotation to apply to the map so `heading` (world xz forward) points up on screen.
static func map_rotation_for(heading: Vector3) -> float:
	return -atan2(heading.x, -heading.z)


## Unit screen direction of true north on a map rotated by `rot` (up is -y on screen), for a
## grid turned `grid_rotation_deg` clockwise (MapGrid).
static func north_on_screen(rot: float, grid_rotation_deg := 0.0) -> Vector2:
	return MapGrid.north(grid_rotation_deg).rotated(rot)


func _draw() -> void:
	if renderer == null or renderer.texture == null or player == null:
		return
	var centre := size * 0.5
	var scale := (size.x * 0.5) / VIEW_RADIUS_M * renderer.metres_per_pixel
	var rot := map_rotation_for(heading())
	var player_px := renderer.world_to_pixel(player.global_position.x, player.global_position.z)
	draw_rect(Rect2(Vector2.ZERO, size), MapRenderer.BACKGROUND)
	if garage != null:
		scale = (size.x * 0.5) / GARAGE_VIEW_RADIUS_M * renderer.metres_per_pixel
		_draw_garage(garage, Vector2(player.global_position.x, player.global_position.z), centre, rot, scale / renderer.metres_per_pixel)
	else:
		draw_set_transform(centre, rot, Vector2(scale, scale))
		draw_texture(renderer.texture, -player_px)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if garage == null:
		var inner_places := Rect2(Vector2.ZERO, size).grow(-BLIP_EDGE_PX)
		var r := PlaceIcons.num("minimap_radius_px", 7.0)
		for pl: Services.Place in places:
			var at_px := centre + ((renderer.world_to_pixel(pl.at.x, pl.at.z) - player_px) * scale).rotated(rot)
			if inner_places.grow(-r).has_point(at_px):
				PlaceIcons.draw(self, at_px, pl.kind, r)
	var flash_red := fmod(Time.get_ticks_msec() / 1000.0, POLICE_FLASH_S * 2.0) < POLICE_FLASH_S
	for b: Dictionary in blips:
		var at: Vector3 = b["at"]
		var off := (renderer.world_to_pixel(at.x, at.z) - player_px) * scale
		var px := centre + off.rotated(rot)
		var shape := str(b.get("shape", "cross"))
		var inner := Rect2(Vector2.ZERO, size).grow(-BLIP_EDGE_PX)
		if shape == "objective":
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU / 0.9)
			px = pin_to_edge(px, centre, inner)
			draw_circle(px, 7.0 + 1.5 * pulse, Color(0, 0, 0, 0.55), false, 4.0)
			draw_circle(px, 7.0 + 1.5 * pulse, OBJECTIVE_GOLD, false, 2.5)
			draw_circle(px, 2.5, OBJECTIVE_GOLD)
			continue
		if shape == "giver":
			if inner.has_point(px):
				draw_circle(px, 6.0, Color(1, 1, 1, 0.9), false, 2.0)
				draw_circle(px, 4.5, GIVER_BLUE)
			continue
		if shape == "pickup":
			if inner.has_point(px):
				_draw_pickup(px, str(b.get("kind", "")), b.get("color", Color.WHITE), bool(b.get("useful", true)))
			continue
		if shape == "cross":
			if not inner.has_point(px):
				continue
			var c: Color = b.get("color", Color.WHITE)
			draw_rect(Rect2(px - Vector2(5, 5), Vector2(10, 10)), Color(1, 1, 1, 0.9))
			draw_rect(Rect2(px - Vector2(1.5, 4), Vector2(3, 8)), c)
			draw_rect(Rect2(px - Vector2(4, 1.5), Vector2(8, 3)), c)
			continue
		px = pin_to_edge(px, centre, inner)
		var colour := POLICE_RED if bool(b.get("flash", false)) and flash_red else POLICE_BLUE
		var sees := bool(b.get("seen", true))
		if shape == "helicopter":
			if bool(b.get("searching", false)):
				_draw_dashed_ring(px, 7.0, Color(1, 1, 1, 0.9))  # circling where it lost them
				_draw_dashed_ring(px, 5.5, colour)
			else:
				draw_circle(px, 7.0, Color(1, 1, 1, 0.9), false, 2.0)
				draw_circle(px, 5.5, colour, false, 2.0)
			if sees:
				draw_circle(px, 2.5, colour)
		elif sees:
			draw_circle(px, 4.5, Color(1, 1, 1, 0.9))
			draw_circle(px, 3.2, colour)
		else:
			draw_circle(px, 4.5, Color(1, 1, 1, 0.9), false, 1.5)  # hollow: this unit has lost sight
			draw_circle(px, 3.0, colour, false, 1.5)
	var tip := centre + Vector2(0, -PLAYER_MARKER_PX)
	var left := centre + Vector2(-PLAYER_MARKER_PX * 0.7, PLAYER_MARKER_PX * 0.7)
	var right := centre + Vector2(PLAYER_MARKER_PX * 0.7, PLAYER_MARKER_PX * 0.7)
	draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(1.0, 0.3, 0.25))
	_draw_compass(centre, rot)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER, false, 2.0)


## `px` if it lies inside `inner`, else the point where the line from `centre` towards it
## leaves `inner`, so a marker beyond the map's edge sits on the edge in its direction.
## A ring of DASHES short arcs around `c`.
## A pickup that would give the player nothing now (update-player-hud) is dim and still.
func _draw_pickup(px: Vector2, kind: String, accent: Color, useful: bool = true) -> void:
	if not useful:
		accent = Color(accent, 0.35)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 0.8) if useful else 1.0
	var r := 5.5
	var diamond := PackedVector2Array([px + Vector2(0, -r), px + Vector2(r, 0), px + Vector2(0, r), px + Vector2(-r, 0), px + Vector2(0, -r)])
	var halo := r + 2.0 + 3.0 * pulse
	draw_polyline(PackedVector2Array([px + Vector2(0, -halo), px + Vector2(halo, 0), px + Vector2(0, halo), px + Vector2(-halo, 0), px + Vector2(0, -halo)]), Color(accent, 0.6 * (1.0 - pulse)), 1.5)
	draw_colored_polygon(diamond.slice(0, 4), Color(0.05, 0.06, 0.08, 0.85))
	draw_polyline(diamond, accent, 1.5)
	if kind == "health":
		draw_rect(Rect2(px - Vector2(1, 3), Vector2(2, 6)), accent)
		draw_rect(Rect2(px - Vector2(3, 1), Vector2(6, 2)), accent)
	else:
		draw_rect(Rect2(px - Vector2(2.5, 1), Vector2(5, 2)), accent)


func _draw_dashed_ring(c: Vector2, radius: float, colour: Color) -> void:
	for i in range(DASHES):
		var a0 := TAU * float(i) / DASHES
		draw_arc(c, radius, a0, a0 + TAU / DASHES * 0.55, 4, colour, 2.0, true)


static func pin_to_edge(px: Vector2, centre: Vector2, inner: Rect2) -> Vector2:
	if inner.has_point(px):
		return px
	var d := px - centre
	var t := 1.0
	if d.x != 0.0:
		t = minf(t, ((inner.end.x if d.x > 0.0 else inner.position.x) - centre.x) / d.x)
	if d.y != 0.0:
		t = minf(t, ((inner.end.y if d.y > 0.0 else inner.position.y) - centre.y) / d.y)
	return centre + d * maxf(t, 0.0)


## The garage's floor (outline filled), its ramps, stall outlines and columns, in metres
## around the player through the same centre-rotate transform as the street map.
func _draw_garage(g: GarageBuilder.Garage, at: Vector2, centre: Vector2, rot: float, px_per_m: float) -> void:
	draw_set_transform(centre, rot, Vector2(px_per_m, px_per_m))
	var floor: Array[PackedVector2Array] = [g.outer] if g.holes.is_empty() else g.floor_parts
	for part in floor:
		var points := PackedVector2Array()
		for p in part:
			points.append(p - at)
		if not Geometry2D.triangulate_polygon(points).is_empty():
			draw_colored_polygon(points, GARAGE_FLOOR)
	for r in g.ramps:
		if r.dir.is_zero_approx():
			continue  # no direction: its quad would be four collinear points
		var a := Vector2(r.start.x, r.start.z) - at
		var b := Vector2(r.end.x, r.end.z) - at
		var side := Vector2(-r.dir.y, r.dir.x) * GarageBuilder.RAMP_WIDTH_M * 0.5
		draw_colored_polygon(PackedVector2Array([a - side, b - side, b + side, a + side]), GARAGE_RAMP)
	if g.lot != null:
		for s in g.lot.stalls:
			var c := ParkingLotBuilder.stall_corners(s)
			for i in range(c.size()):
				c[i] -= at
			c.append(c[0])
			draw_polyline(c, GARAGE_STALL, 1.0 / px_per_m)
	for p in g.columns:
		draw_rect(Rect2(p - at - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), GARAGE_COLUMN)
	for outline: PackedVector2Array in [g.outer] + g.holes:
		if not outline.is_empty():
			var ring := PackedVector2Array()
			for p in outline:
				ring.append(p - at)
			ring.append(ring[0])
			draw_polyline(ring, MapRenderer.GARAGE, 2.0 / px_per_m)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## N at the rim where north points, with short ticks for the other three directions.
func _draw_compass(centre: Vector2, rot: float) -> void:
	var radius := size.x * 0.5 - COMPASS_INSET_PX
	var north := north_on_screen(rot, grid_rotation_deg)
	var font := ThemeDB.fallback_font
	for k in range(4):
		var dir := north.rotated(PI * 0.5 * k)
		var at := centre + dir * radius
		if k == 0:
			draw_circle(at, 8.0, Color(0.1, 0.1, 0.12, 0.8))
			draw_string(font, at + Vector2(-4.5, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COMPASS_COLOR)
		else:
			draw_line(at - dir * 3.0, at + dir * 3.0, COMPASS_COLOR, 2.0)
