class_name ScenarioRunner
extends Node
## Plays a Scenario in a running world (add-trailer-scenarios): its steps one after another,
## each a goal the game carries out with its own systems, and its camera track alongside.
## `wait`, `until` and routes with `"wait": true` hold the next step; everything else is instant.
## Steps name the players by part: the one the scenario `plays_as` is the local player, run by
## the game; the other is a stand-in (a co-op replica body) the runner walks and runs itself.
## `world` is the play testbed (or a stand-in in tests): `_player`, `_car`, `_police`, `_radio`,
## `_wanted`, `_day_night`, `_fixed_cam`, `hud_hidden`, `mouse_free`, `scenario_anchors`.

signal finished

const FLY_PITCH := -0.10  # nose a little down in forward flight
const FLY_BANK_PER_TURN := 0.9  # bank (rad) per rad/s of turning
const FLY_BANK_MAX := 0.45
const DRIVE_REACH_M := 9.0  # a drive waypoint counts as passed within this
const STEER_GAIN := 1.6

var world: Node
var scenario: Scenario
var t: float = 0.0
var stills_dir: String = ""
var playing: bool = false
var trace_every_s: float = 0.0  # above 0: log where the camera and actors are this often
var _trace_t: float = 0.0

var _step: int = 0
var _hold_until: float = -1.0  # wait: the time it ends
var _hold_event: String = ""  # until: the event it waits for
var _hold_timeout: float = 0.0  # until: give up waiting then
var _hold_route: String = ""  # a route with wait: its actor
var _exit_until: float = -1.0  # getting out: held until out (the car has to slow first), or this time
var _car_parked: bool = false  # a drive ended with stop: braked, then held, every frame till the next drive
var _exit_door: bool = false  # out through the driver's door (the get-out move), not beside the car
var _events: Dictionary = {}
var _cam: Camera3D
var _heli: FlyableHelicopter
var _routes: Dictionary = {}  # actor -> route state
var _stills: PackedStringArray = PackedStringArray()
var cast: Dictionary = {}  # player1/player2 -> character profile (TrailerCast); empty: a seeded stand-in
var _partner: RemotePlayer
var _partner_at := Vector3.ZERO  # where the stand-in is now (its body shows a little behind)
var _partner_yaw := 0.0
const WALK_MPS := 2.5  # the player's walk (player_config.tres), so the two keep pace
const RUN_MPS := 6.0  # the player's run (player_config.tres), so the two keep pace
const STEP_UP_M := 0.6  # the stand-in steps up at most this much at once
const PLACE_SEARCH_M := 3.0  # `place` finds the ground from this far above the given height
const STUCK_MPS := 0.5  # a scripted run slower than this is stuck...
const STUCK_AFTER_S := 0.6  # ...for this long, so it sidesteps
const DODGE_S := 0.5
const FOOT_REACH_M := 1.2  # a foot goal counts as reached within this
const EXIT_WAIT_S := 4.0  # how long exit_vehicle waits for a rolling car to slow
const PARTNER_PEER := 2  # the stand-in's peer id to the mission runner
var _cam_held := false  # camera_hold: the camera stays where it is
var _cam_frame: Dictionary = {}  # camera_hold with frame: moves in once onto the target, then holds


func setup(w: Node, s: Scenario) -> void:
	world = w
	scenario = s


## Puts the camera where the track starts, so the world streams in there before playing.
func prepare() -> void:
	_cam = Camera3D.new()
	_cam.name = "ScenarioCamera"
	_cam.near = 0.2
	_cam.far = 9000.0
	world.add_child(_cam)
	_cam.make_current()
	world.set("_fixed_cam", _cam)
	world.set("hud_hidden", true)
	world.set("mouse_free", true)  # a render must not grab the cursor
	# Leading `place` steps happen now, so the world streams in where the scene starts.
	var steps := scenario.steps()
	while _step < steps.size() and str((steps[_step] as Dictionary).get("do", "")) == "place":
		_do(steps[_step])
		_step += 1
	CameraTrack.apply(_cam, CameraTrack.sample(scenario.camera(), 0.0, resolve))
	_anchor()
	var police: Node = world.get("_police")
	if police != null and police.has_signal("busted"):
		police.busted.connect(_on_busted)


