class_name TrafficManager
extends Node3D
## Spawns and drives traffic agents on a LaneGraph around the players.
##
## Agents are plain data (TrafficAgent), each a VehicleCatalogue entry picked at spawn by
## road group and hour. One MultiMesh per vehicle and level of detail draws them (LOD0 near a
## player, LOD1 beyond); a small pool of physics bodies, sized and weighted per vehicle,
## follows the agents nearest the players so the player can collide with them. Each physics step an agent gets a target speed from
## its lane's limit, the car ahead (headway rule), and junction priority (claim
## within stopping distance, first claim goes first, waiting cars give up after
## a while). Agents beyond `distant_rate_m` from every player step every Nth
## frame with a larger delta. With co-op the host runs this and sends transforms.

const CAR_SCENE := preload("res://world/traffic/traffic_car.tscn")
const Signals := preload("res://world/traffic/signal_controller.gd")
const DRIVABLE_CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")
const TAIL_SHADER := preload("res://actors/vehicles/car_tail.gdshader")
const POOL_SHADER := preload("res://world/traffic/headlight_pool.gdshader")
const CONFIG_PATH := "res://world/traffic/traffic_config.json"
const BODY_POOL := 24
const BODY_RADIUS_M := 70.0
const OBSTACLE_VERTICAL_REACH_M := 3.0
const CROSSING_PERSON_MARGIN_M := 0.6
const EMPTY_AGENTS: Array[TrafficAgent] = []
const SHIFT_CLEARANCE_M := 0.05
const HEADLIGHT_NIGHT_MIN := 0.02
const HEADLIGHT_POOL_LIFT_M := 0.06
const HEADLIGHT_LAMP_OFFSET := 0.55


var config: Dictionary = {}
var lanes: LaneGraph
var signals := Signals.new()
var road_graph: RoadGraph
var heads: SignalHeads
## Tail-light material of the traffic MultiMesh; DayNight drives its `night` uniform.
var tail_material: ShaderMaterial
## Headlights at night (update-traffic-headlights): every car near a player lights a patch of
## road ahead (one MultiMesh of soft quads), and the nearest `headlight_lights` cars carry a
## real light. 0 day .. 1 night, set by the scene.
var night: float = 0.0
var pool_material: ShaderMaterial
var headlight_lights: int = 6  # from the preset's `traffic_headlights`
var _pool_mmi: MultiMeshInstance3D
var _beams: Array[SpotLight3D] = []
var max_agents: int = 150
var _road_room: int = 150  # cars the roads near the players have room for
var agents: Array[TrafficAgent] = []
var rng := RandomNumberGenerator.new()
var enabled: bool = true
## Mirror mode (co-op clients): agents come from the host's snapshots; no spawning or stepping.
var mirror: bool = false
## Mirror mode: a client's car hit one of the host's cars here (position, car velocity).
signal mirror_hit(position: Vector3, velocity: Vector3)
## Positions traffic is kept around (the players). Set each frame by the scene.
var anchors: PackedVector3Array = PackedVector3Array()
## Shared frame data supplied by the scene or a test.
var occupancy: WorldOccupancy
var lane_occupancy := LaneOccupancy.new()
var _lane_band_m: float
var _route_reach_m: float
var _route_visit := PackedInt64Array()
var _route_query_id: int
var _pedestrian_reach := PackedVector3Array()
var _pedestrian_reach_count: int
var _pedestrian_reach_open: bool
var _lane_obstacle_kinds: int
var _grid_traffic: bool
var _pullout_lanes: Dictionary[int, bool] = {}
var _agents_by_path: Dictionary = {}
var _junction_occupants: Dictionary = {}
var _meeting_ways: Dictionary[Vector2i, bool] = {}  # pairs of connectors: do they meet (_ways_meet)
var _circle_before: Dictionary = {}  # node on a roundabout -> {lane going round: metres from its start to the node}
var _spawn_timer: float = 0.0
var _frame: int = 0
var _debug_mesh: MeshInstance3D
enum Kind { CAR, BUS }
## Clock hour 0..24 for spawn weights (vans by day, taxis by night). Set by the scene.
var hour: float = 12.0
var weather_speed_factor: float = 1.0  # add-weather: the lane limit scales by the state's factor
## Beyond this distance from every player a vehicle draws at LOD1 (preset `vehicle_lod0_m`).
var lod0_m: float = 80.0
var _meshes: Dictionary = {}  # "vehicle_id:lod" -> MultiMeshInstance3D
var _body_material: StandardMaterial3D
var _stops_by_path: Dictionary = {}  # lane path id -> Array of stop distances (floats), sorted
var _bodies: Array[TrafficCar] = []
var _lane_cells: Dictionary = {}  # Vector2i (64 m cells) -> Array[int] lane path ids
var _paths_by_edge: Dictionary = {}  # edge id -> Array[int] lane path ids (for sidesteps)
const CELL_M := 64.0


func _ready() -> void:
	if config.is_empty():
		load_config()
	rng.seed = 430


## Loads traffic_config.json. Returns false and logs when unreadable.
func load_config(path: String = CONFIG_PATH) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("TrafficManager: cannot read %s" % path)
		return false
	config = parsed
	max_agents = int(config["max_agents"])
	return true


func setup(lane_graph: LaneGraph, graph: RoadGraph = null, junctions: Dictionary = {}) -> void:
	lanes = lane_graph
	road_graph = graph
	if graph != null:
		signals.setup(graph, config)
		if heads == null and not junctions.is_empty():
			heads = SignalHeads.new()
			heads.name = "SignalHeads"
			add_child(heads)
			heads.setup(graph, junctions, signals, config)
	_lane_cells.clear()
	lane_occupancy.setup(lanes)
	_route_visit.resize(lanes.paths.size())
	_lane_band_m = 0.0
	_lane_obstacle_kinds = 0
	_grid_traffic = bool(config.get("grid_traffic", false))
	for kind: String in config["lane_obstacle_kinds"]:
		_lane_obstacle_kinds |= int(WorldOccupancy.Kind[kind])
	var max_length := float(config["car_length_m"])
	for id in VehicleCatalogue.ids():
		var size := VehicleMesh.box_size(VehicleCatalogue.entry(id))
		_lane_band_m = maxf(_lane_band_m, size.x * 0.5)
		max_length = maxf(max_length, size.z)
	_route_reach_m = float(config["lookahead_m"]) + max_length
	_paths_by_edge.clear()
	_stops_by_path.clear()
	for lp in lanes.paths:
		if lp.is_connector or lp.points.is_empty():
			continue
		if not _paths_by_edge.has(lp.edge_id):
			_paths_by_edge[lp.edge_id] = []
		_paths_by_edge[lp.edge_id].append(lp.id)
		var mid := lp.position_at(lp.length * 0.5)
		var key := Vector2i(int(floor(mid.x / CELL_M)), int(floor(mid.z / CELL_M)))
		if not _lane_cells.has(key):
			_lane_cells[key] = []
		_lane_cells[key].append(lp.id)
	_pullout_lanes.clear()
	for ids: Array in _paths_by_edge.values():
		for id: int in ids:
			var forward := lanes.paths[id].direction_at(0.0)
			for other: int in ids:
				if other != id and lanes.paths[other].direction_at(0.0).dot(forward) >= 0.5:
					_pullout_lanes[id] = true
					break
	_find_circles()
	_setup_rendering()
	if graph != null:
		for st in graph.bus_stops:
			for pid in _paths_by_edge.get(st["edge"], []):
				var lp: LaneGraph.LanePath = lanes.paths[pid]
				var c := lp.closest(st["position"])
				if c.y > 6.0:
					continue
				if not _stops_by_path.has(pid):
					_stops_by_path[pid] = []
				(_stops_by_path[pid] as Array).append(c.x)
		for pid in _stops_by_path:
			(_stops_by_path[pid] as Array).sort()



