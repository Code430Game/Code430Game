class_name ParkedCars
extends Node3D
## Cars parked in the lots' stalls: deterministic, drawn like traffic, takeable.
##
## Which stalls hold a car, and which car, comes from a seed made of the lot id and the
## current block of hours (`hour_bucket`), so every peer sees the same cars and a lot fills
## and empties through the day without flicker. Commercial lots (fee or operator) are fuller
## by day, residential ones at night. Cars are drawn from one MultiMesh per catalogue vehicle
## and LOD, refreshed a few times a second, within `draw_radius_m` of a player and no more than
## the preset's `parked_cars_per_chunk` per chunk (the stalls farthest from every player stay
## empty). The nearest few get a pooled TrafficCar body so they can be hit and taken: frozen
## while nothing is near and dynamic with their real mass while a vehicle is within a metre.
## Cars keep their position when they settle or give up their body. A taken car's stall stays
## empty for the session.

## Emitted when a car is taken from a stall here (the host tells the other peers).
signal stall_taken(key: String)
## Emitted when a showroom car is put back in its stall here (the host tells the other peers).
signal stall_restored(key: String)

const CONFIG_PATH := "res://world/dressing/parking_config.json"
const BODY_SCENE := preload("res://world/traffic/traffic_car.tscn")
const TAIL_SHADER := preload("res://actors/vehicles/car_tail.gdshader")
## Cell size of the lookup grid: the per-tick body check and the draw pass only visit the cells
## near a player instead of every parked car in the city (thousands in a big pack).
const CELL_M := 32.0
## A taken showroom car is back in its stall once every player is this far from it.
const SHOWROOM_RETURN_M := 100.0
const SHOWROOM_OVERHANG_M := 0.5  # a car this much longer than its stall still parks in it
const SHOWROOM_GAP_M := 1.0  # room left along the aisle round a vehicle standing across stalls

class Parked:
	extends RefCounted
	var lot: ParkingLotBuilder.Lot
	var stall: ParkingLotBuilder.Stall
	var key: String  # lot id + stall index: stable across sessions and peers
	var vehicle_id: String
	var color: Color
	var chunk: Vector2i
	var moved: Transform3D  # where its body left it after a knock (IDENTITY when untouched)
	var moved_set: bool = false
	var sideways: bool = false  # too long for a stall: it stands across several, along the aisle
	var centre := Vector2.INF  # the middle of the stalls it stands across
	var body: TrafficCar = null
	var agent: TrafficAgent = null  # for the body (take and hit handling read it)

	## Where the car is now on the ground (x, z): its body, else where a knock left it, else
	## its stall. Body selection measures from here, so a pushed car stays selectable.
	func position_2d() -> Vector2:
		if body != null and is_instance_valid(body):
			return Vector2(body.global_position.x, body.global_position.z)
		if moved_set:
			return Vector2(moved.origin.x, moved.origin.z)
		return home()

	## The middle of its stall, or of the stalls a long vehicle stands across.
	func home() -> Vector2:
		return centre if centre.is_finite() else stall.centre

	## The stall's own floor height (asphalt or garage deck), wherever the car has been pushed.
	func ground_y() -> float:
		return stall.y if not is_nan(stall.y) else lot.ground_y

	## Where a drivable car replacing this one goes: the body's pose (or the saved one), never below
	## the stall's floor. A woken body rests on its box, 0.1 m above its origin, so its origin sits
	## below the ground; a car placed there started with its wheels in the road (#445).
	func take_pose() -> Transform3D:
		var t := body.global_transform if body != null and is_instance_valid(body) else transform()
		t.origin.y = maxf(t.origin.y, ground_y())
		return t

	## The asphalt or garage floor transform, or where a physics body left the car.
	func transform() -> Transform3D:
		if moved_set:
			return moved
		var y := stall.y if not is_nan(stall.y) else lot.ground_y
		var f := Vector3(stall.facing.x, 0.0, stall.facing.y)
		if sideways:
			f = Vector3(-f.z, 0.0, f.x)
		return Transform3D(Basis.looking_at(f, Vector3.UP), Vector3(home().x, y, home().y))