## The local player was caught: the game takes them to the station, so the scenario stops
## moving them (a route would carry on from there).
func _on_busted() -> void:
	_events["busted"] = true
	var role := scenario.plays_as()
	if _routes.has(role):
		_routes.erase(role)
	var p: Node = world.get("_player")
	if p != null and "scripted_wish" in p:
		p.set("scripted_wish", Vector3.INF)
		p.set("scripted_speed_mps", NAN)


## Starts a story mission: from the beginning, or at `objective` (its id) with the item lying
## at `item_at` if given. The stand-in counts as the co-op partner (peer PARTNER_PEER), so it
## can grab and carry, and a bust drops the item rather than failing the mission. Null if the
## mission did not start.
func _start_mission(key: String, objective: String = "", item_at: Variant = null) -> MissionState:
	var missions: Node = world.get("_missions")
	if missions == null or not missions.call("start", key):
		log_line("start_mission: %s did not start" % key)
		return null
	var state: MissionState = missions.get("state")
	if objective != "":
		for i in range(state.mission.objectives.size()):
			if str(state.mission.objectives[i].get("id")) == objective:
				state.step = i
				state.step_t = 0.0
				state.call("_enter_step")
				break
	if item_at != null:
		state.item_at = Scenario.vec3(item_at)
		state.holder = 0
	var own: Callable = missions.get("remotes")
	missions.set("remotes", func() -> Dictionary:
		var out: Dictionary = own.call().duplicate()
		if _partner != null:
			out[PARTNER_PEER] = {"at": _partner_at, "driving": false, "stars": 0, "heat": 0.0}
		return out)
	return state


## Starts a story mission past its grab, with `actor` already carrying its item (the escape
## with the bone).
func _carry(key: String, actor: String) -> void:
	var state := _start_mission(key)
	if state == null:
		return
	var g := state.mission.grab_index()
	if g >= 0:
		state.step = g + 1
		state.step_t = 0.0
	state.item_at = Vector3.INF
	if actor == scenario.plays_as():
		state.holder = int(world.get("_missions").get("local_peer"))
	else:
		_partner_body(actor)
		state.holder = PARTNER_PEER


## `actor` presses interact: grabs or picks up the mission item in reach (or talks).
func _interact(actor: String) -> void:
	var missions: Node = world.get("_missions")
	if missions == null:
		return
	if actor == scenario.plays_as():
		if not missions.call("interact"):
			log_line("interact: nothing in reach")
	else:
		_partner_body(actor)
		missions.call("remote_interact", PARTNER_PEER)


## Where a camera_hold frames: "item" is the story mission's item on the ground (it appears
## a moment after a bust), else an actor. INF while there is nothing to frame yet.
func _frame_target(target: String) -> Vector3:
	if target == "item":
		var missions: Node = world.get("_missions")
		var state: MissionState = missions.get("state") if missions != null else null
		return state.item_at if state != null else Vector3.INF
	var n := resolve(target)
	return n.global_position if n != null else Vector3.INF


## Moves the held camera in on the frame target from the side it already looks from: once,
## as soon as the target exists, then it holds there.
func _frame_hold() -> void:
	var at := _frame_target(str(_cam_frame["target"]))
	if at == Vector3.INF:
		return
	var away := _cam.global_position - at
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.0001 else Vector3.BACK
	_cam.global_position = at + away * float(_cam_frame["distance"]) + Vector3.UP * float(_cam_frame["height"])
	_cam.look_at(at + Vector3.UP * 0.2, Vector3.UP)
	_cam_frame = {}


func start() -> void:
	t = 0.0
	playing = true
	_run_steps()  # the steps at time 0 (placing actors) happen before the first frame


func camera() -> Camera3D:
	return _cam


## The node a step or camera key names, or null.
func resolve(actor: String) -> Node3D:
	match actor:
		"player1", "player2":
			return world.get("_player") if actor == scenario.plays_as() else _partner_body(actor)
		"car":
			return world.get("_car")
		"helicopter":
			return _helicopter()
	return null