func _setup_rendering() -> void:
	if not _meshes.is_empty():
		return
	var preset: Dictionary = Settings.presets.get(Settings.current_preset_name, {})
	lod0_m = float(preset.get("vehicle_lod0_m", config.get("lod0_m", 80.0)))
	tail_material = ShaderMaterial.new()
	tail_material.shader = TAIL_SHADER
	headlight_lights = int(preset.get("traffic_headlights", 6))
	_setup_headlights()
	_body_material = VehicleMesh.body_material(Color.WHITE)  # white bodies take the instance colour
	var total := 0.0
	for id in VehicleCatalogue.ids():
		total += float((VehicleCatalogue.entry(id).get("spawn", {}) as Dictionary).get("weight", 0.0))
	for id in VehicleCatalogue.ids():
		var entry := VehicleCatalogue.entry(id)
		var share := float((entry.get("spawn", {}) as Dictionary).get("weight", 0.0)) / maxf(total, 0.001)
		for lod in [VehicleMesh.Lod.LOD0, VehicleMesh.Lod.LOD1]:
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_lod%d" % [id, lod]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true  # r = brake 0..1 per car
			var mesh := VehicleMesh.build(entry, lod, true, VehicleCatalogue.livery(id))
			mesh.surface_set_material(0, _body_material)
			mesh.surface_set_material(3, tail_material)
			mm.mesh = mesh
			mm.instance_count = maxi(int(ceil(max_agents * share * 1.5)), 8)  # grows in _render when a class is busier
			mm.visible_instance_count = 0
			mmi.multimesh = mm
			add_child(mmi)
			_meshes["%s:%d" % [id, lod]] = mmi
	for i in range(BODY_POOL):
		var body: TrafficCar = CAR_SCENE.instantiate()
		body.hit.connect(_on_body_hit)
		add_child(body)
		body.process_mode = Node.PROCESS_MODE_DISABLED
		body.global_position = Vector3(0, -1000, 0)
		_bodies.append(body)


func active_count() -> int:
	return agents.size()


## Exponential moving averages of this manager's per-tick costs, in milliseconds.
var profile: Dictionary = {"spawn_ms": 0.0, "step_ms": 0.0, "bodies_ms": 0.0, "render_ms": 0.0}


func _profile_add(key: String, usec: int) -> void:
	profile[key] = float(profile[key]) * 0.97 + float(usec) / 1000.0 * 0.03


## One-line summary of the profile for the benchmark.
func profile_line() -> String:
	return "spawn %.2f step %.2f bodies %.2f render %.2f ms" % [profile["spawn_ms"], profile["step_ms"], profile["bodies_ms"], profile["render_ms"]]


func _physics_process(delta: float) -> void:
	if mirror:
		signals.advance(delta)
		_assign_bodies()
		_render()
		return
	if lanes == null or not enabled or anchors.is_empty():
		return
	_frame += 1
	_spawn_timer -= delta
	signals.advance(delta)
	var t0 := Time.get_ticks_usec()
	if _spawn_timer <= 0.0:
		_spawn_timer = float(config["spawn_interval_s"])
		_despawn_far()
		_road_room = _cars_that_fit()
		for i in range(int(config["spawns_per_interval"])):
			if agents.size() >= mini(max_agents, _road_room):
				break
			_spawn_one()
	var t1 := Time.get_ticks_usec()
	step(delta)
	var t2 := Time.get_ticks_usec()
	_assign_bodies()
	var t3 := Time.get_ticks_usec()
	_render()
	var t4 := Time.get_ticks_usec()
	_profile_add("spawn_ms", t1 - t0)
	_profile_add("step_ms", t2 - t1)
	_profile_add("bodies_ms", t3 - t2)
	_profile_add("render_ms", t4 - t3)


## Advances every agent. Pure of spawning and rendering so tests can drive it directly.
func step(delta: float) -> void:
	_rebuild_lane_index()
	if occupancy != null:
		_rebuild_lane_occupancy()
	var divider := int(config["distant_rate_divider"])
	var distant := float(config["distant_rate_m"])
	for a in agents:
		a.anchor_dist = _distance_to_anchors(a.position())
		# Knocked-loose cars are in the grid for whoever must dodge them. Cars driving their
		# lanes are only added once something reads them (grid_traffic; foot navigation's
		# avoidance): each frame's registration costs about 0.4 ms on the Deck.
		if occupancy != null and (a.hit_timer > 0.0 or (_grid_traffic and a.anchor_dist <= distant)):
			_register_agent(a)
		if a.retired:
			_step_retired(a, delta)
			continue
		var d := a.anchor_dist
		if d > distant:
			if _frame % divider != 0:
				continue
			_step_agent(a, delta * divider)
		else:
			_step_agent(a, delta)


## Hit cars run physics for the hit window, then either rejoin a lane or rest where they are.
func _step_retired(a: TrafficAgent, delta: float) -> void:
	if a.resting:
		return
	a.hit_timer -= delta
	if a.body != null:
		a.transform = a.body.global_transform
	if a.hit_timer > 0.0:
		return
	if a.body != null and not a.body.freeze:
		if a.body.vehicle_near():
			a.body.guarded = true  # never refreeze into a contact: a frozen snap launches whatever it touches
		else:
			a.body.refreeze()
	if not _try_recover(a):
		a.resting = true
		_leave_junction(a)
		_project_onto_lane(a, float(config["parked_block_reach_m"]))


## Puts a hit car back on the nearest lane when it is close and facing along it.
func _try_recover(a: TrafficAgent) -> bool:
	var reach := float(config["recover_reach_m"])
	if not _project_onto_lane(a, reach):
		return false
	var path: LaneGraph.LanePath = lanes.paths[a.path_id]
	var forward := -a.transform.basis.z
	if forward.dot(path.direction_at(a.distance)) < float(config["recover_align_min"]):
		return false
	a.retired = false
	a.resting = false
	a.merge_wait_path_id = -1
	a.lane_shift_left_m = 0.0
	a.speed = 0.0
	a.wait_time = 0.0
	_leave_junction(a)
	a.transform = Transform3D(Basis.looking_at(path.direction_at(a.distance), Vector3.UP), path.position_at(a.distance))
	return true


## Sets path_id and distance to the nearest lane within reach. False when none is that close.
func _project_onto_lane(a: TrafficAgent, reach: float) -> bool:
	var pos := a.position()
	var best_d := reach
	var found := false
	for lp in lanes_near(pos, reach + 120.0):
		var c := lp.closest(pos)
		if c.y < best_d:
			best_d = c.y
			a.path_id = lp.id
			a.planned_paths.clear()
			a.distance = c.x
			found = true
	return found


func _rebuild_lane_index() -> void:
	_agents_by_path.clear()
	for a in agents:
		if a.retired and not a.resting:
			continue  # still tumbling; nobody can plan around it yet
		if not _agents_by_path.has(a.path_id):
			_agents_by_path[a.path_id] = []
		_agents_by_path[a.path_id].append(a)
	for key in _agents_by_path:
		var list: Array = _agents_by_path[key]
		if list.size() > 1:
			list.sort_custom(func(x: TrafficAgent, y: TrafficAgent) -> bool: return x.distance < y.distance)