var config: Dictionary = {}
var lots: Array = []  # ParkingLotBuilder.Lot
## Lots that show every vehicle in the catalogue once, in this order (add-race-tracks).
var showroom := PackedStringArray()
## False on a co-op guest: only the host decides when a showroom car goes back.
var restores: bool = true
## Positions cars are drawn around (the players). Set each frame by the scene.
var anchors: PackedVector3Array = PackedVector3Array()
## Clock hour (0..24), set by the scene; occupancy follows it in blocks of `hour_bucket`.
var hour: float = 12.0
## The hour the stalls were first filled for (set the clock before `setup`).
var setup_hour: float = -1.0
## Pins the share of occupied stalls (screenshots, `--parking-occupancy=`); negative: use the table.
var occupancy_override: float = -1.0
var per_chunk_cap: int = 120
var bodies_max: int = 8
var lod0_m: float = 80.0
var cars: Array[Parked] = []  # occupied stalls for the current hour block
var _grid: Dictionary = {}  # Vector2i cell -> Array[Parked]
## Cars a knock moved off their stall: the grid indexes stalls, so _near checks these too.
var _displaced: Dictionary = {}  # Parked -> true
var _by_key: Dictionary = {}  # Parked.key -> Parked
var _showroom_cars: Dictionary = {}  # Parked.key -> Parked, taken or not
var taken: Dictionary = {}  # Parked.key -> true for the session
var _bucket: int = -1
var _meshes: Dictionary = {}  # "vehicle_id:lod" -> MultiMeshInstance3D
var _vehicle_footprints: Dictionary[String, Vector2] = {}  # centred width and length enclosing both LODs and the body
var _bodies: Array[TrafficCar] = []
var _warned_body_pool: bool = false
var _refresh_left: float = 0.0
var _tail_material: ShaderMaterial
var _lamp_material: StandardMaterial3D
var _body_material: StandardMaterial3D


func _ready() -> void:
	if config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		config = parsed if parsed is Dictionary else {}


## Takes the pack's lots and builds the meshes and body pool.
func setup(pack_lots: Array, showroom_lots: PackedStringArray = PackedStringArray()) -> void:
	lots = pack_lots
	showroom = showroom_lots
	setup_hour = hour
	var preset: Dictionary = Settings.presets.get(Settings.current_preset_name, {})
	per_chunk_cap = int(preset.get("parked_cars_per_chunk", per_chunk_cap))
	bodies_max = int(preset.get("parked_car_bodies", bodies_max))
	lod0_m = float(preset.get("vehicle_lod0_m", lod0_m))
	_tail_material = ShaderMaterial.new()
	_tail_material.shader = TAIL_SHADER
	_body_material = VehicleMesh.body_material(Color.WHITE)
	## Parked cars are switched off: their headlights keep the lamp colour but never glow.
	_lamp_material = VehicleMesh.light_material().duplicate()
	_lamp_material.emission_enabled = false
	var drawn: Array = (config.get("vehicle_weights", {}) as Dictionary).keys()
	if not showroom.is_empty():
		for id in VehicleCatalogue.ids():
			if not drawn.has(id):
				drawn.append(id)
	for id: String in drawn:
		if not VehicleCatalogue.has(id):
			continue
		var size := VehicleMesh.box_size(VehicleCatalogue.entry(id))
		var footprint := Vector2(size.x, size.z)
		for lod in [VehicleMesh.Lod.LOD0, VehicleMesh.Lod.LOD1]:
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "parked_%s_lod%d" % [id, lod]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			var mesh := VehicleMesh.build(VehicleCatalogue.entry(id), lod, true, VehicleCatalogue.livery(id))
			var bounds := mesh.get_aabb()
			var half := bounds.position.abs().max(bounds.end.abs())
			footprint = footprint.max(Vector2(half.x, half.z) * 2.0)
			mesh.surface_set_material(0, _body_material)
			mesh.surface_set_material(2, _lamp_material)
			mesh.surface_set_material(3, _tail_material)
			mm.mesh = mesh
			mm.instance_count = 16
			mm.visible_instance_count = 0
			mmi.multimesh = mm
			add_child(mmi)
			_meshes["%s:%d" % [id, lod]] = mmi
		_vehicle_footprints[id] = footprint
	for i in range(bodies_max):
		var body: TrafficCar = BODY_SCENE.instantiate()
		body.set_meta("parked", true)
		add_child(body)
		body.process_mode = Node.PROCESS_MODE_DISABLED
		body.global_position = Vector3(0, -1000, 0)
		_bodies.append(body)
	fill()