## The other player's stand-in: built on first use, dressed as their part of the cast.
func _partner_body(role: String) -> RemotePlayer:
	if _partner == null:
		var profile: Dictionary = cast.get(role, {})
		if profile.is_empty():
			var rng := RandomNumberGenerator.new()
			rng.seed = hash("scenario-partner-" + role)
			profile = CharacterProfile.random(rng)
		_partner = RemotePlayer.new()
		_partner.name = "ScenarioPartner"
		world.add_child(_partner)
		_partner.setup(2, Color.WHITE, profile)
		var p: Node3D = world.get("_player")
		var at: Vector3 = p.global_position + Vector3(1.5, 0.0, 0.0) if p != null else Vector3.ZERO
		_partner.global_position = at
		_set_partner(at, 0.0)
	return _partner


## Puts the stand-in at `at` facing `yaw`; it shows where its newest sample says.
func _set_partner(at: Vector3, yaw: float) -> void:
	_partner_at = at
	_partner_yaw = yaw
	_partner.push_state(false, Transform3D(Basis(Vector3.UP, yaw), at), Transform3D.IDENTITY)


## The ground under `p`: the first surface down from `up` above it (a step's height by default,
## so a kerb or stair is climbed but a roof or tree overhead is not), else `p`.
func _ground(p: Vector3, up: float = STEP_UP_M) -> Vector3:
	if not world is Node3D or not (world as Node3D).is_inside_tree():
		return p
	var space := (world as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p + Vector3.DOWN * 30.0)
	var skip: Array[RID] = []
	for body: Node in [world.get("_player"), _partner]:  # the ground, not a player or their car
		_colliders(body, skip)
	q.exclude = skip
	var hit := space.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else p


func _colliders(n: Node, out: Array[RID]) -> void:
	if n == null:
		return
	if n is CollisionObject3D:
		out.append((n as CollisionObject3D).get_rid())
	for c in n.get_children():
		_colliders(c, out)


func _helicopter() -> FlyableHelicopter:
	if _heli == null:
		var police: Node = world.get("_police")
		if police != null and police.has_method("park_helicopter"):
			_heli = police.park_helicopter()
	return _heli


func _process(delta: float) -> void:
	if not playing:
		return
	t += delta
	_run_steps()
	if _cam != null:
		if not _cam_held:
			CameraTrack.apply(_cam, CameraTrack.sample(scenario.camera(), t, resolve))
		elif not _cam_frame.is_empty():
			_frame_hold()
		_anchor()
	if trace_every_s > 0.0 and t >= _trace_t:
		_trace_t = t + trace_every_s
		var where := PackedStringArray()
		for a in Scenario.ACTORS:
			var made := a != "helicopter" or _heli != null
			if a in ["player1", "player2"] and a != scenario.plays_as():
				made = _partner != null  # tracing must not bring a stand-in into the shot
			var n := resolve(a) if made else null
			if n != null:
				where.append("%s %s" % [a, n.global_position.round()])
		log_line("camera %s | %s" % [_cam.global_position.round() if _cam != null else Vector3.ZERO, ", ".join(where)])
	if t >= scenario.length_s() or _all_done():
		playing = false
		if _pending_stills > 0:
			_finish_after_stills = true  # _save_still emits once the last one is written
		else:
			finished.emit()


func _physics_process(delta: float) -> void:
	if _partner != null and not _routes.has(_partner_role()):
		_set_partner(_partner_at, _partner_yaw)
	if not playing:
		return
	if _car_parked:
		_hold_car()
	for actor: String in _routes.keys():
		var r: Dictionary = _routes[actor]
		match str(r["kind"]):
			"fly":
				_step_fly(r, delta)
			"foot":
				_step_foot(r, delta)
			"local_foot":
				_step_local_foot(r, delta)
			_:
				_step_drive(r)
		if bool(r.get("done", false)):
			_routes.erase(actor)
			_events["route_done"] = true
			if actor == "car":
				_events["arrived"] = true


## Every step has run and none is holding: the scene is over.
func _all_done() -> bool:
	return _step >= scenario.steps().size() and _hold_until < 0.0 and _hold_event == "" and _hold_route == "" \
		and _exit_until < 0.0