func _step_agent(a: TrafficAgent, delta: float) -> void:
	var path: LaneGraph.LanePath = lanes.paths[a.path_id]
	var decel := float(config["decel_mps2"])
	var merge_room := INF
	if path.merge_lane_index >= 0:
		var room := maxf(_merge_yield_line(a, path) - a.distance, 0.0)
		var next_step := (a.speed + float(config["accel_mps2"]) * delta) * delta
		var braking_reach := a.speed * a.speed / (2.0 * decel) + next_step
		if a.merge_wait_path_id == path.id or room <= maxf(_lane_change_length(a), braking_reach):
			if _sidestep(a, path, path.merge_lane_index):
				path = lanes.paths[a.path_id]
			else:
				a.merge_wait_path_id = path.id
				merge_room = room
	var limit := float(path.speed_kph) / 3.6 * float(config["speed_fraction"]) * weather_speed_factor
	if path.is_connector and (path.junction_node != "" or path.through_heading == Vector3.ZERO):
		limit = minf(limit, float(config["connector_speed_kph"]) / 3.6)
	var target := limit
	if a.kind == Kind.BUS:
		if a.dwell > 0.0:
			a.dwell -= delta
			target = 0.0
		elif a.next_stop_d < INF:
			var to_stop := a.next_stop_d - a.distance
			if to_stop <= 0.5:
				a.dwell = float(config["bus_dwell_s"])
				a.next_stop_d = _next_stop(a.path_id, a.distance + 1.0)
				target = 0.0
			else:
				target = minf(target, sqrt(2.0 * float(config["decel_mps2"]) * 0.5 * to_stop))
	var min_gap := float(config["min_gap_m"])
	var obstacle_gap := _obstacle_gap(a, path, delta)
	var obstacle_min_gap := _obstacle_standoff(a, path, min_gap) if obstacle_gap < INF else min_gap
	var gap := _gap_ahead(a, path, obstacle_gap)
	var following_gap := obstacle_min_gap if gap == obstacle_gap else min_gap
	var desired := following_gap + a.speed * float(config["time_headway_s"])
	if gap < desired:
		target = minf(target, maxf(0.0, a.speed * (gap - following_gap) / maxf(desired - following_gap, 0.1)))
	# Stuck behind something that is not moving (a parked player): after a while, move to the
	# next lane over when the road has one, like a driver pulling around.
	if merge_room == INF and gap < following_gap + 1.0 and a.speed < 0.3:
		a.blocked_time += delta
		if a.blocked_time >= float(config.get("blocked_sidestep_s", 8.0)) and _sidestep(a, path):
			a.blocked_time = 0.0
			path = lanes.paths[a.path_id]
			obstacle_gap = _obstacle_gap(a, path, delta)
			gap = _gap_ahead(a, path, obstacle_gap)
			obstacle_min_gap = SHIFT_CLEARANCE_M
			following_gap = obstacle_min_gap if gap == obstacle_gap else min_gap
			target = limit if gap >= following_gap else 0.0
	else:
		a.blocked_time = 0.0
	var clearance := maxf(obstacle_gap - obstacle_min_gap, 0.0)
	var travel_limit := minf(merge_room, clearance)
	target = minf(target, sqrt(2.0 * decel * travel_limit))
	var remaining := path.length - a.distance
	var stop_dist := a.speed * a.speed / (2.0 * decel) + 3.0
	var held_at_line := false
	if not path.is_connector and remaining < stop_dist and not path.next.is_empty():
		var next_id := a.planned_paths[1] if a.planned_paths.size() > 1 and a.planned_paths[0] == path.id else path.next[0]
		var nxt: LaneGraph.LanePath = lanes.paths[next_id]
		var entering := _enters_roundabout(nxt.junction_node, path)
		if entering and a.occupies_junction == nxt.junction_node and remaining > a.speed * a.speed / (2.0 * decel):
			_leave_junction(a)  # still able to stop: look again for cars coming round
		if nxt.junction_node != "" and a.occupies_junction != nxt.junction_node:
			var control := _control_for(nxt.junction_node, path.edge_id)
			if control == "signals":
				var l: int = signals.light(nxt.junction_node, path.edge_id)
				# Amber: stop if we can do so comfortably, else carry on through.
				var can_stop := remaining > a.speed * 1.0
				if l == Signals.Light.RED or (l == Signals.Light.AMBER and can_stop):
					target = 0.0
					held_at_line = true
				else:
					_claim_junction(a, nxt.junction_node)
			elif control == "stop" and not a.stopped_at_sign:
				target = 0.0
				held_at_line = true
				if a.speed < 0.2:
					a.wait_time += delta
					if a.wait_time >= float(config["stop_sign_hold_s"]):
						a.stopped_at_sign = true
						a.wait_time = 0.0
			elif _junction_busy(nxt.junction_node, a):
				a.wait_time += delta
				if entering or a.wait_time < float(config["yield_wait_max_s"]):
					target = 0.0
				else:
					_claim_junction(a, nxt.junction_node)
			else:
				_claim_junction(a, nxt.junction_node)
	if target > a.speed:
		a.speed = minf(a.speed + float(config["accel_mps2"]) * delta, target)
		a.braking = false
	else:
		a.braking = a.speed - target > 0.5 or held_at_line
		a.speed = maxf(a.speed - decel * delta, target)
	var previous_distance := a.distance
	var advance := a.speed * delta
	if advance >= travel_limit:
		# A coarse tick may reach either the taper or a player inside braking distance.
		advance = travel_limit
		a.speed = 0.0
		a.braking = true
	a.distance += advance
	if held_at_line and a.distance > path.length - 0.5:
		a.distance = path.length - 0.5  # the stop line: never roll into the junction on red
		a.speed = 0.0
	var travel := maxf(a.distance - previous_distance, 0.0)
	var was_on := a.path_id
	while merge_room == INF and a.distance >= path.length:
		var overshoot := a.distance - path.length
		_advance_lane_change(a, maxf(travel - overshoot, 0.0))
		travel = minf(travel, overshoot)
		var next_id := _next_on_route(a, path, 0)
		if next_id < 0:
			a.distance = path.length
			a.speed = 0.0
			travel = 0.0
			break
		a.distance = overshoot
		a.planned_paths.remove_at(0)
		if path.is_connector:
			_leave_junction(a)
		var next_path: LaneGraph.LanePath = lanes.paths[next_id]
		if path.through_heading != Vector3.ZERO:
			var offset := path.points[-1] - next_path.points[0]
			if offset.length_squared() > 0.0001:
				_start_lane_change(a, offset + _lane_change_offset(a))
		path = next_path
		a.path_id = next_id
		a.merge_wait_path_id = -1
		a.next_stop_d = _next_stop(next_id, 0.0) if a.kind == Kind.BUS else INF
		if path.junction_node != "":
			_claim_junction(a, path.junction_node)
			a.wait_time = 0.0
			a.stopped_at_sign = false
		if path.merge_lane_index >= 0:
			var yield_line := _merge_yield_line(a, path)
			if a.distance >= yield_line:
				# A tick can enter a short dropping lane before its first merge check.
				travel = maxf(travel - (a.distance - yield_line), 0.0)
				a.distance = yield_line
				a.merge_wait_path_id = path.id
				a.speed = 0.0
				a.braking = true
				break
	if a.path_id != was_on:
		_move_in_lane_index(a, was_on)  # cars stepped after this one look for it where it now is
	_advance_lane_change(a, travel)
	_place_agent(a, path)


## Keep the front of the vehicle before the taper until the continuing lane is clear.
func _merge_yield_line(a: TrafficAgent, path: LaneGraph.LanePath) -> float:
	return maxf(path.merge_taper_start - a.length_m * 0.5, 0.0)


## Blends the residual lane offset over the greater of two vehicle lengths and three seconds' travel.
func _lane_change_length(a: TrafficAgent) -> float:
	return maxf(a.length_m * float(config["lane_change_lengths"]), a.speed * float(config["lane_change_s"]))


func _start_lane_change(a: TrafficAgent, offset: Vector3) -> void:
	a.lane_shift = offset
	a.lane_shift_m = _lane_change_length(a)
	a.lane_shift_left_m = a.lane_shift_m


func _advance_lane_change(a: TrafficAgent, distance: float) -> void:
	a.lane_shift_left_m = maxf(a.lane_shift_left_m - distance, 0.0)


func _lane_change_offset(a: TrafficAgent) -> Vector3:
	return _blend_offset(a.lane_shift, a.lane_shift_m, a.lane_shift_left_m)


static func _blend_offset(shift: Vector3, length: float, remaining: float) -> Vector3:
	return shift * smoothstep(0.0, length, remaining) if remaining > 0.0 else Vector3.ZERO


func _place_agent(a: TrafficAgent, path: LaneGraph.LanePath) -> void:
	var dir := path.direction_at(a.distance)
	if a.lane_shift_left_m > 0.0:
		# The derivative of smoothstep is 6t(1-t). Project it across the current lane.
		var t := a.lane_shift_left_m / a.lane_shift_m
		var lateral_speed := -a.lane_shift.dot(dir.cross(Vector3.UP)) * 6.0 * t * (1.0 - t) * a.speed / a.lane_shift_m
		var limit := deg_to_rad(float(config["lane_change_yaw_deg"]))
		var yaw := clampf(atan2(lateral_speed, a.speed), -limit, limit) if a.speed > 0.0 else 0.0
		dir = dir.rotated(Vector3.UP, -yaw)
	a.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), path.position_at(a.distance) + _lane_change_offset(a))