## The hour block an hour falls in.
func bucket_of(h: float) -> int:
	return int(floor(fposmod(h, 24.0) / float(config.get("hour_bucket", 3))))


## Share of a lot's stalls occupied at `h`.
func occupancy(lot: ParkingLotBuilder.Lot, h: float) -> float:
	if occupancy_override >= 0.0:
		return occupancy_override
	var table: Dictionary = config.get("occupancy", {})
	var kind: Dictionary = table.get("commercial" if lot.is_commercial() else "residential", {"day": 0.5, "night": 0.5})
	var day: Array = config.get("day_hours", [7, 19])
	var is_day := h >= float(day[0]) and h < float(day[1])
	return float(kind["day"] if is_day else kind["night"])


## Recomputes which stalls hold which cars for the current hour block (deterministic).
func fill() -> void:
	for c in cars:
		_release(c)
	cars.clear()
	_grid.clear()
	_displaced.clear()
	_by_key.clear()
	_bucket = bucket_of(hour)
	var weights: Dictionary = config.get("vehicle_weights", {"sedan": 1.0})
	var ids: Array[String] = []
	var total := 0.0
	for id: String in weights:
		if VehicleCatalogue.has(id):
			ids.append(id)
			total += float(weights[id])
	var choices_by_size := {}
	var mid_hour := (_bucket + 0.5) * float(config.get("hour_bucket", 3))
	for lot: ParkingLotBuilder.Lot in lots:
		if showroom.has(lot.id):
			continue
		var share := occupancy(lot, mid_hour)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(lot.id) ^ (_bucket * 7919)
		for s in lot.stalls:
			var roll := rng.randf()
			var pick := rng.randf()
			var colour_roll := rng.randi()
			var key := "%s#%d" % [lot.id, s.index]
			if roll >= share or taken.has(key):
				continue
			var choices := ids
			var weight := total
			if ParkingLotBuilder.DRAWN_KINDS.has(lot.kind):
				var stall_size := Vector2(s.width, s.depth)
				if not choices_by_size.has(stall_size):
					var fitting: Array[String] = []
					var fitting_weight := 0.0
					for candidate in ids:
						var footprint: Vector2 = _vehicle_footprints.get(candidate, Vector2.INF)
						if footprint.x <= stall_size.x and footprint.y <= stall_size.y:
							fitting.append(candidate)
							fitting_weight += float(weights[candidate])
					choices_by_size[stall_size] = [fitting, fitting_weight]
				choices = choices_by_size[stall_size][0]
				weight = choices_by_size[stall_size][1]
			if weight <= 0.0:
				continue
			pick *= weight
			var id: String = choices[choices.size() - 1]
			for candidate in choices:
				pick -= float(weights[candidate])
				if pick <= 0.0:
					id = candidate
					break
			_add(_parked(lot, s, id, colour_roll))
	_fill_showroom()


func _parked(lot: ParkingLotBuilder.Lot, s: ParkingLotBuilder.Stall, id: String, colour_roll: int) -> Parked:
	var palette: Array = VehicleCatalogue.livery(id).get("colors", VehicleCatalogue.entry(id).get("colors", [[1, 1, 1]]))
	var col: Array = palette[colour_roll % palette.size()]
	var p := Parked.new()
	p.lot = lot
	p.stall = s
	p.key = "%s#%d" % [lot.id, s.index]
	p.vehicle_id = id
	p.color = Color(float(col[0]), float(col[1]), float(col[2]))
	p.chunk = RoadGeometry.chunk_of(Vector3(s.centre.x, 0.0, s.centre.y))
	return p