## Steps until one holds, or none are left.
func _run_steps() -> void:
	var steps := scenario.steps()
	while _release_holds() and _step < steps.size():
		var step: Dictionary = steps[_step]
		_step += 1
		_do(step)


## Clears whatever hold has ended; false while one still holds.
func _release_holds() -> bool:
	if _hold_until >= 0.0:
		if t < _hold_until:
			return false
		_hold_until = -1.0
	if _hold_event != "":
		var happened := bool(_events.get(_hold_event, false))
		if not happened and t < _hold_timeout:
			return false
		log_line("%s %s" % [_hold_event, "happened" if happened else "timed out"])
		_events.erase(_hold_event)
		_hold_event = ""
	if _hold_route != "":
		if _routes.has(_hold_route):
			return false
		_hold_route = ""
	if _exit_until >= 0.0:
		var p: Node = world.get("_player")
		var still_in: bool = p != null and p.is_driving()
		if still_in and t < _exit_until and not p.try_exit_vehicle(_exit_door):
			return false  # still rolling: try again next frame
		if still_in and p.is_driving():
			log_line("exit_vehicle timed out")
		_exit_until = -1.0
	return true


func _do(s: Dictionary) -> void:
	log_line(str(s.get("do", "")))
	match str(s.get("do", "")):
		"wait":
			_hold_until = t + float(s["s"])
		"until":
			_hold_event = str(s["event"])
			_hold_timeout = t + float(s.get("timeout_s", 1.0e9))
		"set_style":
			ContentMode.set_mode(str(s["style"]), false)
		"set_time":
			var dn: Node = world.get("_day_night")
			if dn != null:
				dn.set("hour", float(s["hour"]))
		"place":
			var at := Scenario.vec3(s["at"])
			var yaw := deg_to_rad(float(s.get("yaw_deg", 0.0)))
			if s.has("face"):
				var to := Scenario.vec3(s["face"]) - at
				yaw = atan2(-to.x, -to.z)
			_place(str(s["actor"]), at, yaw)
		"turn":
			_turn(str(s["actor"]), Scenario.vec3(s["face"]))
		"fly_route":
			var actor := str(s.get("actor", "helicopter"))
			_routes[actor] = _fly_plan(s)
			if bool(s.get("wait", false)):
				_hold_route = actor
		"drive_route":
			var actor := str(s.get("actor", "car"))
			var pts := ScenarioRunner.lane_offset(_points(s["points"]), float(s.get("lane_m", 0.0)))
			_routes[actor] = {"kind": "drive", "points": pts, "i": 0, "kph": float(s.get("speed_kph", 40.0)), "stop": bool(s.get("stop", true))}
			_car_parked = false
			if bool(s.get("wait", false)):
				_hold_route = actor
		"walk_to", "run_to":
			var actor := str(s["actor"])
			var run := str(s["do"]) == "run_to"
			var goals := _points(s["points"]) if s.has("points") else PackedVector3Array([Scenario.vec3(s["to"])])
			if actor == scenario.plays_as():
				_routes[actor] = {"kind": "local_foot", "points": goals, "i": 0, "run": run, "mps": float(s.get("speed_mps", NAN))}
			else:
				_partner_body(actor)
				var mps := float(s.get("speed_mps", RUN_MPS if run else WALK_MPS))
				_routes[actor] = {"kind": "foot", "points": goals, "i": 0, "mps": mps}
			if bool(s.get("wait", false)):
				_hold_route = actor
		"camera_hold":
			_cam_held = bool(s.get("on", true))
			_cam_frame = {}
			if _cam_held and s.has("frame"):
				_cam_frame = {"target": str(s["frame"]), "distance": float(s.get("distance_m", 4.0)),
					"height": float(s.get("height_m", 1.6))}
		"carry_item":
			_carry(str(s["mission"]), str(s["actor"]))
		"start_mission":
			_start_mission(str(s["mission"]), str(s.get("objective", "")), s.get("item_at"))
		"interact":
			_interact(str(s["actor"]))
		"radio":
			var radio: Node = world.get("_radio")
			if radio != null:
				radio.select(str(s["station"]))
		"radio_skip":
			var radio: Node = world.get("_radio")
			if radio != null:
				radio.cycle(int(s.get("by", 1)))
			if s.has("style"):
				ContentMode.set_mode(str(s["style"]), false)
		"place_officer":
			var police: Node = world.get("_police")
			if police != null and police.has_method("place_officer"):
				police.place_officer(_ground(Scenario.vec3(s["at"]), PLACE_SEARCH_M))
		"wanted":
			var wanted: Node = world.get("_wanted")
			if wanted != null:
				wanted.set_stars(int(s["stars"]))
		"enter_vehicle":
			var p: Node = world.get("_player")
			var car: Node = resolve(str(s.get("vehicle", "car")))
			if p != null and car != null and not p.is_driving():
				p.enter_vehicle(car)
		"exit_vehicle":
			var p: Node = world.get("_player")
			_exit_door = bool(s.get("door", false))
			if p != null and p.is_driving() and not p.try_exit_vehicle(_exit_door):
				_exit_until = t + EXIT_WAIT_S  # the car is still rolling: out once it's slow enough
		"still":
			_save_still(str(s["name"]))