## Leave room to steer out, including when a parked player stops a car mid-blend.
func _obstacle_standoff(a: TrafficAgent, path: LaneGraph.LanePath, min_gap: float) -> float:
	if not _pullout_lanes.has(path.id):
		return min_gap
	return min_gap + a.length_m * (1.0 if a.lane_shift_left_m > 0.0 else 0.5)


## Moves to a clear adjacent lane, or to the continuing neighbour when the current lane drops.
func _sidestep(a: TrafficAgent, path: LaneGraph.LanePath, merge_lane: int = -1) -> bool:
	if path.is_connector:
		return false
	var allowed := _allowed_for(a)
	for pid in _paths_by_edge.get(path.edge_id, []):
		var other: LaneGraph.LanePath = lanes.paths[pid]
		if other.id == path.id or not allowed.call(other):
			continue
		if merge_lane >= 0 and other.lane_index != merge_lane:
			continue
		if merge_lane < 0 and (absi(other.lane_index - path.lane_index) != 1 or other.merge_lane_index >= 0):
			continue
		if other.direction_at(0.0).dot(path.direction_at(0.0)) < 0.5:
			continue  # the opposite carriageway
		var from_pos := path.position_at(a.distance) + _lane_change_offset(a)
		var d := other.closest(from_pos).x
		var clear := true
		for o: TrafficAgent in _agents_by_path.get(other.id, EMPTY_AGENTS):
			var gap := absf(o.distance - d) - (a.length_m + o.length_m) * 0.5
			var following_speed := a.speed if o.distance >= d else o.speed
			if gap < float(config["min_gap_m"]) + following_speed * float(config["time_headway_s"]):
				clear = false
				break
		if not clear:
			continue
		var reach := a.length_m + float(config["min_gap_m"])
		if _sidestep_gap(a, other, d, reach) < INF:
			continue
		var offset := from_pos - other.position_at(d)
		var blend_length := _lane_change_length(a)
		if _sidestep_gap(a, other, d, blend_length, offset, blend_length) < INF:
			continue
		a.path_id = other.id
		a.planned_paths.clear()
		a.merge_wait_path_id = -1
		a.distance = d
		_move_in_lane_index(a, path.id)
		if a.kind == Kind.BUS:
			a.next_stop_d = _next_stop(other.id, d)
		_start_lane_change(a, offset)
		_place_agent(a, other)
		return true
	return false


## Moves a car that changed lanes to its new lane's list, which stays in order along the lane.
func _move_in_lane_index(a: TrafficAgent, from_path: int) -> void:
	if _agents_by_path.has(from_path):
		_agents_by_path[from_path].erase(a)
	if not _agents_by_path.has(a.path_id):
		_agents_by_path[a.path_id] = []
	var there: Array = _agents_by_path[a.path_id]
	there.append(a)
	there.sort_custom(func(x: TrafficAgent, y: TrafficAgent) -> bool: return x.distance < y.distance)


## Control for a car on `edge_id` reaching `node_id`: per approach, not just per junction.
func _control_for(node_id: String, edge_id: String) -> String:
	if road_graph == null or not road_graph.nodes.has(node_id) or not road_graph.edges.has(edge_id):
		return "none"
	return road_graph.approach_control(road_graph.edges[edge_id], node_id)


func _claim_junction(a: TrafficAgent, node: String) -> void:
	if a.occupies_junction == node:
		return
	_leave_junction(a)
	a.occupies_junction = node
	a.approach_rank = road_rank(lanes.paths[a.path_id].road_class) if a.path_id >= 0 else 0
	if not _junction_occupants.has(node):
		_junction_occupants[node] = []
	_junction_occupants[node].append(a)


func _leave_junction(a: TrafficAgent) -> void:
	if a.occupies_junction != "":
		var list: Array = _junction_occupants.get(a.occupies_junction, [])
		list.erase(a)
		a.occupies_junction = ""


## True when another car holds `node` and `me` should wait for it. At a junction with no
## signal or stop sign the bigger road has priority: a car never waits for one coming from a
## smaller road (a motorway doesn't yield to its own on-ramp, #106). Equal roads: first come.
## On a roundabout the cars going round have priority (_roundabout_busy).
func _junction_busy(node: String, me: TrafficAgent) -> bool:
	if _circle_before.has(node) and me.path_id >= 0:
		return _roundabout_busy(node, me)
	var mine := road_rank(lanes.paths[me.path_id].road_class) if me.path_id >= 0 else 0
	for o in _junction_occupants.get(node, []):
		if o != me and not o.retired and o.approach_rank >= mine:
			return true
	return false


## A car going round a roundabout waits only for cars already in the crossing whose way meets its
## own: one driving in ahead of it, or one leaving across its lane from the inner lane. A car coming
## in waits for any car inside the crossing, and for any going round that would reach it within
## `roundabout_gap_s`.
func _roundabout_busy(node: String, me: TrafficAgent) -> bool:
	var going_round := road_graph.roundabout_edges().has(lanes.paths[me.path_id].edge_id)
	for o: TrafficAgent in _junction_occupants.get(node, []):
		if o == me or o.retired or o.path_id < 0:
			continue
		if going_round:
			if lanes.paths[o.path_id].is_connector and _ways_meet(_next_connector(me), o.path_id):
				return true
		elif lanes.paths[o.path_id].is_connector or not _on_roundabout(o):
			return true
	if going_round:
		return false
	var gap := float(config["roundabout_gap_s"])
	for path_id: int in _circle_before[node]:
		var to_node: float = _circle_before[node][path_id]
		for o: TrafficAgent in _agents_by_path.get(path_id, EMPTY_AGENTS):
			if o.retired:
				continue
			var away := to_node - o.distance - o.length_m * 0.5
			if away <= maxf(o.speed * gap, me.length_m):
				return true
	return false


## The way through the coming junction a car has planned, as the junction check in _step_agent reads it.
func _next_connector(a: TrafficAgent) -> int:
	if a.planned_paths.size() > 1 and a.planned_paths[0] == a.path_id:
		return a.planned_paths[1]
	var next := lanes.paths[a.path_id].next
	return next[0] if not next.is_empty() else -1


## True when two ways through a junction end in the same lane or pass within a car's width of each
## other. Two that leave the same lane do not count: one car follows the other there.
func _ways_meet(mine: int, other: int) -> bool:
	if mine < 0 or mine == other:
		return false
	var key := Vector2i(mini(mine, other), maxi(mine, other))
	if not _meeting_ways.has(key):
		_meeting_ways[key] = _find_meeting(lanes.paths[mine], lanes.paths[other])
	return _meeting_ways[key]


const SAME_LANE_M := 0.5


func _find_meeting(a: LaneGraph.LanePath, b: LaneGraph.LanePath) -> bool:
	if a.points[0].distance_to(b.points[0]) < SAME_LANE_M:
		return false
	if not a.next.is_empty() and not b.next.is_empty() and a.next[0] == b.next[0]:
		return true
	var clear := float(config["roundabout_clear_m"])
	for i in range(ceili(a.length) + 1):
		var at := a.position_at(minf(i, a.length))
		if b.position_at(b.closest(at).x).distance_to(at) < clear:
			return true
	return false


func _on_roundabout(a: TrafficAgent) -> bool:
	return road_graph.roundabout_edges().has(lanes.paths[a.path_id].edge_id)


## True for a road that leads into the roundabout at `node`: its cars never lose patience and
## push in, they wait for a gap.
func _enters_roundabout(node: String, path: LaneGraph.LanePath) -> bool:
	return _circle_before.has(node) and not road_graph.roundabout_edges().has(path.edge_id)