func _add(p: Parked) -> void:
	cars.append(p)
	_by_key[p.key] = p
	var cell := _cell_of(p.home())
	if not _grid.has(cell):
		_grid[cell] = []
	(_grid[cell] as Array).append(p)


## Every vehicle in the catalogue once, in catalogue order, along the showroom lots' stalls. One
## longer than a stall stands across several, along the aisle. The same at every hour and on
## every peer; a taken car's stall stays empty until `_restore_showroom` puts it back.
func _fill_showroom() -> void:
	_showroom_cars.clear()
	var stalls: Array = []  # [lot, stall], in filling order
	for id in showroom:
		for lot: ParkingLotBuilder.Lot in lots:
			if lot.id == id:
				for s in lot.stalls:
					stalls.append([lot, s])
	if stalls.is_empty():
		return
	var at := 0
	var left_out := PackedStringArray()
	for id in VehicleCatalogue.ids():
		var size: Vector2 = _vehicle_footprints.get(id, Vector2.ZERO)
		var run := _next_run(stalls, at, size)
		if run.is_empty():
			left_out.append(id)
			continue
		at = run[1]
		var first: Array = stalls[run[0]]
		var last: Array = stalls[at - 1]
		var p := _parked(first[0], first[1], id, hash(id))
		p.sideways = at - run[0] > 1
		p.centre = ((first[1] as ParkingLotBuilder.Stall).centre + (last[1] as ParkingLotBuilder.Stall).centre) * 0.5
		_showroom_cars[p.key] = p
		if not taken.has(p.key):
			_add(p)
	if not left_out.is_empty():
		push_warning("showroom: no stall left for %s" % ", ".join(left_out))


## [first, one past the last] of the next stalls from `from` that hold a vehicle of `size`
## (width, length): one stall, or a row side by side for a vehicle longer or wider than a stall.
## [] if none.
func _next_run(stalls: Array, from: int, size: Vector2) -> Array:
	for i in range(from, stalls.size()):
		var s: ParkingLotBuilder.Stall = stalls[i][1]
		if size.y <= s.depth + SHOWROOM_OVERHANG_M and size.x <= s.width:
			return [i, i + 1]
		var needed := ceili((size.y + SHOWROOM_GAP_M) / s.width)
		if i + needed > stalls.size() or size.x > s.depth:
			continue
		var row := true
		for k in range(i + 1, i + needed):
			var a: ParkingLotBuilder.Stall = stalls[k - 1][1]
			var b: ParkingLotBuilder.Stall = stalls[k][1]
			var step := b.centre - a.centre
			if a.facing.dot(b.facing) < 0.99 or absf(step.dot(a.facing)) > 0.2 or absf(step.length() - s.width) > 0.2:
				row = false
				break
		if row:
			return [i, i + needed]
	return []


## Puts taken showroom cars back once every player is well away, so the lineup is never short.
func _restore_showroom() -> void:
	for key: String in _showroom_cars:
		if taken.has(key) and _distance((_showroom_cars[key] as Parked).home()) > SHOWROOM_RETURN_M:
			restore(key)
			stall_restored.emit(key)


## Any peer: the showroom car of stall `key` is back.
func restore(key: String) -> void:
	if not taken.erase(key) or not _showroom_cars.has(key):
		return
	var p: Parked = _showroom_cars[key]
	p.moved_set = false
	_add(p)
	render()


static func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL_M)), int(floor(p.y / CELL_M)))