func _place(actor: String, at: Vector3, yaw: float) -> void:
	match actor:
		"helicopter":
			var heli := _helicopter()
			if heli != null:
				heli.place_at(Transform3D(Basis(Vector3.UP, yaw), at))
				_hold_in_air(heli)
		"car":
			var car: Node3D = world.get("_car")
			if car != null:
				car.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
				if car is RigidBody3D:
					(car as RigidBody3D).linear_velocity = Vector3.ZERO
		"player1", "player2":
			if actor != scenario.plays_as():
				_partner_body(actor)
				_set_partner(_ground(at, PLACE_SEARCH_M), yaw)  # a placed height may be off
			elif world.has_method("_place_player"):
				world.call("_place_player", _ground(at, PLACE_SEARCH_M), yaw)
			else:
				var p: Node3D = world.get("_player")
				p.global_position = _ground(at, PLACE_SEARCH_M)
	_anchor()


## Turns a player where they stand toward `face` (only the heading changes).
func _turn(actor: String, face: Vector3) -> void:
	if actor == scenario.plays_as():
		var p: Node3D = world.get("_player")
		if p == null:
			return
		var to := face - p.global_position
		p.global_rotation.y = atan2(-to.x, -to.z)
		if p.has_method("reset_facing"):
			p.call("reset_facing", 0.0)
	else:
		_partner_body(actor)
		var to := face - _partner_at
		_set_partner(_partner_at, atan2(-to.x, -to.z))


## A scripted helicopter flies on rails: frozen against physics, rotor at full.
func _hold_in_air(heli: FlyableHelicopter) -> void:
	heli.freeze = true
	heli.settled = true
	heli.engine = 1.0


func _points(raw: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p: Variant in raw:
		out.append(Scenario.vec3(p))
	return out


## The points moved `m` to the right of the way they run (a lane off a road's centre line):
## each by the average of the directions in and out of it.
static func lane_offset(pts: PackedVector3Array, m: float) -> PackedVector3Array:
	if is_zero_approx(m) or pts.size() < 2:
		return pts
	var out := PackedVector3Array()
	for i in range(pts.size()):
		var d := Vector3.ZERO
		if i > 0:
			d += (pts[i] - pts[i - 1]).normalized()
		if i < pts.size() - 1:
			d += (pts[i + 1] - pts[i]).normalized()
		d.y = 0.0
		d = d.normalized()
		out.append(pts[i] + Vector3(-d.z, 0.0, d.x) * m)  # right of travel (forward -z, right +x)
	return out


## A Catmull-Rom path through the points, sampled by distance so the speed is even.
func _fly_plan(s: Dictionary) -> Dictionary:
	var pts := _points(s["points"])
	var samples := PackedVector3Array()
	var along := PackedFloat32Array()
	var total := 0.0
	for i in range(pts.size() - 1):
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, pts.size() - 1)]
		for k in range(24):
			var p := _catmull(p0, p1, p2, p3, float(k) / 24.0)
			if not samples.is_empty():
				total += p.distance_to(samples[samples.size() - 1])
			samples.append(p)
			along.append(total)
	total += pts[pts.size() - 1].distance_to(samples[samples.size() - 1])
	samples.append(pts[pts.size() - 1])
	along.append(total)
	return {"kind": "fly", "samples": samples, "along": along, "d": 0.0, "mps": float(s.get("speed_mps", 30.0)), "yaw": NAN, "bank": 0.0}


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, u: float) -> Vector3:
	var u2 := u * u
	var u3 := u2 * u
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3)