## For every node on a roundabout, the lanes that lead round to it and how far their starts are
## from it, back to `roundabout_look_m`.
func _find_circles() -> void:
	_circle_before.clear()
	_meeting_ways.clear()
	if road_graph == null:
		return
	var circle := road_graph.roundabout_edges()
	if circle.is_empty():
		return
	var before := {}  # path id -> paths leading into it, on roundabouts only
	var ends := {}  # node -> lanes going round that end there
	for lp in lanes.paths:
		if lp.is_connector or not circle.has(lp.edge_id):
			continue
		var node: String = road_graph.edges[lp.edge_id].to_node
		if not ends.has(node):
			ends[node] = []
		ends[node].append(lp.id)
		for nid in lp.next:
			var connector: LaneGraph.LanePath = lanes.paths[nid]
			for after in connector.next:
				if circle.has(lanes.paths[after].edge_id):
					before.get_or_add(after, []).append(nid)
					before.get_or_add(nid, []).append(lp.id)
	var look := float(config["roundabout_look_m"])
	for node: String in ends:
		var found := {}
		var todo: Array = []
		for path_id: int in ends[node]:
			todo.append([path_id, 0.0])
		while not todo.is_empty():
			var at: Array = todo.pop_back()
			var start: float = float(at[1]) + lanes.paths[at[0]].length
			if found.has(at[0]) and float(found[at[0]]) <= start:
				continue
			found[at[0]] = start
			if start < look:
				for prev: int in before.get(at[0], []):
					todo.append([prev, start])
		_circle_before[node] = found


## Priority of a road class at an uncontrolled junction: motorway highest, then trunk,
## primary, secondary, tertiary, local streets, every kind of ramp (they join or leave the
## road they serve), and service roads and parking aisles last.
static func road_rank(road_class: String) -> int:
	if road_class.ends_with("_link"):
		return 2
	match road_class:
		"motorway":
			return 8
		"trunk":
			return 7
		"primary":
			return 6
		"secondary":
			return 5
		"tertiary":
			return 4
		"unclassified", "residential", "living_street":
			return 3
	return 1


func _gap_ahead(a: TrafficAgent, path: LaneGraph.LanePath, obstacle_gap: float = INF) -> float:
	var best := obstacle_gap
	for o in _agents_by_path.get(a.path_id, EMPTY_AGENTS):
		if o != a and o.distance > a.distance:
			best = minf(best, o.distance - a.distance - (o.length_m + a.length_m) * 0.5)
			break
	if not path.next.is_empty():
		var remaining := path.length - a.distance
		if remaining < float(config["lookahead_m"]):
			for nid in path.next:
				for o in _agents_by_path.get(nid, EMPTY_AGENTS):
					best = minf(best, remaining + o.distance - (o.length_m + a.length_m) * 0.5)
					break
				var connector: LaneGraph.LanePath = lanes.paths[nid]
				if connector.is_connector and connector.straightness >= LaneGraph.THROUGH_COS:
					for o in _agents_by_path.get(connector.next[0], EMPTY_AGENTS):
						best = minf(best, remaining + connector.length + o.distance - (o.length_m + a.length_m) * 0.5)
						break
	return best


## Cars keep out of bus lanes; buses go anywhere a bus may (bus lanes, the bigger roads).
func _allowed_for(a: TrafficAgent) -> Callable:
	if a.kind == Kind.BUS:
		var classes: Array = config.get("bus_classes", [])
		return func(lp: LaneGraph.LanePath) -> bool: return not lp.tunnel and not lp.parking_only and (lp.is_connector or lp.bus_only or classes.has(lp.road_class))
	return func(lp: LaneGraph.LanePath) -> bool: return not lp.bus_only and not lp.tunnel and not lp.parking_only


func _preferred_for(a: TrafficAgent) -> Callable:
	if a.kind == Kind.BUS:
		return func(lp: LaneGraph.LanePath) -> bool: return lp.bus_only
	return Callable()


## Distance along `path_id` of the first bus stop at or past `from_d`, else INF.
func _next_stop(path_id: int, from_d: float) -> float:
	for d: float in _stops_by_path.get(path_id, []):
		if d >= from_d:
			return d
	return INF


## Reuses the route inspected by obstacle lookahead when the car reaches the seam.
func _next_on_route(a: TrafficAgent, path: LaneGraph.LanePath, index: int) -> int:
	if index == 0 and (a.planned_paths.is_empty() or a.planned_paths[0] != path.id):
		a.planned_paths.resize(1)
		a.planned_paths[0] = path.id
	if index + 1 < a.planned_paths.size():
		return a.planned_paths[index + 1]
	var next_id := lanes.choose_next(path, rng, _allowed_for(a), _preferred_for(a))
	if next_id >= 0:
		a.planned_paths.append(next_id)
	return next_id


func _register_agent(a: TrafficAgent) -> void:
	var kind := WorldOccupancy.Kind.TRAFFIC_LOOSE if a.retired and a.hit_timer > 0.0 else WorldOccupancy.Kind.TRAFFIC
	if kind == WorldOccupancy.Kind.TRAFFIC_LOOSE and is_instance_valid(a.body):
		occupancy.add_body(a.body, kind)
		return
	var footprint := occupancy.acquire()
	footprint.kind = kind
	footprint.source = a
	footprint.centre = a.position()
	footprint.right = Vector2(a.transform.basis.x.x, a.transform.basis.x.z).normalized()
	footprint.forward = Vector2(-footprint.right.y, footprint.right.x)
	footprint.half_size = Vector2(a.width_m, a.length_m) * 0.5
	footprint.height = Vector2(footprint.centre.y, footprint.centre.y + a.height_m)
	footprint.velocity = -a.transform.basis.z * a.speed
	occupancy.add(footprint)


func _rebuild_lane_occupancy() -> void:
	lane_occupancy.rebuild(occupancy, _lane_obstacle_kinds, _lane_band_m,
		OBSTACLE_VERTICAL_REACH_M, CROSSING_PERSON_MARGIN_M, _route_reach_m)


func _sidestep_gap(a: TrafficAgent, path: LaneGraph.LanePath, distance: float, reach: float,
		offset: Vector3 = Vector3.ZERO, blend: float = 0.0) -> float:
	var start := Time.get_ticks_usec() if lane_occupancy.measure_cost else 0
	lane_occupancy.route_queries += 1
	lane_occupancy.find_nearby(path.position_at(distance) + offset, reach + a.length_m)
	var gap := lane_occupancy.gap(a, path, -distance, reach, offset, blend, blend)
	if lane_occupancy.measure_cost:
		lane_occupancy.query_usec += Time.get_ticks_usec() - start
	return gap


## Distance along the chosen route to first contact with a player or crossing pedestrian.
func _obstacle_gap(a: TrafficAgent, path: LaneGraph.LanePath, delta: float = 0.0) -> float:
	if occupancy == null:
		return INF
	lane_occupancy.route_queries += 1
	var start := Time.get_ticks_usec() if lane_occupancy.measure_cost else 0
	var gap := _route_obstacle_gap(a, path, delta)
	if lane_occupancy.measure_cost:
		lane_occupancy.query_usec += Time.get_ticks_usec() - start
	return gap


func _stopping_reach(a: TrafficAgent, path: LaneGraph.LanePath, delta: float) -> float:
	var braking := a.speed * a.speed / (2.0 * float(config["decel_mps2"]))
	var stopping_reach := braking + a.speed * delta + float(config["min_gap_m"])
	var lookahead := float(config["lookahead_m"])
	if stopping_reach + a.length_m > lookahead and _pullout_lanes.has(path.id):
		stopping_reach += a.length_m * (1.0 if a.lane_shift_left_m > 0.0 else 0.5)
	return maxf(lookahead, stopping_reach)


## Whether non-crossing pedestrians are enabled as traffic obstacles.
func includes_roadside_pedestrians() -> bool:
	return _lane_obstacle_kinds & WorldOccupancy.Kind.PEDESTRIAN != 0