## [distance, car] for every car within `radius` of a player, nearest first, measured from
## where each car is now; visits only the grid cells around the players, plus the cars a
## knock moved off their stalls and the cars holding a body (both can be far from their stall).
func _near(radius: float) -> Array:
	var seen := {}
	var out: Array = []
	var consider := func(c: Parked) -> void:
		if c == null or seen.has(c):
			return
		seen[c] = true
		var d := _distance(c.position_2d())
		if d <= radius:
			out.append([d, c])
	for a in anchors:
		var lo := _cell_of(Vector2(a.x - radius, a.z - radius))
		var hi := _cell_of(Vector2(a.x + radius, a.z + radius))
		for cx in range(lo.x, hi.x + 1):
			for cy in range(lo.y, hi.y + 1):
				for c: Parked in _grid.get(Vector2i(cx, cy), []):
					consider.call(c)
	for c: Parked in _displaced:
		consider.call(c)
	for b in _bodies:
		if b.agent != null:
			consider.call(car_for(b))
	out.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	return out


func _physics_process(delta: float) -> void:
	if anchors.is_empty() or _meshes.is_empty():
		return
	if bucket_of(hour) != _bucket:
		fill()
	_update_bodies()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = float(config.get("refresh_s", 0.5))
		if restores and not _showroom_cars.is_empty():
			_restore_showroom()
		render()


func _distance(p: Vector2) -> float:
	var best := INF
	for a in anchors:
		best = minf(best, Vector2(a.x - p.x, a.z - p.y).length())
	return best


## The cars to draw: within the draw radius, nearest first, at most the cap per chunk.
func visible_cars() -> Array[Parked]:
	var near := _near(float(config.get("draw_radius_m", 350.0)))
	var per_chunk := {}
	var out: Array[Parked] = []
	for pair: Array in near:
		var c: Parked = pair[1]
		var n := int(per_chunk.get(c.chunk, 0))
		if n >= per_chunk_cap and not _showroom_cars.has(c.key):
			continue
		per_chunk[c.chunk] = n + 1
		out.append(c)
	return out


func render() -> void:
	var groups := {}
	for c in visible_cars():
		var t := c.transform() if c.body == null else c.body.global_transform
		var lod := VehicleMesh.Lod.LOD0 if _distance(c.home()) <= lod0_m else VehicleMesh.Lod.LOD1
		var key := "%s:%d" % [c.vehicle_id, lod]
		if not _meshes.has(key):
			continue
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append([t, c.color])
	for key: String in _meshes:
		var mm: MultiMesh = (_meshes[key] as MultiMeshInstance3D).multimesh
		var list: Array = groups.get(key, [])
		if list.size() > mm.instance_count:
			mm.instance_count = int(list.size() * 1.5)
		for i in range(list.size()):
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
			mm.set_instance_custom_data(i, Color(0, 0, 0, 0))
		mm.visible_instance_count = list.size()


## Gives the nearest cars bodies; frozen unless a vehicle is close, refrozen where they rest.
func _update_bodies() -> void:
	var near := _near(float(config.get("body_radius_m", 45.0)))
	var wanted := {}
	for i in range(mini(near.size(), _bodies.size())):
		wanted[near[i][1]] = true
	for b in _bodies:
		var held := car_for(b) if b.agent != null else null
		if held != null and not wanted.has(held):
			_release(held)
	for c: Parked in wanted:
		if c.body == null:
			_attach(c)
		if c.body == null:
			if not _warned_body_pool:
				_warned_body_pool = true
				print("WARNING: parked-car body pool exhausted (%s, %d wanted, %d in range)" % [body_pool_line(), wanted.size(), near.size()])
			continue
		if c.body.vehicle_near():
			if c.body.freeze:
				c.body.wake()  # dynamic before any contact: a car you hit moves with its mass
				c.body.speed_cap = float(config.get("separation_cap_mps", 25.0))
		elif not c.body.freeze and c.body.linear_velocity.length() < 0.2 and c.body.angular_velocity.length() < 0.2:
			c.moved = c.body.global_transform  # where it came to rest: it stays there
			c.moved_set = true
			_displaced[c] = true
			c.body.refreeze()


## The free and used body counts for diagnostics.
func body_pool_line() -> String:
	var used: int = 0
	for body in _bodies:
		if body.agent != null:
			used += 1
	return "free %d, used %d" % [_bodies.size() - used, used]