## The point `d` metres along a sampled path.
static func path_at(samples: PackedVector3Array, along: PackedFloat32Array, d: float) -> Vector3:
	if d <= 0.0:
		return samples[0]
	for i in range(1, samples.size()):
		if along[i] >= d:
			var span := maxf(along[i] - along[i - 1], 0.0001)
			return samples[i - 1].lerp(samples[i], (d - along[i - 1]) / span)
	return samples[samples.size() - 1]


func _step_fly(r: Dictionary, delta: float) -> void:
	var heli := _helicopter()
	if heli == null:
		r["done"] = true
		return
	_hold_in_air(heli)
	var along: PackedFloat32Array = r["along"]
	var total := along[along.size() - 1]
	var d := minf(float(r["d"]) + float(r["mps"]) * delta, total)
	r["d"] = d
	var here := path_at(r["samples"], along, d)
	var ahead := path_at(r["samples"], along, minf(d + 8.0, total))
	var dir := ahead - here
	var yaw := float(r["yaw"])
	if Vector2(dir.x, dir.z).length() > 0.05:
		var want := atan2(-dir.x, -dir.z)
		var turn := 0.0 if is_nan(yaw) else wrapf(want - yaw, -PI, PI) / maxf(delta, 0.0001)
		yaw = want
		r["bank"] = lerpf(float(r["bank"]), clampf(-turn * FLY_BANK_PER_TURN, -FLY_BANK_MAX, FLY_BANK_MAX), 0.08)
	if is_nan(yaw):
		yaw = heli.global_rotation.y
	r["yaw"] = yaw
	heli.global_transform = Transform3D(Basis.from_euler(Vector3(FLY_PITCH, yaw, float(r["bank"]))), here)
	heli.heading = yaw
	if d >= total:
		r["done"] = true


## The stand-in walks or runs straight to its goal on the ground, turning to face where it goes.
func _step_foot(r: Dictionary, delta: float) -> void:
	if _partner == null:
		r["done"] = true
		return
	var here := _partner_at
	var pts: PackedVector3Array = r["points"]
	var to: Vector3 = pts[int(r["i"])]
	var flat := Vector3(to.x - here.x, 0.0, to.z - here.z)
	var step := float(r["mps"]) * delta
	if flat.length() <= step:
		_set_partner(_ground(Vector3(to.x, here.y, to.z)), _partner_yaw)
		r["i"] = int(r["i"]) + 1
		r["done"] = int(r["i"]) >= pts.size()
		return
	var next := here + flat.normalized() * step
	_set_partner(_ground(next), atan2(-flat.x, -flat.z))


## The local player runs or walks through the goals by the game's own movement (the scripted
## stick), so the police, walls and kerbs treat them as ever; within FOOT_REACH_M of the last
## they stop and the stick is theirs again.
func _step_local_foot(r: Dictionary, delta: float = 0.0) -> void:
	var p: Node3D = world.get("_player")
	if p == null or not "scripted_wish" in p:
		r["done"] = true
		return
	var pts: PackedVector3Array = r["points"]
	var i := int(r["i"])
	var here := p.global_position
	while i < pts.size() and Vector2(pts[i].x - here.x, pts[i].z - here.z).length() < FOOT_REACH_M:
		i += 1
	r["i"] = i
	if i >= pts.size():
		p.set("scripted_wish", Vector3.INF)
		p.set("scripted_speed_mps", NAN)
		r["done"] = true
		return
	var wish := Vector3(pts[i].x - here.x, 0.0, pts[i].z - here.z).normalized()
	# Stuck on a pole, a parked car or a kerb: sidestep a moment, alternating sides, then on.
	var moved := Vector2(here.x, here.z).distance_to(r.get("last", Vector2(here.x, here.z)))
	r["last"] = Vector2(here.x, here.z)
	r["stuck_s"] = float(r.get("stuck_s", 0.0)) + delta if delta > 0.0 and moved < STUCK_MPS * delta else 0.0
	if float(r["stuck_s"]) >= STUCK_AFTER_S:
		r["stuck_s"] = 0.0
		r["dodge_s"] = DODGE_S
		r["dodge_side"] = -float(r.get("dodge_side", -1.0))
	if float(r.get("dodge_s", 0.0)) > 0.0:
		r["dodge_s"] = float(r["dodge_s"]) - delta
		var side := Vector3(-wish.z, 0.0, wish.x) * float(r["dodge_side"])
		wish = (side * 0.85 + wish * 0.15).normalized()
	p.set("scripted_wish", wish)
	p.set("scripted_run", bool(r["run"]))
	p.set("scripted_speed_mps", float(r.get("mps", NAN)))