## Snapshots each car's planar route reach once for pedestrian registration.
func prepare_pedestrian_reach(delta: float) -> void:
	_pedestrian_reach_count = 0
	# The traffic tick may spawn a car after the scene's occupancy snapshot.
	_pedestrian_reach_open = enabled and not anchors.is_empty() and _spawn_timer <= delta
	if _pedestrian_reach_open:
		return
	if _pedestrian_reach.size() < agents.size():
		_pedestrian_reach.resize(agents.size())
	var step := delta * int(config["distant_rate_divider"])
	var min_gap := float(config["min_gap_m"])
	var lookahead := float(config["lookahead_m"])
	var braking_factor := 1.0 / (2.0 * float(config["decel_mps2"]))
	var sidestep_wait := float(config["blocked_sidestep_s"])
	for a in agents:
		if a.retired:
			continue
		var origin := a.position()
		var path := lanes.paths[a.path_id]
		# Bound both the ordinary stop and the extra room allowed on pullout lanes.
		var reach := maxf(lookahead, a.speed * a.speed * braking_factor + a.speed * step + min_gap + a.length_m)
		# A sidestep can query from the adjoining lane's centre. Allow for the road's
		# full width and the current offset when a merge or blocked-car check is possible.
		if path.merge_lane_index >= 0 or a.blocked_time + step >= sidestep_wait:
			var from := path.position_at(a.distance) + _lane_change_offset(a)
			for id: int in _paths_by_edge.get(path.edge_id, []):
				var other := lanes.paths[id]
				if other == path or absi(other.lane_index - path.lane_index) > 1 and other.lane_index != path.merge_lane_index:
					continue
				var to := other.position_at(other.closest(from).x)
				var offset := Vector2(to.x - origin.x, to.z - origin.z).length()
				var sidestep_reach := maxf(a.length_m + min_gap, _lane_change_length(a))
				reach = maxf(reach, offset + sidestep_reach)
		_pedestrian_reach[_pedestrian_reach_count] = Vector3(origin.x, reach + a.length_m, origin.z)
		_pedestrian_reach_count += 1


## Tests an obstacle's planar radius against the snapshot's route lookaheads.
func pedestrian_in_reach(position: Vector3, margin: float) -> bool:
	if _pedestrian_reach_open:
		return true
	var point := Vector2(position.x, position.z)
	for i in range(_pedestrian_reach_count):
		var car := _pedestrian_reach[i]
		var bound := car.y + margin
		if point.distance_squared_to(Vector2(car.x, car.z)) <= bound * bound:
			return true
	return false


func _route_obstacle_gap(a: TrafficAgent, path: LaneGraph.LanePath, delta: float) -> float:
	var reach := _stopping_reach(a, path, delta)
	lane_occupancy.find_nearby(a.position(), reach + a.length_m)
	if lane_occupancy.nearby_count == 0:
		return INF
	var station := -a.distance
	var index := 0
	_route_query_id += 1
	var shift := a.lane_shift
	var shift_length := a.lane_shift_m
	var shift_end := a.lane_shift_left_m
	while station <= reach:
		var gap := lane_occupancy.gap(a, path, station, reach, shift, shift_length, shift_end)
		if gap < INF:
			return gap
		station += path.length
		if station > reach or _route_visit[path.id] == _route_query_id:
			break
		_route_visit[path.id] = _route_query_id
		var next_id := _next_on_route(a, path, index)
		if next_id < 0:
			break
		var next_path: LaneGraph.LanePath = lanes.paths[next_id]
		if path.through_heading != Vector3.ZERO:
			var offset := path.points[-1] - next_path.points[0]
			if offset.length_squared() > 0.0001:
				shift = offset + _blend_offset(shift, shift_length, shift_end - station)
				shift_length = _lane_change_length(a)
				shift_end = station + shift_length
		path = next_path
		index += 1
	return INF


func _distance_to_anchors(p: Vector3) -> float:
	var best := INF
	for anchor in anchors:
		best = minf(best, Vector2(p.x - anchor.x, p.z - anchor.z).length())
	return best


func _despawn_far() -> void:
	var far := float(config["despawn_radius_m"])
	for i in range(agents.size() - 1, -1, -1):
		var a := agents[i]
		if _distance_to_anchors(a.position()) > far:
			_leave_junction(a)
			_release_body(a)
			agents.remove_at(i)


## Removes every agent, handing their bodies back to the pool and leaving junctions free (co-op
## clients switching to the host's traffic).
func clear_agents() -> void:
	for a in agents:
		_leave_junction(a)
		_release_body(a)
	agents.clear()


## How many cars the roads near the players have room for: a city's hold the cap many times over,
## a country road and a paddock would be one long queue (add-race-tracks).
func _cars_that_fit() -> int:
	var per_agent := float(config.get("min_lane_m_per_agent", 0.0))
	if per_agent <= 0.0:
		return max_agents
	var weights: Dictionary = config["class_weights"]  # a busy class has room for more
	var enough := per_agent * max_agents
	var metres := 0.0
	var counted := {}
	for anchor in anchors:
		for lp in lanes_near(anchor, float(config["spawn_radius_m"])):
			if lp.tunnel or lp.parking_only or lp.is_connector or counted.has(lp.id):
				continue
			counted[lp.id] = true
			metres += lp.length * float(weights.get(lp.road_class, 0.5))
			if metres >= enough:
				return max_agents
	return int(metres / per_agent)


## Lane paths within radius of a position, via the cell index.
func lanes_near(position: Vector3, radius: float) -> Array[LaneGraph.LanePath]:
	var out: Array[LaneGraph.LanePath] = []
	var cells := int(ceil(radius / CELL_M))
	var cx := int(floor(position.x / CELL_M))
	var cz := int(floor(position.z / CELL_M))
	for dx in range(-cells, cells + 1):
		for dz in range(-cells, cells + 1):
			for pid in _lane_cells.get(Vector2i(cx + dx, cz + dz), []):
				var lp: LaneGraph.LanePath = lanes.paths[pid]
				var mid := lp.position_at(lp.length * 0.5)
				if Vector2(mid.x - position.x, mid.z - position.z).length() <= radius:
					out.append(lp)
	return out


func _spawn_one() -> void:
	var anchor := anchors[rng.randi_range(0, anchors.size() - 1)]
	var candidates := lanes_near(anchor, float(config["spawn_radius_m"]))
	if candidates.is_empty():
		return
	var pool: Array[LaneGraph.LanePath] = []
	for lp in candidates:
		# Underground roads are not drawn (nothing should appear from inside them); parking
		# aisles and driveways are the player's, never traffic's.
		if not lp.tunnel and not lp.parking_only:
			pool.append(lp)
	if pool.is_empty():
		return
	var weights: Dictionary = config["class_weights"]
	var total := 0.0
	for lp in pool:
		total += float(weights.get(lp.road_class, 0.5))
	var r := rng.randf() * total
	var chosen: LaneGraph.LanePath = pool[pool.size() - 1]
	for lp in pool:
		r -= float(weights.get(lp.road_class, 0.5))
		if r <= 0.0:
			chosen = lp
			break
	# The vehicle: weighted for this road and hour. Bus lanes take only buses; buses keep to
	# the roads they run on.
	var bus_classes: Array = config.get("bus_classes", [])
	var vehicle_id := "bus" if chosen.bus_only else VehicleCatalogue.pick_for_spawn(chosen.road_class, hour, rng, not bus_classes.has(chosen.road_class))
	var entry := VehicleCatalogue.entry(vehicle_id)
	if chosen.bus_only and entry.get("body_class") != "bus":
		return  # a pack replaced the bus with something else: nothing to put in the bus lane
	var d := rng.randf() * chosen.length
	var pos := chosen.position_at(d)
	if _distance_to_anchors(pos) < float(config["min_spawn_distance_m"]):
		return
	var length := float((entry.get("dims", {}) as Dictionary).get("length_m", config["car_length_m"]))
	if not _lane_gap_clear(chosen.id, d, length):
		return
	var a := TrafficAgent.new()
	a.vehicle_id = str(entry.get("id", vehicle_id))
	a.kind = Kind.BUS if entry.get("body_class") == "bus" else Kind.CAR
	a.length_m = length
	var size := VehicleMesh.box_size(entry)
	a.width_m = size.x
	a.height_m = size.y
	a.color = VehicleCatalogue.pick_color(a.vehicle_id, rng)
	a.path_id = chosen.id
	a.next_stop_d = _next_stop(chosen.id, d) if a.kind == Kind.BUS else INF
	a.distance = d
	a.speed = float(chosen.speed_kph) / 3.6 * 0.5
	a.transform = Transform3D(Basis.looking_at(chosen.direction_at(d), Vector3.UP), pos)
	agents.append(a)