func _attach(c: Parked) -> void:
	for b in _bodies:
		if b.agent == null and b.reusable():
			var a := TrafficAgent.new()
			a.vehicle_id = c.vehicle_id
			a.color = c.color
			a.transform = c.transform()
			a.retired = true  # not driving anywhere
			a.resting = true
			a.length_m = float(VehicleCatalogue.entry(c.vehicle_id)["dims"]["length_m"])
			c.agent = a
			c.body = b
			b.agent = a
			b.set_meta("parked_key", c.key)
			var entry := VehicleCatalogue.entry(c.vehicle_id)
			b.set_box(VehicleMesh.box_size(entry), float(entry.get("mass_kg", 1400.0)))
			b.process_mode = Node.PROCESS_MODE_INHERIT
			b.global_transform = c.transform()
			b.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
			b.refreeze()
			return


func _release(c: Parked) -> void:
	if c.body == null:
		return
	if not c.body.freeze:
		c.moved = c.body.global_transform
		c.moved_set = true
		_displaced[c] = true
	c.body.agent = null
	c.body.refreeze()
	c.body.remove_meta("parked_key")
	c.body.process_mode = Node.PROCESS_MODE_DISABLED
	c.body.global_position = Vector3(0, -1000, 0)
	c.body.mark_released()
	c.body = null
	c.agent = null


## The parked car behind a body, or null.
func car_for(body: Node) -> Parked:
	if body == null or not body.has_meta("parked_key"):
		return null
	return _by_key.get(body.get_meta("parked_key"))


## Turns the parked car behind `body` into a drivable car of its class and colour at its
## spot; its stall stays empty for the session. Returns null when `body` is not a parked car.
func take(body: Node) -> VehicleBody3D:
	var c := car_for(body)
	if c == null:
		return null
	var t := c.take_pose()
	_release(c)  # the parked body leaves before the drivable car takes its place
	var car: VehicleBody3D = TrafficManager.DRIVABLE_CAR_SCENE.instantiate()
	car.set("body_color", c.color)
	car.set("vehicle_id", c.vehicle_id)
	car.set("radio_station", Radio.pick_for_car(hash(c.key)))
	var holder: Node = get_parent() if get_parent() != null else self
	holder.add_child(car)
	car.global_transform = t.translated_local(Vector3(0.0, 0.1, 0.0))
	car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	if car.has_method("set_spawn"):
		car.set_spawn(car.global_transform)
	taken[c.key] = true
	_forget(c)
	render()
	stall_taken.emit(c.key)
	return car


## Where the car in stall `key` stands, or Vector3.INF when the stall holds no car.
func position_of(key: String) -> Vector3:
	var c: Parked = _by_key.get(key)
	if c == null:
		return Vector3.INF
	return c.body.global_position if c.body != null else c.transform().origin


## Host: empties the stall `key` for a guest who takes its car. Returns {"transform", "color",
## "vehicle", "station"}, or {} when the stall holds no car (already taken, or not occupied this hour).
func release_key(key: String) -> Dictionary:
	var c: Parked = _by_key.get(key)
	if c == null:
		return {}
	var out := {"transform": c.take_pose(), "color": c.color, "vehicle": c.vehicle_id, "station": Radio.pick_for_car(hash(c.key))}
	mark_taken(key)
	stall_taken.emit(key)
	return out


## Any peer: the car in stall `key` has been taken; it stays empty for the session.
func mark_taken(key: String) -> void:
	taken[key] = true
	var c: Parked = _by_key.get(key)
	if c != null:
		_release(c)
		_forget(c)
	render()


func _forget(c: Parked) -> void:
	cars.erase(c)
	_by_key.erase(c.key)
	_displaced.erase(c)  # a woken car (beside one just taken) is listed here too: left, it was drawn and solid again under the car that replaced it (#424)
	var cell: Array = _grid.get(_cell_of(c.home()), [])
	cell.erase(c)