## Steers the car to each waypoint in turn at the route's speed, then stops there.
func _step_drive(r: Dictionary) -> void:
	var car: Node3D = world.get("_car")
	if car == null:
		r["done"] = true
		return
	var pts: PackedVector3Array = r["points"]
	var i := int(r["i"])
	var here := car.global_position
	while i < pts.size() and Vector2(pts[i].x - here.x, pts[i].z - here.z).length() < DRIVE_REACH_M:
		i += 1
	r["i"] = i
	if i >= pts.size():
		if bool(r["stop"]):
			_car_parked = true  # the car's overrides last a frame: _hold_car keeps it stopped
			_hold_car()
		r["done"] = true
		return
	var local := car.to_local(Vector3(pts[i].x, here.y, pts[i].z))
	car.set("override_steer", clampf(atan2(-local.x, -local.z) * STEER_GAIN, -1.0, 1.0))
	var speed := float(car.call("speed_kph")) if car.has_method("speed_kph") else 0.0
	var kph := float(r["kph"])
	car.set("override_throttle", 1.0 if speed < kph - 2.0 else (0.3 if speed < kph else 0.0))
	if speed > kph + 6.0:
		car.set("override_brake", 0.4)


## A stopped drive: brake while rolling forward, else the handbrake, so the car stays where
## the route left it, driver or not. Brake alone on a car that is still or rolling backward is
## the reverse control (PlaceholderCar), so it is only used for forward motion.
func _hold_car() -> void:
	var car: Node3D = world.get("_car")
	if car == null:
		return
	var forward_kph := float(car.call("forward_speed")) * 3.6 if car.has_method("forward_speed") else 0.0
	car.set("override_throttle", 0.0)
	if forward_kph > 1.0:
		car.set("override_brake", 1.0)
	else:
		car.set("override_hold", true)


func _partner_role() -> String:
	return "player1" if scenario.plays_as() == "player2" else "player2"


## The streamer and traffic build around the camera as well as the player.
func _anchor() -> void:
	if _cam == null:
		return
	var anchors := PackedVector3Array([_cam.global_position])
	if _heli != null:
		anchors.append(_heli.global_position)
	if _partner != null:
		anchors.append(_partner_at)
	world.set("scenario_anchors", anchors)


var _pending_stills := 0
var _finish_after_stills := false


## Saves the frame once it is drawn (read in _process, the texture still holds the frame
## before: a set_style or camera_hold just before a still would not show). `finished` waits
## for any still in flight, so the player does not quit before the PNG is written.
func _save_still(name: String) -> void:
	if stills_dir == "":
		return
	_pending_stills += 1
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(stills_dir)
	var img := get_viewport().get_texture().get_image()
	var file := stills_dir.path_join("%s.png" % name)
	if img != null and img.save_png(file) == OK:
		_stills.append(file)
	_pending_stills -= 1
	if _pending_stills == 0 and _finish_after_stills:
		_finish_after_stills = false
		finished.emit()


var lines: PackedStringArray = PackedStringArray()


func log_line(what: String) -> void:
	var line := "%.2f %s" % [t, what]
	lines.append(line)
	print("scenario: " + line)


func stills() -> PackedStringArray:
	return _stills