func _lane_gap_clear(path_id: int, d: float, length: float = -1.0) -> bool:
	var need := (float(config["car_length_m"]) if length < 0.0 else length) + float(config["min_gap_m"])
	for a in agents:
		if a.path_id == path_id and absf(a.distance - d) < need * 2.0:
			return false
	return true


## Gives physics bodies to the agents nearest the anchors, takes them from the rest.
func _assign_bodies() -> void:
	if _bodies.is_empty():
		return
	var near: Array[TrafficAgent] = []
	for a in agents:
		if a.retired and a.body != null:
			if a.resting and a.anchor_dist > BODY_RADIUS_M:
				_release_body(a)  # at rest and nobody near: the pool gets it back
			continue  # otherwise a hit car keeps its body
		if a.anchor_dist <= BODY_RADIUS_M:
			near.append(a)
	near.sort_custom(func(x: TrafficAgent, y: TrafficAgent) -> bool: return x.anchor_dist < y.anchor_dist)
	var wanted := {}
	for i in range(mini(near.size(), BODY_POOL)):
		wanted[near[i]] = true
	for a in agents:
		if a.body != null and not wanted.has(a) and not a.retired:
			_release_body(a)
	for a in wanted:
		if a.body == null:
			var body := _free_body()
			if body == null:
				break
			a.body = body
			body.agent = a
			var entry := VehicleCatalogue.entry(a.vehicle_id)
			body.set_box(VehicleMesh.box_size(entry), float(entry.get("mass_kg", 1400.0)))
			body.process_mode = Node.PROCESS_MODE_INHERIT
			body.freeze = true
	var delta := get_physics_process_delta_time()
	var cap := float(config.get("separation_cap_mps", 25.0))
	for a in agents:
		if a.body == null or a.retired:
			continue
		if not mirror and a.body.vehicle_near():
			a.body.follow(a.transform, delta, a.speed + 3.0, maxf(cap, a.speed + 5.0))  # dynamic before any contact
		else:
			if a.body.guarded:
				a.body.refreeze()
			a.body.global_transform = a.transform
			a.body.reset_physics_interpolation()  # placed, not moved: no slide from the old spot


func _free_body() -> TrafficCar:
	for b in _bodies:
		if b.agent == null and b.reusable():
			return b
	return null


func _release_body(a: TrafficAgent) -> void:
	if a.body == null:
		return
	a.body.agent = null
	a.body.refreeze()
	a.body.process_mode = Node.PROCESS_MODE_DISABLED
	a.body.global_position = Vector3(0, -1000, 0)
	a.body.mark_released()
	a.body = null


## Values per agent in a snapshot: x, y, z, yaw, colour index, kind, vehicle index.
const SNAPSHOT_STRIDE := 7


## Host: packs the agents within `radius` of `around` (see SNAPSHOT_STRIDE). The colour index
## is into the vehicle's own palette; the vehicle index is its VehicleCatalogue position.
func snapshot(around: Vector3, radius: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for a in agents:
		var p := a.position()
		if Vector2(p.x - around.x, p.z - around.z).length() > radius:
			continue
		var fwd := -a.transform.basis.z
		out.append(p.x)
		out.append(p.y)
		out.append(p.z)
		out.append(atan2(fwd.x, fwd.z))
		out.append(float(_color_index(_palette(a.vehicle_id), a.color)))
		out.append(float(a.kind))
		out.append(float(VehicleCatalogue.index_of(a.vehicle_id)))
	return out


## Client: replaces the agents with the host's snapshot (see `snapshot`). An unknown vehicle
## index (a pack the client lacks) falls back to the sedan.
func apply_snapshot(data: PackedFloat32Array) -> void:
	var n := data.size() / SNAPSHOT_STRIDE
	while agents.size() > n:
		_release_body(agents[agents.size() - 1])
		agents.pop_back()
	while agents.size() < n:
		agents.append(TrafficAgent.new())
	for i in range(n):
		var a := agents[i]
		var k := i * SNAPSHOT_STRIDE
		var yaw := data[k + 3]
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		a.transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), Vector3(data[k], data[k + 1], data[k + 2]))
		a.kind = int(data[k + 5])
		a.vehicle_id = VehicleCatalogue.id_at(int(data[k + 6]))
		var entry := VehicleCatalogue.entry(a.vehicle_id)
		var size := VehicleMesh.box_size(entry)
		a.width_m = size.x
		a.height_m = size.y
		a.length_m = float((entry.get("dims", {}) as Dictionary).get("length_m", config["car_length_m"]))
		var palette := _palette(a.vehicle_id)
		var ci := int(data[k + 4])
		if ci >= 0 and ci < palette.size():
			var c: Array = palette[ci]
			a.color = Color(float(c[0]), float(c[1]), float(c[2]))
		a.anchor_dist = _distance_to_anchors(a.transform.origin)


## The colours a vehicle is drawn from (its livery's when the livery overrides them).
static func _palette(vehicle_id: String) -> Array:
	return VehicleCatalogue.livery(vehicle_id).get("colors", VehicleCatalogue.entry(vehicle_id).get("colors", [[1, 1, 1]]))


static func _color_index(colors: Array, color: Color) -> int:
	for i in range(colors.size()):
		var c: Array = colors[i]
		if absf(float(c[0]) - color.r) < 0.01 and absf(float(c[1]) - color.g) < 0.01 and absf(float(c[2]) - color.b) < 0.01:
			return i
	return 0


## Replaces the agent behind `body` with a drivable car of its class and colour at its position.
## Returns null when the body has no agent. The car is added under this manager's parent.
func take_car(body: TrafficCar) -> VehicleBody3D:
	var a := body.agent
	if a == null:
		return null
	var car: VehicleBody3D = DRIVABLE_CAR_SCENE.instantiate()
	car.set("body_color", a.color)
	car.set("vehicle_id", a.vehicle_id)
	car.set("radio_station", Radio.pick_for_car(station_seed(a)))
	var holder: Node = get_parent() if get_parent() != null else self
	holder.add_child(car)
	car.global_transform = a.transform.translated_local(Vector3(0.0, 0.1, 0.0))
	car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	if car.has_method("set_spawn"):
		car.set_spawn(car.global_transform)
	_leave_junction(a)
	_release_body(a)
	agents.erase(a)
	return car


## Host: retires the nearest live agent within `reach` of `position`, giving its body the
## hitter's velocity so it tumbles the way it would have locally. False when none is near.
func hit_near(position: Vector3, velocity: Vector3, reach: float = 4.0) -> bool:
	var best: TrafficAgent = null
	var best_d := reach
	for a in agents:
		if a.retired:
			continue
		var d := a.position().distance_to(position)
		if d < best_d:
			best_d = d
			best = a
	if best == null:
		return false
	best.retired = true
	best.resting = false
	best.hit_timer = float(config["hit_physics_s"])
	_leave_junction(best)
	if best.body != null:
		best.body.wake()  # at rest first: no spin made up by a teleport
		best.body.linear_velocity = velocity * 0.5
	return true


## Seeds a taken car's radio station: its model and where it was taken.
static func station_seed(a: TrafficAgent) -> int:
	return hash("%s %s" % [a.vehicle_id, a.position().snapped(Vector3.ONE)])


## Host: removes the nearest live agent within `reach` of `position` for a guest to take.
## Returns {"transform", "color", "vehicle", "station"} or an empty Dictionary.
func release_near(position: Vector3, reach: float = 4.0) -> Dictionary:
	var best: TrafficAgent = null
	var best_d := reach
	for a in agents:
		if a.retired:
			continue  # crashed: not a car anyone drives away (hit_near skips them too)
		var d := a.position().distance_to(position)
		if d < best_d:
			best_d = d
			best = a
	if best == null:
		return {}
	var out := {"transform": best.transform, "color": best.color, "vehicle": best.vehicle_id, "station": Radio.pick_for_car(station_seed(best))}
	_leave_junction(best)
	_release_body(best)
	agents.erase(best)
	return out


func _on_body_hit(car: TrafficCar) -> void:
	var a := car.agent
	if a == null or a.retired:
		return
	if mirror:
		mirror_hit.emit(a.position(), car.linear_velocity)
		return
	a.retired = true
	a.resting = false
	a.hit_timer = float(config["hit_physics_s"])
	_leave_junction(a)
	# Usually already dynamic (guarded); if not, it carries on at its own speed.
	if car.freeze:
		car.wake()  # at rest first: no spin made up by a teleport
		car.linear_velocity = -a.transform.basis.z * a.speed
	# Nothing involved may leave the contact faster than it came in, or than the cap.
	var cap := float(config.get("separation_cap_mps", 25.0))
	car.speed_cap = maxf(cap, a.speed + 2.0)
	if car.last_hitter != null and car.last_hitter.has_method("limit_speed"):
		car.last_hitter.limit_speed(cap, float(config["hit_physics_s"]))


## The MultiMesh key ("vehicle_id:lod") an agent draws from.
func mesh_key(a: TrafficAgent) -> String:
	var id := a.vehicle_id if _meshes.has("%s:0" % a.vehicle_id) else VehicleCatalogue.FALLBACK_ID
	return "%s:%d" % [id, VehicleMesh.Lod.LOD0 if a.anchor_dist <= lod0_m else VehicleMesh.Lod.LOD1]


func _render() -> void:
	if _meshes.is_empty():
		return
	var groups := {}
	for a in agents:
		var key := mesh_key(a)
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(a)
	for key: String in _meshes:
		var mm: MultiMesh = (_meshes[key] as MultiMeshInstance3D).multimesh
		var list: Array = groups.get(key, [])
		if list.size() > mm.instance_count:
			mm.instance_count = int(list.size() * 1.5)  # reallocates; every instance is written below
		for i in range(list.size()):
			var a: TrafficAgent = list[i]
			mm.set_instance_transform(i, a.transform)
			mm.set_instance_color(i, a.color)
			mm.set_instance_custom_data(i, Color(1.0 if a.braking else 0.0, 0.0, 0.0, 0.0))
		mm.visible_instance_count = list.size()
	_render_headlights()


func _setup_headlights() -> void:
	pool_material = ShaderMaterial.new()
	pool_material.shader = POOL_SHADER
	_pool_mmi = MultiMeshInstance3D.new()
	_pool_mmi.name = "HeadlightPools"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = max_agents
	mm.visible_instance_count = 0
	_pool_mmi.multimesh = mm
	_pool_mmi.material_override = pool_material
	_pool_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pool_mmi)
	for i in range(headlight_lights):
		var l := SpotLight3D.new()
		l.name = "TrafficBeam%d" % i
		l.light_color = Color(1.0, 0.94, 0.82)
		l.spot_range = float(config.get("headlight_range_m", 32.0))
		l.spot_angle = 34.0
		l.spot_attenuation = 1.2
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_beams.append(l)


## Fits a pool ahead of the car along its heading, so the light turns only when the car does.
## The lane (looking ahead onto the next path if needed) gives only the road height at each end,
## which keeps the pool on slopes and ramps.
func _headlight_pool_transform(a: TrafficAgent, length: float, width: float) -> Transform3D:
	var car_basis := a.transform.basis
	var half_car := a.length_m * 0.5
	var near_point := a.position() - car_basis.z * half_car
	var far_point := near_point - car_basis.z * length
	if mirror or a.path_id < 0 or a.path_id >= lanes.paths.size():
		## Traffic snapshots only carry the car pose, so mirrors use that pose for the pool.
		return Transform3D(Basis(car_basis.x * width, Vector3.UP, car_basis.z * length),
				near_point.lerp(far_point, 0.5) + Vector3.UP * HEADLIGHT_POOL_LIFT_M)

	var path := lanes.paths[a.path_id]
	var near_d := a.distance + half_car
	var far_d := near_d + length
	var next_path: LaneGraph.LanePath = null
	if far_d > path.length:
		if a.planned_paths.size() > 1 and a.planned_paths[0] == path.id:
			next_path = lanes.paths[a.planned_paths[1]]
		elif not path.next.is_empty():
			next_path = lanes.paths[path.next[0]]
	var near_lane := next_path.position_at(near_d - path.length) if next_path != null and near_d > path.length else path.position_at(near_d)
	var far_lane := next_path.position_at(far_d - path.length) if next_path != null else path.position_at(far_d)
	near_point.y = near_lane.y
	far_point.y = far_lane.y
	var span := near_point - far_point
	var back := span.normalized()
	var up := back.cross(car_basis.x).normalized()
	if up.y < 0.1:
		up = Vector3.UP
	var right := up.cross(back)
	return Transform3D(Basis(right * width, up, span),
			near_point.lerp(far_point, 0.5) + up * HEADLIGHT_POOL_LIFT_M)


## Counts the light pools near this body using the renderer's range and route checks.
func headlights_near(at: Vector3) -> int:
	if _pool_mmi == null or night < HEADLIGHT_NIGHT_MIN:
		return 0
	var reach := float(config.get("headlight_pool_m", 120.0))
	var length := float(config.get("headlight_pool_length_m", 12.0))
	var width := float(config.get("headlight_pool_width_m", 4.2))
	var count := 0
	for a in agents:
		if not a.retired and Vector2(a.position().x - at.x, a.position().z - at.z).length() <= reach:
			if not _headlight_pool_transform(a, length, width).basis.z.is_zero_approx():
				count += 1
	return count


## Places the light pools and the real beams for this frame (night only).
func _render_headlights() -> void:
	if _pool_mmi == null:
		return
	var mm := _pool_mmi.multimesh
	if night < HEADLIGHT_NIGHT_MIN or anchors.is_empty():
		mm.visible_instance_count = 0
		for l in _beams:
			l.visible = false
		return
	pool_material.set_shader_parameter("night", night)
	var reach := float(config.get("headlight_pool_m", 120.0))
	var length := float(config.get("headlight_pool_length_m", 12.0))
	var width := float(config.get("headlight_pool_width_m", 4.2))
	if agents.size() > mm.instance_count:
		mm.instance_count = agents.size()
	var near: Array = []  # [distance, agent]
	var n := 0
	for a in agents:
		if a.retired:
			continue
		var d := _distance_to_anchors(a.position())
		if d > reach:
			continue
		near.append([d, a])
		var pool := _headlight_pool_transform(a, length, width)
		if pool.basis.z.is_zero_approx():
			continue
		mm.set_instance_transform(n, pool)
		mm.set_instance_custom_data(n, Color(HEADLIGHT_LAMP_OFFSET * a.width_m / width, 0.0, 0.0, 0.0))
		n += 1
	mm.visible_instance_count = n
	near.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	for i in range(_beams.size()):
		var l := _beams[i]
		if i >= near.size():
			l.visible = false
			continue
		var a: TrafficAgent = near[i][1]
		var b := a.transform.basis
		l.visible = true
		l.light_energy = float(config.get("headlight_energy", 1.6)) * night
		l.global_transform = Transform3D(b.rotated(b.x, deg_to_rad(-7.0)), a.position() - b.z * (a.length_m * 0.5) + Vector3.UP * 0.8)


## Draws lane paths (green) and connectors (orange) as lines; toggled by the scene's graph view.
func set_debug_visible(on: bool) -> void:
	if _debug_mesh == null:
		_debug_mesh = MeshInstance3D.new()
		var im := ImmediateMesh.new()
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		for lp in lanes.paths:
			im.surface_set_color(Color(1.0, 0.6, 0.2) if lp.is_connector else Color(0.3, 1.0, 0.4))
			for i in range(lp.points.size() - 1):
				im.surface_add_vertex(lp.points[i] + Vector3.UP * 0.4)
				im.surface_add_vertex(lp.points[i + 1] + Vector3.UP * 0.4)
		im.surface_end()
		_debug_mesh.mesh = im
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		_debug_mesh.material_override = m
		add_child(_debug_mesh)
	_debug_mesh.visible = on
