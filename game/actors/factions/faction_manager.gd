class_name FactionManager
extends Node
## Hostile factions (add-hostile-gang): crews that hold turf, recognise the player there and
## come for them. Factions are data (`factions.v0.json`, base plus pack), turf comes from the
## map pack (`turf.v0.json`), and every decision runs on the host; guests mirror members from
## snapshots and send their hits to the host.
##
## Approach: each turf gets one crew (the faction's members plus a leader) built like police
## officers (rig, weapon in hand, a hittable capsule). A crew has one state the members
## follow: patrol -> alert (a warning while a member sees the player in turf) -> attack
## (the nearest `melee_count` close in, the rest hold at range and fire) -> flee (outnumbered,
## a hurt member, or officers arriving) -> regroup at the centre -> patrol. Members hit by the
## player react from the mode data (`outcomes.gang`): knocked down, or tagged out where the
## tone has no violence; downed members return after `respawn_s`. Heat per turf rises while
## the crew sees the player there, drains after they have been out for a while, and at full
## sends the faction car at the player once. Member crimes an officer can see are reported as
## the member's, so the police come for the gang, never raising the player's stars.

signal player_hit(hit: PlayerHit)  ## accepted hit on the locally owned target
signal hurt(damage: float)  ## a member landed a lethal hit on the local player
signal tagged(count: int)  ## a non-lethal hit (paint, water) marked the local player; the running count
signal tripped(at: Vector3)  ## a cat tripped the local player at `at` (add-story-pack): a tumble, and a tag
signal warned(text: String, at: Vector3)  ## the crew's shout at the start of a warning
signal member_down(at: Vector3)
## A vehicle struck member `m` (add-car-strikes-on-foot): "stagger", "down" or "tagged".
signal member_struck(m: GangMember, vehicle: Node3D, result: String)
signal car_sent(car: VehicleBody3D)

const CONFIG_PATH := "res://actors/factions/faction_config.json"
const FACTIONS_PATH := "res://core/content/factions.v0.json"
const CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")
const SNAPSHOT_STRIDE := 10
const LOSE_S := 8.0  # attack ends this long after the crew last saw the player in turf
const CAR_TIMEOUT_S := 40.0
const REPLAN_S := 2.0
const STEER_GAIN := 1.6

enum Crew { PATROL, ALERT, ATTACK, FLEE, REGROUP }

var config: Dictionary = {}
var factions: Array[Dictionary] = []
var turfs: Array[Turf] = []
var holder: Node3D  # where members and the car live (the world)
var targets: Array[Node3D] = []  # players the crew may go for; the first is the local player
var graph: RoadGraph
var walk: WalkGraph
var police: PoliceManager
var wanted: Wanted
var peds: PedestrianManager
## Where misses go (update-firefight-cover 3.2); null: a miss is only an effect.
var stray: StrayShots
var effects: CombatEffects
var mirror: bool = false  # guest: members come from snapshots, nothing is simulated
var on_guest_hit: Callable = Callable()  # guest: forwards a hit to the host (turf, seed, weapon, pos, from)
var on_guest_strike: Callable = Callable()  # guest: forwards their car's strike to the host (seed, velocity, closing)
var log_turf: bool = false
var ground: Callable = Callable()  # (x, z) -> terrain height or NAN; used before a turf's chunk has collision
var doors: Array[Vector3] = []  # building entrances backup can come out of (update-gang-backup)
## (faction_id) -> where that faction keeps a mission item it guards, or Vector3.INF
## (update-gang-guards-item); the mission runner's `guarded_spot`.
var guard_at: Callable = Callable()
var members: Array[GangMember] = []
var downed: Array[GangMember] = []
var tags: int = 0  # non-lethal hits on the local player since the last reset
var _crews: Array[Dictionary] = []  # per turf: state, t, alert_t, lost_t, heat, out_t, car_sent, car, respawns
var _clock: float = 0.0
var _trip_immune_until: float = -INF  # the local player can't be tripped again before this
var _rng := RandomNumberGenerator.new()
var _shot_rng := RandomNumberGenerator.new()  # shot rolls apart from spawns (update-firefight-cover)
var _weapons: Array[Dictionary] = []
var _weapon_set: WeaponSet
var _log_s: float = 0.0
var _next_seed: int = 1
var _parked_cars: Array[VehicleBody3D] = []  # crew cars that have arrived, waiting to go out of sight


func _ready() -> void:
	_rng.seed = 430
	_shot_rng.seed = 432
	if config.is_empty():  # a host that loaded already (its pack, a story pack's crews) keeps them
		load_data()
	ContentMode.mode_changed.connect(_on_mode_changed)


## A tone change rebuilds every member where it stands in the new tone's body, look and weapon
## (a gritty crew must not stay armed in clean; clean's crew is cats). Riders stay aboard.
func _on_mode_changed(_id: String) -> void:
	if holder == null:
		return
	for m in members.duplicate():
		if not is_instance_valid(m):
			members.erase(m)
			continue
		var f := faction(m.faction_id)
		if f.is_empty():
			continue
		members.erase(m)
		var n := _make_member(f, m.turf_index, m.leader, m.global_position, m.seed)
		n.global_rotation = m.global_rotation
		n.state = m.state
		n.state_t = m.state_t
		n.goal = m.goal
		n.pause_t = m.pause_t
		n.hp = n.toughness * clampf(m.hp / maxf(m.toughness, 0.001), 0.0, 1.0)
		n.last_hit = m.last_hit  # a recent wound keeps its recovery deadline
		n.cooldown = m.cooldown
		n.dodges = m.dodges  # a crew member sitting out stays out in the new body
		n.sit_at = m.sit_at
		n.sit_t = m.sit_t
		n.in_car = m.in_car
		n.visible = m.visible
		if n.in_car and n.body != null:
			n.body.disable(mirror)  # a guest's replica keeps its car sensor
		_present_state(n)
		for car in _cars_with_riders():
			var riders: Array = car.get_meta("riders", [])
			var k := riders.find(m)
			if k >= 0:
				riders[k] = n
				car.set_meta("riders", riders)
		m.queue_free()


## Shows a member's state on its body: a tagged member sits with its hands up, an alert one
## raises a hand, a downed replica's rig is hidden (a cat's rig always is).
func _present_state(m: GangMember) -> void:
	if m.state == GangMember.State.TAGGED:
		_hold_pose(m, PoliceManager.hands_up_pose(), PoliceManager.sit_pose())
	elif m.state == GangMember.State.ALERT:
		_hold_pose(m, _hand_up_pose(), {})
	else:
		_release_pose(m)
	m.rig.visible = m.state != GangMember.State.DOWN and m.animal == null


func _cars_with_riders() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in _crews:
		var car: Node3D = c.get("car")
		if car != null and is_instance_valid(car) and car.has_meta("riders"):
			out.append(car)
	for car in _parked_cars:
		if is_instance_valid(car) and car.has_meta("riders"):
			out.append(car)
	return out


## Reads the config and the base factions, then a pack's factions on top (same id replaces).
func load_data(pack_dir: String = "") -> void:
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	config = cfg if cfg is Dictionary else {}
	factions = []
	_merge_factions(FACTIONS_PATH)
	if pack_dir != "":
		_merge_factions(pack_dir.path_join("factions.v0.json"))
	_weapon_set = WeaponSet.new()
	_weapons = _weapon_set.defs


## Adds the factions in another file (a story pack's), the same id replacing.
func merge_factions_file(path: String) -> void:
	_merge_factions(path)


func _merge_factions(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary):
		return
	for f: Dictionary in data.get("factions", []):
		var replaced := false
		for i in range(factions.size()):
			if factions[i].get("id", "") == f.get("id", ""):
				factions[i] = f
				replaced = true
		if not replaced:
			factions.append(f)


## The faction `id`, or the first one when `id` is empty or unknown.
func faction(id: String) -> Dictionary:
	for f in factions:
		if f.get("id", "") == id:
			return f
	return factions[0] if not factions.is_empty() else {}


func faction_index(id: String) -> int:
	for i in range(factions.size()):
		if factions[i].get("id", "") == id:
			return i
	return 0


## A tunable: the faction's own value when it has one, else the config's.
func tun(f: Dictionary, key: String, fallback: Variant) -> Variant:
	if f.has(key):
		return f[key]
	return config.get(key, fallback)


func heat_tun(f: Dictionary, key: String, fallback: float) -> float:
	var h: Dictionary = f.get("heat", {})
	if h.has(key):
		return float(h[key])
	return float((config.get("heat", {}) as Dictionary).get(key, fallback))


## The faction's variant for the active tone (name, weapons, tag).
func variant(f: Dictionary) -> Dictionary:
	return ContentMode.pick_variant(f)


## The weapon definition `id` resolved for the tone, or {} when the tone allows none.
func weapon(id: String) -> Dictionary:
	for w in _weapons:
		if w.get("id", "") == id:
			return WeaponSet.resolve(w)
	return {}


## Takes the pack's turfs and raises a crew in each (host); guests only keep the turfs.
func setup_turfs(list: Array[Turf]) -> void:
	turfs = list
	_crews = []
	for t in turfs:
		_crews.append(_new_crew())
		t.ground_y = _ground_y(Vector3(t.centre.x, t.ground_y, t.centre.y), t.ground_y)
	if not mirror:
		for i in range(turfs.size()):
			spawn_crew(i)


func _new_crew() -> Dictionary:
	return {"state": Crew.PATROL, "t": 0.0, "alert_t": 0.0, "lost_t": 0.0, "heat": 0.0, "out_t": 0.0, "car_sent": false, "car": null, "car_t": 0.0, "respawns": [],
		"size": 0, "reserve": 0, "refill_t": 0.0, "cleared_t": -1.0, "home": Vector3.INF}


## Adds a square turf of `half` metres around `at` for the first faction and raises its crew
## (the testbed's --gang=N with N members, tests).
func add_turf_around(at: Vector3, half: float, member_count: int = -1) -> int:
	var t := Turf.square(at, half, factions[0].get("id", "") if not factions.is_empty() else "")
	turfs.append(t)
	_crews.append(_new_crew())
	var i := turfs.size() - 1
	if not mirror:
		spawn_crew(i, member_count)
	return i


## The crew of turf `i`: the faction's members and a leader, placed about the turf.
func spawn_crew(i: int, member_count: int = -1) -> void:
	var t := turfs[i]
	var f := faction(t.faction)
	if f.is_empty():
		return
	var count := member_count if member_count >= 0 else int((f.get("crew", {}) as Dictionary).get("members", 5))
	count = mini(count, int(config.get("cap_per_turf", 8)))
	_crews[i]["size"] = count + 1
	_crews[i]["reserve"] = _reserve_max(i)
	for k in range(count + 1):
		var leader := k == 0
		var g := guarded(t)
		var at := (sentry_post(t, g) if g != Vector3.INF else home(t)) if leader else _waypoint(t)
		_make_member(f, i, leader, at, _next_seed)
		_next_seed += 1
		if leader:
			PlayLog.event("gang_spawned", {"turf": t.id, "count": count + 1, "tone": ContentMode.current}, at)


## Where faction `t` keeps the mission item it guards, when that lies in the turf; else INF
## (update-gang-guards-item).
func guarded(t: Turf) -> Vector3:
	if not guard_at.is_valid():
		return Vector3.INF
	var id := str(faction(t.faction).get("id", ""))  # a turf without a faction is the first one's
	if id == "":
		return Vector3.INF
	var g: Vector3 = guard_at.call(id)
	return g if g != Vector3.INF and t.contains(g) else Vector3.INF


## The sentry's post by a guarded item: `sentry_m` from it, toward the turf's centre so it is
## never stood on the item itself.
func sentry_post(t: Turf, g: Vector3) -> Vector3:
	var away := Vector3(t.centre.x - g.x, 0.0, t.centre.y - g.z)
	away = away.normalized() if away.length() > 0.1 else Vector3.BACK
	var at := g + away * float(tun(faction(t.faction), "sentry_m", 2.0))
	return Vector3(at.x, _ground_y(Vector3(at.x, g.y, at.z), g.y), at.z)


## Where the crew gathers: the item it guards (update-gang-guards-item), else the walk-graph
## point nearest the turf's centre when the pack has one (the centre of a built block sits
## inside a building), else the centre itself.
func home(t: Turf) -> Vector3:
	var g := guarded(t)
	if g != Vector3.INF:
		return g
	var c := Vector3(t.centre.x, t.ground_y, t.centre.y)
	if walk == null:
		return c
	var best := c
	var best_d := INF
	for p in walk.paths_near(c, maxf(t.bounds().size.x, t.bounds().size.y) * 0.6):
		for q in p.points:
			if t.contains(q, 2.0) and q.distance_to(c) < best_d:
				best_d = q.distance_to(c)
				best = q
	return best


func _make_member(f: Dictionary, turf_i: int, leader: bool, at: Vector3, seed: int) -> GangMember:
	var m := GangMember.new()
	m.name = "GangMember%d" % seed
	m.faction_id = str(f.get("id", ""))
	m.faction_index = faction_index(m.faction_id)
	m.turf_index = turf_i
	m.leader = leader
	m.seed = seed
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	var p := CharacterProfile.random(rng)
	var look: Dictionary = f.get("look", {})
	for key in ["top", "bottom", "jacket", "jacket_colour", "hat"]:
		if look.has(key):
			p[key] = int(look[key])
	if leader and look.has("leader_hat"):
		p["hat"] = int(look["leader_hat"])
	if look.has("outfit"):
		p["outfit"] = KitCharacter.index_of(int(p["body"]), "outfit", str(look["outfit"]))
	m.rig = CharacterRig.new()
	m.rig.profile = p
	m.add_child(m.rig)
	var cat := str(variant(f).get("body", "")) == "cat"
	if cat:
		m.rig.visible = false  # kept for the code that poses people; the cat is what shows
		m.animal = Animal.make("cat", Animal.coat_for(seed))
		m.animal.seed = seed
		m.add_child(m.animal)
	m.toughness = float(tun(f, "toughness", 100.0)) * (float((f.get("crew", {}) as Dictionary).get("leader_health", 2.0)) if leader else 1.0)
	m.hp = m.toughness
	var v := variant(f)
	var share := float(v.get("ranged_share", 0.34))
	m.role_ranged = str(v.get("ranged", "")) != "" and (leader or rng.randf() < share) and not cat
	m.held = HeldWeapon.new()
	m.held.name = "HeldWeapon"
	m.held.rig = m.rig
	m.add_child(m.held)
	m.weapon = {} if cat else weapon(str(v.get("ranged" if m.role_ranged else "melee", "")))
	m.held.set_weapon(m.weapon)
	m.held.visible = not cat
	var cat_cfg: Dictionary = config.get("cat", {})
	m.body = FactionBody.new(float(cat_cfg.get("body_radius_m", 0.2)) if cat else float(config.get("body_radius_m", 0.32)),
		float(cat_cfg.get("body_height_m", 0.4)) if cat else float(config.get("body_height_m", 1.8)))
	m.body.member = m
	m.add_child(m.body)
	m.body.sensor.min_speed = float(config.get("strike_min_mps", 1.0))
	m.body.sensor.struck.connect(func(v: Node3D, vel: Vector3, closing: float) -> void: strike_member(m, v, vel, closing))
	if mirror:
		m.body.disable(true)  # a guest's replica: the host adjudicates hits; its car sensor reports
	holder.add_child(m)
	m.global_position = at
	m.foot_ground = FootGround.new(posmod(seed, maxi(1, int(config.get("ground_ticks", 4)))))
	m.goal = Vector3.INF
	members.append(m)
	return m


## ---- the host's step ----


## Registers the actors driven by this manager.
func register_occupancy(grid: WorldOccupancy) -> void:
	for member in members:
		if is_instance_valid(member) and member.visible:
			grid.add_body(member, WorldOccupancy.Kind.GANG)
	for crew in _crews:
		grid.add_body(crew.get("car") as Node3D, WorldOccupancy.Kind.GANG_CAR)
	for car in _parked_cars:
		grid.add_body(car, WorldOccupancy.Kind.GANG_CAR)


func _physics_process(delta: float) -> void:
	if mirror or holder == null or turfs.is_empty() or get_tree().paused:
		return
	_clock += delta
	var target := _nearest_target()
	for i in range(turfs.size()):
		_step_crew(i, target, delta)
		_post_sentry(i)
	for m in members.duplicate():
		if not is_instance_valid(m):
			members.erase(m)
			continue
		_step_member(m, target, delta)
	for m in downed.duplicate():
		_step_out_of_action(m, delta)
	_step_respawns(delta)
	_step_car(target, delta)
	if log_turf:
		_log_s += delta
		if _log_s >= 1.0:
			_log_s = 0.0
			for i in range(turfs.size()):
				var c := _crews[i]
				var states := {}
				for m in members:
					if m.turf_index == i:
						states[m.state_name()] = int(states.get(m.state_name(), 0)) + 1
				print("turf %s: crew %s heat %.2f members %s downed %d" % [turfs[i].id, Crew.keys()[c["state"]].to_lower(), c["heat"], states, downed.size()])


func _nearest_target() -> Node3D:
	var best: Node3D = null
	for t in targets:
		if is_instance_valid(t):
			best = t
			break
	return best


func crew_state(i: int) -> int:
	return int(_crews[i]["state"])


func heat(i: int) -> float:
	return float(_crews[i]["heat"])


## The highest heat of any turf the local player is in or draining from (the HUD).
func heat_shown() -> float:
	var h := 0.0
	for c in _crews:
		h = maxf(h, float(c["heat"]))
	return h


func in_turf(p: Vector3) -> bool:
	for t in turfs:
		if t.contains(p):
			return true
	return false


func _crew_members(i: int, fighting_only: bool = true) -> Array[GangMember]:
	var out: Array[GangMember] = []
	for m in members:
		if m.turf_index == i and (not fighting_only or m.in_fight()):
			out.append(m)
	return out


func _set_crew(i: int, state: int) -> void:
	var c := _crews[i]
	if int(c["state"]) == state:
		return
	c["state"] = state
	c["t"] = 0.0
	if state == Crew.ATTACK:
		PlayLog.event("gang_fight_started", {"turf": turfs[i].id, "tone": ContentMode.current}, home(turfs[i]))
	for m in _crew_members(i):
		if state == Crew.PATROL:
			m.hp = m.toughness  # patched up between fights
		_set_state(m, GangMember.State.FLEE if state == Crew.ATTACK and _wounded(m) else _member_state_for(state))
		if state == Crew.PATROL:
			m.goal = Vector3.INF


static func _member_state_for(crew: int) -> int:
	match crew:
		Crew.ALERT:
			return GangMember.State.ALERT
		Crew.ATTACK:
			return GangMember.State.ATTACK
		Crew.FLEE:
			return GangMember.State.FLEE
		Crew.REGROUP:
			return GangMember.State.REGROUP
	return GangMember.State.PATROL


func _step_crew(i: int, target: Node3D, delta: float) -> void:
	var c := _crews[i]
	var t := turfs[i]
	var f := faction(t.faction)
	c["t"] = float(c["t"]) + delta
	var crew := _crew_members(i)
	var inside := target != null and t.contains(target.global_position, float(config.get("turf_margin_m", 6.0)))
	_step_backup(i, _any_player_in(t), delta)
	var seen := false
	if target != null and inside:
		for m in crew:
			if _sees(m, target):
				seen = true
				break
	# Heat.
	if seen:
		c["heat"] = minf(float(c["heat"]) + heat_tun(f, "rise_per_s", 0.12) * delta, 1.0)
		c["out_t"] = 0.0
	elif not inside:
		c["out_t"] = float(c["out_t"]) + delta
		if float(c["out_t"]) >= heat_tun(f, "out_of_turf_s", 12.0):
			c["heat"] = maxf(float(c["heat"]) - heat_tun(f, "fall_per_s", 0.08) * delta, 0.0)
			if float(c["heat"]) <= 0.0:
				c["car_sent"] = false
	if float(c["heat"]) >= float((config.get("heat", {}) as Dictionary).get("car_at", 1.0)) and not bool(c["car_sent"]) and target != null:
		c["car_sent"] = true
		_send_car(i, target)
	# The crew's state.
	var state := int(c["state"])
	match state:
		Crew.PATROL:
			if seen:
				c["alert_t"] = 0.0
				_set_crew(i, Crew.ALERT)
				warned.emit(str(variant(f).get("tag", "")), crew[0].global_position if not crew.is_empty() else Vector3.ZERO)
		Crew.ALERT:
			if not inside:
				_set_crew(i, Crew.PATROL)
			else:
				c["alert_t"] = float(c["alert_t"]) + delta
				if float(c["alert_t"]) >= float(tun(f, "warning_s", 2.0)):
					_set_crew(i, Crew.ATTACK)
		Crew.ATTACK:
			for m in crew:
				if m.state == GangMember.State.ATTACK and _wounded(m):
					_set_state(m, GangMember.State.FLEE)  # backs off alone; the rest fight on
			c["lost_t"] = 0.0 if (seen or (inside and _any_near(crew, target, 12.0))) else float(c["lost_t"]) + delta
			if _should_flee(i, crew, f):
				_set_crew(i, Crew.FLEE)
			elif float(c["lost_t"]) >= LOSE_S:
				_set_crew(i, Crew.REGROUP)
		Crew.FLEE:
			if _all_home(crew, t) or float(c["t"]) > 20.0:
				_set_crew(i, Crew.REGROUP)
		Crew.REGROUP:
			if float(c["t"]) >= float(config.get("regroup_s", 4.0)):
				_set_crew(i, Crew.PATROL)


func _any_near(crew: Array[GangMember], target: Node3D, r: float) -> bool:
	if target == null:
		return false
	for m in crew:
		if m.global_position.distance_to(target.global_position) <= r:
			return true
	return false


func _all_home(crew: Array[GangMember], t: Turf) -> bool:
	var h := home(t)
	for m in crew:
		if m.global_position.distance_to(h) > 6.0:
			return false
	return true


## The whole crew flees when fewer than `flee_group_share` of it still stands or when officers
## are within `flee_officers_m`. A member hurt under `flee_health` backs off alone (`_wounded`).
func _should_flee(i: int, crew: Array[GangMember], f: Dictionary) -> bool:
	var total := _crew_members(i, false).size() + _respawning(i)
	if total > 0 and float(crew.size()) / float(total) < float(config.get("flee_group_share", 0.5)):
		return true
	if police != null:
		var r := float(config.get("flee_officers_m", 40.0))
		for o in police.officers:
			if is_instance_valid(o) and not crew.is_empty() and o.global_position.distance_to(crew[0].global_position) <= r:
				return true
	return false


## A member hurt under the faction's `flee_health`: it leaves the fight to the others.
func _wounded(m: GangMember) -> bool:
	return m.hp < m.toughness * float(tun(faction(m.faction_id), "flee_health", 0.3))


func _respawning(i: int) -> int:
	var n := 0
	for r: Dictionary in _crews[i]["respawns"]:
		n += 1
	return n


## True when member `m` can see `target`: inside the turf, within sight, and nothing solid
## between them (a ray on the world layer).
## The players the crew closes on: never a wall to them.
func _walk_exclude() -> Array[RID]:
	var out: Array[RID] = []
	for t in targets:
		if is_instance_valid(t) and t is CollisionObject3D:
			out.append((t as CollisionObject3D).get_rid())
	return out


## What a sight line to `target` passes: the target's own body and the car they drive.
func _sight_exclude(target: Node3D) -> Array[RID]:
	var out: Array[RID] = []
	var car: Variant = target.get("vehicle") if target.has_method("is_driving") and target.call("is_driving") else null
	for n: Variant in [target, car]:
		if is_instance_valid(n) and n is CollisionObject3D:
			out.append((n as CollisionObject3D).get_rid())
	return out


func _sees(m: GangMember, target: Node3D) -> bool:
	var f := faction(m.faction_id)
	var d := m.global_position.distance_to(target.global_position)
	if d > float(tun(f, "sight_m", 28.0)):
		return false
	if not bool(config.get("sight_los", true)) or not m.is_inside_tree():
		return true
	var from := m.global_position + Vector3.UP * 1.5
	var to := target.global_position + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = _sight_exclude(target)  # the ray ends in the player's own body
	q.hit_from_inside = true  # from inside a wall is not a clear view out
	var res := m.get_world_3d().direct_space_state.intersect_ray(q)
	return res.is_empty()


func _set_state(m: GangMember, state: int) -> void:
	if m.state == state:
		return
	m.state = state
	m.state_t = 0.0
	if state == GangMember.State.ALERT:
		_hold_pose(m, _hand_up_pose(), {})
	elif state == GangMember.State.PATROL or state == GangMember.State.ATTACK or state == GangMember.State.FLEE or state == GangMember.State.REGROUP:
		if m.stagger_t <= 0.0:
			_release_pose(m)
	if m.held != null:
		m.held.aiming = false


## ---- members ----


func _step_member(m: GangMember, target: Node3D, delta: float) -> void:
	if m.in_car:
		return
	m.state_t += delta
	m.cooldown -= delta
	if m.sit_at != Vector3.INF:  # a cat that dodged enough, or a member that was one before a tone change
		_step_sitting_out(m, delta)
		return
	if _step_stagger(m, delta):
		return
	var t := turfs[m.turf_index]
	var f := faction(m.faction_id)
	match m.state:
		GangMember.State.PATROL:
			_patrol(m, t, delta)
		GangMember.State.ALERT:
			if target != null:
				_face(m, target.global_position)
			_animate(m, delta, 0.0)
		GangMember.State.ATTACK:
			if target != null:
				_attack(m, target, f, delta)
			else:
				_animate(m, delta, 0.0)
		GangMember.State.FLEE:
			_go_to(m, home(t), float(config.get("run_speed_mps", 4.0)), delta)
		GangMember.State.REGROUP:
			var h := home(t)
			if m.global_position.distance_to(h) > 2.5:
				_go_to(m, h, float(config.get("patrol_speed_mps", 1.4)), delta)
			else:
				_animate(m, delta, 0.0)


func _patrol(m: GangMember, t: Turf, delta: float) -> void:
	if m.leader:
		var g := guarded(t)
		if g != Vector3.INF:
			_stand_sentry(m, t, g, delta)
			return
	if m.pause_t > 0.0:
		m.pause_t -= delta
		_animate(m, delta, 0.0)
		return
	if m.goal == Vector3.INF or m.global_position.distance_to(m.goal) <= float(config.get("waypoint_reach_m", 1.5)):
		if m.goal != Vector3.INF:
			var pause: Array = config.get("patrol_pause_s", [1.0, 4.0])
			m.pause_t = _rng.randf_range(float(pause[0]), float(pause[1]))
		m.goal = _waypoint(t)
		return
	_go_to(m, m.goal, float(config.get("patrol_speed_mps", 1.4)), delta)


## The sentry (update-gang-guards-item): back to its post by the item if it strayed, then
## stands there turning to look round now and then; seeing a player alerts the whole crew as
## any member's sighting does.
func _stand_sentry(m: GangMember, t: Turf, g: Vector3, delta: float) -> void:
	var post := sentry_post(t, g)
	if _flat_distance(m.global_position, g) > float(tun(faction(t.faction), "sentry_m", 2.0)) + 0.25:
		_go_to(m, post, float(config.get("patrol_speed_mps", 1.4)), delta)
		m.pause_t = 0.0
		return
	m.goal = Vector3.INF
	m.pause_t -= delta
	if m.pause_t <= 0.0:
		var pause: Array = config.get("patrol_pause_s", [1.0, 4.0])
		m.pause_t = _rng.randf_range(float(pause[0]), float(pause[1])) * 1.5
		var a := _rng.randf_range(-PI, PI)
		_face(m, m.global_position + Vector3(sin(a), 0.0, cos(a)))
	_animate(m, delta, 0.0)


## A sentry newly needed (the item appeared: setup, a mission's start, a drop back in the turf)
## takes its post at once when no player can see the leader or the post; else it walks there.
func _post_sentry(i: int) -> void:
	var t := turfs[i]
	var g := guarded(t)
	var c := _crews[i]
	var was: Vector3 = c.get("guarding", Vector3.INF)
	c["guarding"] = g
	if g != was:
		c["home"] = Vector3.INF  # the crew's home follows the item: recompute it
	if g == Vector3.INF or was != Vector3.INF or int(c["state"]) != Crew.PATROL:
		return
	var reach := float(tun(faction(t.faction), "alert_call_m", 40.0))
	for m in _crew_members(i):
		if m.state != GangMember.State.PATROL:
			continue
		if not m.leader and m.goal != Vector3.INF and _flat_distance(m.goal, g) > reach:
			m.goal = Vector3.INF  # seen or not, the next patrol step picks a point near the item
		if _seen_by_a_player(m, m.global_position):
			continue
		if m.leader:
			var post := sentry_post(t, g)
			if not _seen_by_a_player(m, post):
				_teleport(m, post)
		elif _flat_distance(m.global_position, g) > reach:
			# Out of reach and out of sight: straight to a patrol point near the item.
			var q := _waypoint(t)
			if not _seen_by_a_player(m, q):
				_teleport(m, q)


func _teleport(m: GangMember, at: Vector3) -> void:
	m.global_position = at
	m.goal = Vector3.INF
	if m.foot_ground != null:
		m.foot_ground.height = NAN  # sample the new ground, not blend from the old


## Whether any player (the local camera or a co-op guest, PlayerSight) could see member `m`
## or the point `at`, or stands within the member's sight distance of `at`.
func _seen_by_a_player(m: GangMember, at: Vector3) -> bool:
	if _seen(m.global_position + Vector3.UP) or _seen(at + Vector3.UP):
		return true
	var sight := float(tun(faction(m.faction_id), "sight_m", 28.0))
	for p in targets:
		if p != null and is_instance_valid(p) and (_sees(m, p) or p.global_position.distance_to(at) <= sight):
			return true
	return false


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## A patrol waypoint: a walk-graph point inside the turf when the pack has one near, else a
## random point in the ring. While the crew guards an item (update-gang-guards-item) only
## points within `alert_call_m` of it, so the patrol can answer the sentry.
func _waypoint(t: Turf) -> Vector3:
	var g := guarded(t)
	if g != Vector3.INF:
		var reach := float(tun(faction(t.faction), "alert_call_m", 40.0))
		for _try in range(12):
			var q := _waypoint_any(t)
			if Vector2(q.x - g.x, q.z - g.z).length() <= reach:
				return q
		return g
	return _waypoint_any(t)


func _waypoint_any(t: Turf) -> Vector3:
	if walk != null:
		var r := maxf(t.bounds().size.x, t.bounds().size.y) * 0.6
		var paths := walk.paths_near(Vector3(t.centre.x, t.ground_y, t.centre.y), r)
		var inside := PackedVector3Array()
		for p in paths:
			for q in p.points:
				if t.contains(q):
					inside.append(q)
		if inside.size() > 0:
			return inside[_rng.randi_range(0, inside.size() - 1)]
	var q := t.random_point(_rng)
	return Vector3(q.x, _ground_y(Vector3(q.x, t.ground_y, q.y), t.ground_y), q.y)


func _go_to(m: GangMember, goal: Vector3, speed: float, delta: float) -> void:
	var at := m.global_position
	var step := goal - at
	step.y = 0.0
	var d := step.length()
	var moving := d >= 0.05
	if moving:
		# Not through walls or vehicles (fix-foot-through-walls).
		var space := m.get_world_3d().direct_space_state if m.is_inside_tree() else null
		m.follow.prefer = 1 if m.seed % 2 == 0 else -1  # a crew splits round a block
		at += FootBlock.steer(space, at, step.normalized() * minf(speed * delta, d), float(config.get("body_radius_m", 0.32)), _walk_exclude(), m.follow, delta)
	if m.foot_ground.sample_due(maxi(1, int(config.get("ground_ticks", 4)))):
		var hit := FootGround.probe(m.get_world_3d().direct_space_state, at,
			float(config.get("ground_ray_up_m", 1.5)), float(config.get("ground_ray_down_m", 4.0)))
		m.foot_ground.height = FootGround.hit_height(hit)
	at.y = m.foot_ground.follow(at.y, delta, float(config.get("ground_blend_per_s", 6.0)))
	m.global_position = at
	if moving:
		_face(m, goal)
	_animate(m, delta, speed if moving else 0.0)


func _face(m: GangMember, at: Vector3) -> void:
	var flat := Vector3(at.x, m.global_position.y, at.z)
	if flat.distance_to(m.global_position) > 0.1:
		m.look_at(flat, Vector3.UP)  # bodies face -Z, toward the target


## The attack: the nearest `melee_count` members of the crew close to melee range and swing;
## the rest hold at range and fire the ranged variant when they carry it, closing otherwise.
func _attack(m: GangMember, target: Node3D, f: Dictionary, delta: float) -> void:
	var d := m.global_position.distance_to(target.global_position)
	var close := _is_closer(m, target)
	var w := m.weapon
	var ranged := m.role_ranged and not w.is_empty() and str(w.get("mechanic", "")) != "melee"
	if ranged and not close:
		var hold: Array = config.get("hold_range_m", [7.0, 14.0])
		if d > float(hold[1]):
			_go_to(m, target.global_position, float(config.get("run_speed_mps", 4.0)), delta)
		elif d < float(hold[0]):
			var away := m.global_position - target.global_position
			away.y = 0.0
			_go_to(m, m.global_position + away.normalized() * 3.0, float(config.get("patrol_speed_mps", 1.4)), delta)
			_face(m, target.global_position)
		else:
			_face(m, target.global_position)
			_animate(m, delta, 0.0)
		m.held.aiming = d <= float(config.get("fire_range_m", 24.0))
		if m.cooldown <= 0.0 and d <= float(config.get("fire_range_m", 24.0)):
			if _sees(m, target) and not _friend_in_line(m, target):
				_fire(m, target, f, w)
			else:
				ShotOdds.settled(m, _clock, false, 0.0)  # the line is lost: aim starts over
		return
	# Melee: close in and swing. Cats each take their own spot round the target, so a crew
	# rings the player instead of piling into one cat.
	var reach := float(config.get("melee_range_m", 1.6))
	if m.animal != null:
		# The ring's radius leaves room for a target standing higher (a kerb, a step): the
		# horizontal reach that remains after the height gap.
		var dy := absf(target.global_position.y - m.global_position.y)
		var flat_reach := sqrt(maxf(reach * reach - dy * dy, 0.0))
		var slot := _ring_slot(m, target, minf(reach * 0.8, flat_reach * 0.8))
		if d > reach or _flat_distance(m.global_position, slot) > 0.5:
			_go_to(m, slot, float((config.get("cat", {}) as Dictionary).get("run_mps", 3.6)), delta)
			return
		_face(m, target.global_position)
		_animate(m, delta, 0.0)
		if m.cooldown <= 0.0:
			_swing(m, target, f, w)
		return
	if d > reach:
		_go_to(m, target.global_position, float(config.get("run_speed_mps", 4.0)), delta)
	else:
		_face(m, target.global_position)
		_animate(m, delta, 0.0)
		if m.cooldown <= 0.0:
			_swing(m, target, f, w)


## Where member `m` stands round `target` (`r` out): its own bearing, spread by the golden angle
## over the crew's seeds and drifting slowly, so cats circle rather than stack.
func _ring_slot(m: GangMember, target: Node3D, r: float) -> Vector3:
	var a := float(m.seed) * 2.39996 + _clock * 0.35
	var at := target.global_position + Vector3(sin(a), 0.0, cos(a)) * r
	return Vector3(at.x, m.global_position.y, at.z)


## The `melee_count` members nearest the target go in; the others hold.
func _is_closer(m: GangMember, target: Node3D) -> bool:
	var crew := _crew_members(m.turf_index)
	crew.sort_custom(func(a: GangMember, b: GangMember) -> bool: return a.global_position.distance_to(target.global_position) < b.global_position.distance_to(target.global_position))
	var n := int(config.get("melee_count", 2))
	for k in range(mini(n, crew.size())):
		if crew[k] == m:
			return true
	return false


## True when another member stands between `m` and the target (nobody fires through a friend).
func _friend_in_line(m: GangMember, target: Node3D) -> bool:
	var a := m.position_xz()
	var b := Vector2(target.global_position.x, target.global_position.z)
	for o in _crew_members(m.turf_index):
		if o == m:
			continue
		var p := o.position_xz()
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < 0.8:
			return true
	return false


func _fire(m: GangMember, target: Node3D, f: Dictionary, w: Dictionary) -> void:
	m.cooldown = float(config.get("fire_rate_s", 1.4))
	m.held.recoil()
	var lethal := bool(w.get("lethal", false)) and ContentMode.flag("lethal_weapons")
	if effects != null:
		var muzzle := m.held.muzzle() if m.held.muzzle() != Vector3.INF else m.global_position + Vector3.UP * 1.4
		effects.flash(muzzle, Color(0.4, 0.9, 1.0) if str(w.get("impact", "")) == "energy" else Color(1.0, 0.85, 0.5))
		effects.sound(str(_weapon_set.impact(str(w.get("impact", ""))).get("sound", "")), muzzle)  # quieter farther off
	var from := m.held.muzzle() if m.held != null and m.held.muzzle() != Vector3.INF else m.global_position + Vector3.UP * 1.4
	var d := from.distance_to(target.global_position)
	var skill := ShotOdds.skill_of("leader" if m.leader else "member")
	var settled := ShotOdds.settled(m, _clock, true, ShotOdds.crossing_speed(from, target), skill)
	if _shot_rng.randf() < ShotOdds.hit_chance(d, settled, skill):
		# Where on the target it lands, then whether cover stops it (add-hit-locations-and-cover 2.1).
		var place := HitLocation.pick(_shot_rng, skill)
		if _covered(m, target, from, w, place):
			_report_crime(m, "gunfire" if lethal else "assault")  # a shot into cover is still a shot fired
		else:
			_land_hit(m, target, w, lethal, float(config.get("fire_damage", 7.0)), "gunfire" if lethal else "assault", place)
	else:
		var past := ShotOdds.miss_point(from, ShotOdds.aim_point(target), _shot_rng)
		if stray != null:
			var skip: Array[RID] = []
			for n: Variant in [m.body, target]:
				if n is CollisionObject3D:
					skip.append((n as CollisionObject3D).get_rid())
			stray.fire(m, StrayShots.Side.GANG, w, from, past, skip)
		else:
			ShotOdds.show_miss(effects, from, past, str(w.get("impact", "bullet")))
		_report_crime(m, "gunfire" if lethal else "assault")  # a miss is still a shot fired
	if peds != null and lethal:
		peds.flee(m.global_position, 30.0, 6.0)


func _swing(m: GangMember, target: Node3D, f: Dictionary, w: Dictionary) -> void:
	m.cooldown = float(config.get("melee_rate_s", 0.9))
	if m.animal != null:  # a cat pounces and trips instead, each on its own beat
		m.cooldown *= _rng.randf_range(0.8, 1.6)
		_trip(m, target)
		return
	if m.held != null:
		if w.is_empty():
			m.held.punch(0)
		else:
			m.held.swing()
	var lethal := bool(w.get("lethal", false)) and ContentMode.flag("lethal_weapons")
	_land_hit(m, target, w, lethal, float(config.get("melee_damage", 8.0)), "assault")


## A hit on the target: damage to the local player where the weapon is lethal, a tag
## otherwise; and the crime reported as the member's where an officer can see it.
## A landed shot at the player taken by cover on its way (ShotCover): the cover takes it and true.
func _covered(m: GangMember, target: Node3D, from: Vector3, w: Dictionary, place: String) -> bool:
	if target == null or not target.has_method("hit_point") or holder == null or not holder.is_inside_tree():
		return false
	var to: Vector3 = target.call("hit_point", place)
	var car: Node3D = target.get("vehicle") if bool(target.call("is_driving")) else null
	var skip: Array[RID] = []
	for n: Variant in [m.body, target]:
		if n is CollisionObject3D:
			skip.append((n as CollisionObject3D).get_rid())
	var hit := ShotCover.blocker(holder.get_world_3d().direct_space_state, from, to, skip, car, ShotCover.belt_of(car) if car != null else INF)
	if hit.is_empty():
		return false
	var kind := str(w.get("impact", "bullet"))
	ShotCover.take(hit, _weapon_set.impact(kind), kind, from, effects)
	PlayLog.event("shot_covered", {"tone": ContentMode.current, "source_kind": "gang", "location": place}, hit["position"])
	return true


func _land_hit(m: GangMember, target: Node3D, weapon: Dictionary, lethal: bool, damage: float, crime: String, at_place: String = "") -> void:
	if targets.size() > 0 and target == targets[0]:
		var kind: String = str(weapon.get("impact", "fist"))
		# Where on the player it lands (add-hit-locations-and-cover), by weight and the member's skill.
		var place := at_place if at_place != "" else HitLocation.pick(_shot_rng, ShotOdds.skill_of("leader" if m.leader else "member"))
		if HitLocation.scales(weapon):
			damage *= HitLocation.multiplier(place)
		var origin: Vector3 = m.held.muzzle() if m.held != null and weapon.get("mechanic") != "melee" else Vector3.INF
		if not origin.is_finite():
			origin = m.global_position
		if lethal:
			hurt.emit(damage)
		else:
			tags += 1
			tagged.emit(tags)
		var hit := PlayerHit.new("gang", kind, origin, damage if lethal else 0.0, 0.0, 0 if lethal else tags, m)
		hit.location = place
		player_hit.emit(hit)
	_report_crime(m, crime)


## Member `m`'s crime, witnessed by the police or not: never the player's stars.
func _report_crime(m: GangMember, kind: String) -> void:
	if wanted == null:
		return
	if wanted.report_other(kind, m.global_position) and police != null and bool(config.get("officers_fight_gang", true)):
		police.engage_gang(m)


## ---- cats (add-story-pack: the clean Alley Cats) ----


## Poses the rig as before; a cat also plays the clip for its movement, unless a one-shot
## (Pounce, Flinch, Leap) is still on.
func _animate(m: GangMember, delta: float, speed: float) -> void:
	m.rig.advance(delta, speed)
	if m.animal == null:
		return
	if m.clip_hold_t > 0.0:
		m.clip_hold_t -= delta
		return
	var clip := "Run" if speed > 2.5 else ("Walk" if speed > 0.1 else ("Sit" if m.sit_at != Vector3.INF else "Idle"))
	if m.animal.clip != clip:
		m.animal.play(clip)


func _one_shot(m: GangMember, clip: String, hold_s: float) -> void:
	m.animal.play(clip, 0.05)
	m.clip_hold_t = hold_s


## A cat's attack: it pounces between the target's legs. The local player tumbles (`tripped`)
## and it counts as a tag, as paint does: no damage, and no crime to report. After a trip the
## player can't be tripped again for `trip_immunity_s`, so a crew of cats can't keep them down.
func _trip(m: GangMember, target: Node3D) -> void:
	_one_shot(m, "Pounce", float((config.get("cat", {}) as Dictionary).get("pounce_hold_s", 0.8)))
	var driving := target != null and target.has_method("is_driving") and bool(target.call("is_driving"))
	if _clock < _trip_immune_until:
		return  # the pounce misses: the player is still getting up, or just did
	if targets.size() > 0 and target == targets[0] and not driving:  # nobody trips over a car
		_trip_immune_until = _clock + float((config.get("cat", {}) as Dictionary).get("trip_immunity_s", 3.0))
		tags += 1
		tagged.emit(tags)
		var hit := PlayerHit.new("gang", "fist", m.global_position, 0.0, 0.0, tags, m)
		hit.location = "legs"
		player_hit.emit(hit)
		tripped.emit(target.global_position)


## Paint or water never lands on a cat: it flinches and dodges sideways. After
## `dodges_before_sitting` dodges it runs to the turf's edge and sits there, out of the fight.
func _dodge(m: GangMember, from: Vector3) -> void:
	var cat_cfg: Dictionary = config.get("cat", {})
	var hold := float(cat_cfg.get("flinch_hold_s", 0.4))
	m.dodges += 1
	_one_shot(m, "Flinch", hold)
	m.cooldown = maxf(m.cooldown, hold + 0.3)
	var away := m.global_position - from
	away.y = 0.0
	# Each hop its own: either side, a little forward or back, a varied length (a crew dodging as
	# one looks like one cat).
	var side := Vector3(-away.z, 0.0, away.x).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
	side = side.rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6)) * _rng.randf_range(0.7, 1.35)
	var space := m.get_world_3d().direct_space_state if m.is_inside_tree() else null
	m.global_position += FootBlock.clip(space, m.global_position, side * float(cat_cfg.get("dodge_m", 1.4)),
		float(cat_cfg.get("body_radius_m", 0.2)), _walk_exclude())  # never into a wall
	if m.dodges >= int(cat_cfg.get("dodges_before_sitting", 3)):
		_sit_out(m)


## The cat leaves the fight for a spot on the turf's edge (the backup's edge point when there
## is one out of sight, else straight out from the turf's middle).
func _sit_out(m: GangMember) -> void:
	var edge := _edge_point(m.turf_index)
	if edge == Vector3.INF:
		var r := turfs[m.turf_index].bounds()
		var c := r.get_center()
		var out := Vector2(m.global_position.x, m.global_position.z) - c
		if out.is_zero_approx():
			out = Vector2.RIGHT
		var e := c + out.normalized() * maxf(r.size.x, r.size.y) * 0.5
		edge = Vector3(e.x, m.global_position.y, e.y)
	m.sit_at = edge
	m.sit_t = INF


func _step_sitting_out(m: GangMember, delta: float) -> void:
	if Vector2(m.global_position.x, m.global_position.z).distance_to(Vector2(m.sit_at.x, m.sit_at.z)) > 0.8:
		_go_to(m, m.sit_at, float((config.get("cat", {}) as Dictionary).get("run_mps", 3.6)), delta)
		return
	_animate(m, delta, 0.0)
	m.sit_t -= delta
	if m.sit_t <= 0.0:  # a startled cat has paused long enough: back to the turf, and the fight
		m.sit_at = Vector3.INF
		m.sit_t = INF
		m.goal = Vector3.INF
		_set_state(m, _member_state_for(int(_crews[m.turf_index]["state"])))


## Something burst at `at` (a paint balloon, once there are thrown weapons): every cat within
## `startle_m` leaps away from it to a spot `startle_leap_m` off, pauses `startle_pause_s` and
## comes back. Returns how many cats it startled. People are not startled.
func startle(at: Vector3, radius: float = -1.0) -> int:
	if mirror:
		return 0
	var cat_cfg: Dictionary = config.get("cat", {})
	if radius < 0.0:
		radius = float(cat_cfg.get("startle_m", 6.0))
	var n := 0
	for m in members:
		if m.animal == null or m.in_car or not m.in_fight():
			continue
		var away := m.global_position - at
		away.y = 0.0
		if away.length() > radius:
			continue
		if away.is_zero_approx():
			away = Vector3.RIGHT.rotated(Vector3.UP, float(m.seed))
		_one_shot(m, "Leap", _rng.randf_range(0.55, 0.85))
		var dir := away.normalized().rotated(Vector3.UP, _rng.randf_range(-0.7, 0.7))
		m.sit_at = at + dir * float(cat_cfg.get("startle_leap_m", 8.0)) * _rng.randf_range(0.75, 1.25)
		m.sit_t = float(cat_cfg.get("startle_pause_s", 4.0)) * _rng.randf_range(0.7, 1.3)
		n += 1
	return n


## ---- hits on members ----


## True while `m` is still in the fight.
func in_fight(m: GangMember) -> bool:
	return is_instance_valid(m) and members.has(m) and m.in_fight()


## A weapon `w` hit member `m` at `pos`, fired from `from`: "stagger", "down", "tagged" or ""
## (not in the fight). A guest forwards the hit to the host. The crew goes to attack at once.
func hit_member(m: GangMember, w: Dictionary, pos: Vector3, from: Vector3, cue: PersonHit = null) -> String:
	if mirror:
		if on_guest_hit.is_valid():
			on_guest_hit.call(m.turf_index, m.seed, str(w.get("id", "")), pos, from)
		return "sent"
	if not in_fight(m):
		return ""
	if m.animal != null:  # a cat dodges; the crew still turns on whoever threw it
		var cs := int(_crews[m.turf_index]["state"])
		if cs != Crew.FLEE and cs != Crew.REGROUP:
			_set_crew(m.turf_index, Crew.ATTACK)
		_dodge(m, from)
		return "dodged"
	var kind := str(w.get("impact", ""))
	var key := "kick" if str(w.get("move", "")) == "kick" else kind
	var crew := _crews[m.turf_index]
	if int(crew["state"]) != Crew.FLEE and int(crew["state"]) != Crew.REGROUP:
		_set_crew(m.turf_index, Crew.ATTACK)
	if kind == "fist" and not ContentMode.flag("violence"):
		_stagger(m, from)
		return "stagger"
	if _clock - m.last_hit > float(config.get("recover_s", 3.0)):
		m.hp = m.toughness
	var damage: float = float((config.get("damage", {}) as Dictionary).get(key, config.get("default_damage", 34.0)))
	# Where it landed (add-hit-locations-and-cover): a head shot downs an ordinary member at once.
	var tall := float(config.get("body_height_m", 1.8)) * float(m.rig.profile.get("height", 1.0)) if m.rig != null else float(config.get("body_height_m", 1.8))
	var place := HitLocation.of(m.global_position, pos, tall)
	if HitLocation.scales(w):
		damage *= HitLocation.multiplier(place)
	m.hp -= damage
	if cue != null:
		cue.location = place
	if cue != null and kind != "paint" and m.toughness > 0.0:
		cue.damage_fraction = damage / m.toughness
	m.last_hit = _clock
	if m.hp > 0.0:
		_stagger(m, from)
		return "stagger"
	var at := m.global_position
	var result := "tagged"
	if outcome() == "tag_out":
		_tag_out(m)
	else:
		var push := pos - from
		push.y = 0.0
		push = push.normalized() * float(config.get("down_push", 350.0)) + Vector3.UP * 50.0
		_knock_down(m, push, pos)
		result = "down"
	member_down.emit(at)
	return result


## A vehicle moving at `velocity`, closing on member `m` at `closing` m/s (its full speed when
## < 0), struck them (add-car-strikes-on-foot): thrown as a pedestrian is (or tagged out where the
## tone has no violence) when it closes faster than `strike_mps`, a stagger below it; the throw
## carries the full velocity. The car is bumped back; a target's car sets the crew on them. A
## guest forwards their own car's strike to the host, which applies it with `by_guest` (the
## guest's car is not here) and answers the guest with the result (WorldSync). A member riding
## the faction car is never struck. Returns "stagger", "down", "tagged", "sent" or "".
func strike_member(m: GangMember, vehicle: Node3D, velocity: Vector3, closing: float = -1.0, by_guest: bool = false) -> String:
	if not is_instance_valid(m) or m.in_car:
		return ""
	if closing < 0.0:
		closing = velocity.length()
	if mirror:
		if on_guest_strike.is_valid() and _driven_by_target(vehicle):
			on_guest_strike.call(m.seed, velocity, closing)
			return "sent"
		return ""
	if not in_fight(m):
		return ""
	if m.animal != null:  # a cat leaps clear of a car and doesn't come back
		_one_shot(m, "Leap", 0.7)
		_sit_out(m)
		return "leapt"
	# The crew turns on a driver it can fight: one of its targets. A guest is not one yet (the
	# crews fight only the host's player in co-op, add-coop-multiplayer 6.9), so a guest's
	# strike (`by_guest`) does not send them at the host.
	var crew := _crews[m.turf_index]
	if _driven_by_target(vehicle) and int(crew["state"]) != Crew.FLEE and int(crew["state"]) != Crew.REGROUP:
		_set_crew(m.turf_index, Crew.ATTACK)
	var result := ""
	var at := m.global_position
	# Their own gang's car only ever makes them step aside, never throws them (on the Deck it drove
	# through its crew at home and pushed two of them down the street).
	var own_car := vehicle != null and vehicle.has_meta("faction") and str(vehicle.get_meta("faction")) == m.faction_id
	if own_car or closing < float(config.get("strike_mps", 5.0)):
		if m.stagger_t > 0.0:
			return ""  # still reeling from the last nudge: a car leaning on them doesn't stack staggers
		_stagger(m, VehicleSensor.aside_from(at, vehicle, velocity))  # out of the car's path, not ahead of it
		result = "stagger"
	else:
		if outcome() == "tag_out":
			_tag_out(m)
			result = "tagged"
		else:
			var throw := velocity * float(config.get("strike_transfer", 0.9)) + Vector3.UP * float(config.get("strike_lift_mps", 1.5))
			_knock_down(m, throw * float(config.get("strike_mass_kg", 75.0)), at + Vector3.UP * 0.9)
			result = "down"
		if vehicle is VehicleBody3D:
			(vehicle as VehicleBody3D).apply_central_impulse(-velocity.normalized() * float(config.get("strike_car_impulse_ns", 2000.0)))
		member_down.emit(at)
	PlayLog.event("person_struck", {"tone": ContentMode.current, "target_kind": "gang", "outcome": result,
		"closing_mps": snappedf(closing, 0.1), "by_player": not by_guest and _driven_by_target(vehicle)}, at)
	member_struck.emit(m, vehicle, result)
	return result


## True when `vehicle` is driven by one of the targets (the players).
func _driven_by_target(vehicle: Node3D) -> bool:
	for t in targets:
		if is_instance_valid(t) and t.get("vehicle") == vehicle and t.has_method("is_driving") and t.is_driving():
			return true
	return false


## What happens to a beaten member, from the mode data (`outcomes.gang`); a tone without
## violence never knocks down.
static func outcome() -> String:
	var o := ContentMode.outcome("gang", "knock_down")
	return o if o == "tag_out" or ContentMode.flag("violence") else "tag_out"


## A hit rocks member `m` back from `from`, stopping at a wall or vehicle like a step does: an
## unchecked push near a wall put them inside it, and a walker already inside may walk out the
## far side (#290).
func _stagger(m: GangMember, from: Vector3) -> void:
	var away := m.global_position - from
	away.y = 0.0
	if away.length() > 0.01:
		var push := away.normalized() * float(config.get("stagger_push_m", 0.5))
		var space := m.get_world_3d().direct_space_state if m.is_inside_tree() else null
		m.global_position += FootBlock.clip(space, m.global_position, push, float(config.get("body_radius_m", 0.32)), _walk_exclude())
	m.stagger_t = float(config.get("stagger_s", 0.5))
	_hold_pose(m, PoliceManager.stagger_pose(), {})


func _step_stagger(m: GangMember, delta: float) -> bool:
	if m.stagger_t <= 0.0:
		return false
	m.stagger_t -= delta
	if m.stagger_t <= 0.0:
		_release_pose(m)
		if m.state == GangMember.State.ALERT:
			_hold_pose(m, _hand_up_pose(), {})
	return true


func _knock_down(m: GangMember, impulse: Vector3, point: Vector3) -> void:
	_leave_fight(m, GangMember.State.DOWN)
	var rd := CharacterRagdoll.new()
	rd.name = "Ragdoll"
	m.add_child(rd)
	rd.begin(m.rig.profile, m.rig.global_transform, m.rig.phase, m.rig.amount)
	rd.apply_impulse(impulse, point, float(config.get("down_spread", 0.6)))
	m.rig.visible = false
	m.ragdoll = rd
	m.state_t = 0.0


func _tag_out(m: GangMember) -> void:
	_leave_fight(m, GangMember.State.TAGGED)
	m.rig.position.y = -float(config.get("sit_drop_m", 0.72)) * float(m.rig.profile.get("height", 1.0))
	_hold_pose(m, PoliceManager.hands_up_pose(), PoliceManager.sit_pose())
	m.state_t = 0.0


func _leave_fight(m: GangMember, state: int) -> void:
	members.erase(m)
	downed.append(m)
	m.state = state
	m.stagger_t = 0.0
	if m.body != null:
		m.body.disable()
	if m.held != null:
		m.held.set_weapon({})
		m.held.aiming = false
	_call_backup(m.turf_index, m.leader)


func _step_out_of_action(m: GangMember, delta: float) -> void:
	if not is_instance_valid(m):
		downed.erase(m)
		return
	m.state_t += delta
	match m.state:
		GangMember.State.DOWN:
			if m.state_t >= float(config.get("down_settle_s", 3.0)) and m.ragdoll != null and not m.ragdoll.is_settled():
				m.ragdoll.settle()
			# The body goes once nobody can see it (update-gang-backup), or at the long limit.
			if (m.state_t >= float(_backup("body_clear_s", 12.0)) and not _seen(_body_at(m))) or m.state_t >= float(_backup("body_limit_s", 180.0)):
				downed.erase(m)
				m.queue_free()
		GangMember.State.TAGGED:
			if m.state_t >= float(config.get("tag_out_s", 8.0)):
				m.rig.position.y = 0.0
				_release_pose(m)
				m.state = GangMember.State.RETURNING
				m.state_t = 0.0
		GangMember.State.RETURNING:
			var h := _home_of(m.turf_index)
			var back := m.global_position.distance_to(h) <= 3.0 or m.state_t > 30.0
			if back and (not _seen(m.global_position) or m.state_t >= float(_backup("body_limit_s", 180.0))):
				downed.erase(m)
				m.queue_free()  # home and out of sight: gone without a blink
			elif not back:
				_go_to(m, h, float(config.get("patrol_speed_mps", 1.4)), delta)


func _step_respawns(delta: float) -> void:
	for i in range(turfs.size()):
		var c := _crews[i]
		var due: Array = []
		for r: Dictionary in c["respawns"]:
			r["t"] = float(r["t"]) - delta
			if float(r["t"]) <= 0.0:
				due.append(r)
		for r: Dictionary in due:
			if _arrive(i, bool(r["leader"])):
				(c["respawns"] as Array).erase(r)
			else:
				r["t"] = float(_backup("retry_s", 2.0))  # nowhere out of sight yet: try again shortly


## ---- backup (update-gang-backup) ----


func _backup(key: String, fallback: Variant) -> Variant:
	return (config.get("backup", {}) as Dictionary).get(key, fallback)


func _reserve_max(i: int) -> int:
	var f := faction(turfs[i].faction)
	return int((f.get("crew", {}) as Dictionary).get("reserve", _backup("reserve", 6)))


## Where the crew gathers, worked out once per turf (`home` walks the walk graph).
func _home_of(i: int) -> Vector3:
	var c := _crews[i]
	if (c["home"] as Vector3) == Vector3.INF:
		c["home"] = home(turfs[i])
	return c["home"]


## A downed member calls one replacement from the crew's reserve; an empty reserve sends nobody.
func _call_backup(i: int, leader: bool) -> void:
	var c := _crews[i]
	if int(c["reserve"]) <= 0:
		return
	c["reserve"] = int(c["reserve"]) - 1
	(c["respawns"] as Array).append({"t": float(tun(faction(turfs[i].faction), "respawn_s", 20.0)), "leader": leader})


func reserve(i: int) -> int:
	return int(_crews[i]["reserve"])


func cleared(i: int) -> bool:
	return float(_crews[i]["cleared_t"]) >= 0.0


## The crew's reserve, its slow refill, and a cleared turf, each step.
func _step_backup(i: int, inside: bool, delta: float) -> void:
	var c := _crews[i]
	if int(c["size"]) <= 0:
		return
	var standing := _crew_members(i, false).size()
	var pending := (c["respawns"] as Array).size()
	if cleared(i):
		c["cleared_t"] = float(c["cleared_t"]) + delta
		c["heat"] = 0.0
		if float(c["cleared_t"]) >= float(_backup("cleared_s", 300.0)):
			# Back after the configured time, arriving like any backup.
			c["cleared_t"] = -1.0
			c["reserve"] = _reserve_max(i)
			for k in range(int(c["size"])):
				(c["respawns"] as Array).append({"t": 0.0, "leader": k == 0})
		return
	if standing == 0 and pending == 0 and int(c["reserve"]) <= 0:
		c["cleared_t"] = 0.0
		c["heat"] = 0.0
		c["car_sent"] = false
		_set_crew(i, Crew.PATROL)
		PlayLog.event("turf_cleared", {"turf": turfs[i].id, "tone": ContentMode.current}, _home_of(i))
		return
	if int(c["state"]) == Crew.PATROL and not inside:
		c["refill_t"] = float(c["refill_t"]) + delta
		if float(c["refill_t"]) >= float(_backup("refill_s", 60.0)):
			c["refill_t"] = 0.0
			if standing + pending < int(c["size"]):
				(c["respawns"] as Array).append({"t": 0.0, "leader": not _has_leader(i)})
			elif int(c["reserve"]) < _reserve_max(i):
				c["reserve"] = int(c["reserve"]) + 1
	else:
		c["refill_t"] = 0.0


## Any player in the turf (the combat target is only the host's player; a co-op guest inside
## also stops the reserve refilling).
func _any_player_in(t: Turf) -> bool:
	var margin := float(config.get("turf_margin_m", 6.0))
	for v in _viewers():
		if v is Node3D and is_instance_valid(v) and t.contains((v as Node3D).global_position, margin):
			return true
	return false


func _has_leader(i: int) -> bool:
	for m in _crew_members(i, false):
		if m.leader:
			return true
	for r: Dictionary in _crews[i]["respawns"]:
		if bool(r["leader"]):
			return true
	return false


## One replacement arrives out of every player's sight: from a building entrance near the turf,
## else riding the crew's car in, else walking in from the turf's edge. False when nowhere is out
## of sight yet.
func _arrive(i: int, leader: bool) -> bool:
	var c := _crews[i]
	var f := faction(turfs[i].faction)
	var door := _backup_door(i)
	if door != Vector3.INF:
		_join(i, _make_member(f, i, leader, door, _take_seed()), "door")
		return true
	# Without a door, the crew's car brings them: it is seen arriving, so nobody appears from
	# nowhere. Another rider joins a car still on its way; a full car or the heat car on its way
	# means waiting for the next one.
	if graph != null and not graph.nodes.is_empty():
		var car: VehicleBody3D = c["car"]
		if car != null and is_instance_valid(car):
			if bool(car.get_meta("backup", false)):
				var riders: Array = car.get_meta("riders", [])
				if riders.size() < int(_backup("car_riders", 3)):
					riders.append(_board(_make_member(f, i, leader, car.global_position, _take_seed())))
					car.set_meta("riders", riders)
					return true
			return false
		var rider := _make_member(f, i, leader, _home_of(i), _take_seed())
		_board(rider)
		if _send_car(i, _nearest_target(), [rider]) != null:
			return true
		members.erase(rider)
		rider.queue_free()
	# No roads at all (a test map): walk in from the turf's edge, out of sight.
	var edge := _edge_point(i)
	if edge != Vector3.INF:
		_join(i, _make_member(f, i, leader, edge, _take_seed()), "walk")
		return true
	return false


## Where a downed member's body lies now: a thrown ragdoll moves away from where it was hit.
func _body_at(m: GangMember) -> Vector3:
	if m.ragdoll != null and m.ragdoll.active and not m.ragdoll.bones.is_empty() and is_instance_valid(m.ragdoll.bones[0]):
		return m.ragdoll.bones[0].global_position
	return m.global_position


func _take_seed() -> int:
	_next_seed += 1
	return _next_seed - 1


## A new member takes up what the crew is doing.
func _join(i: int, m: GangMember, via: String) -> void:
	_set_state(m, _member_state_for(int(_crews[i]["state"])))
	PlayLog.event("gang_backup", {"turf": turfs[i].id, "via": via, "tone": ContentMode.current}, m.global_position)


func _board(m: GangMember) -> GangMember:
	m.in_car = true
	m.visible = false
	m.body.disable()
	return m


## A building entrance within `door_m` of the turf, out of every player's sight and at least
## `min_player_m` from them, nearest the crew's home; INF when none.
func _backup_door(i: int) -> Vector3:
	var t := turfs[i]
	var h := _home_of(i)
	var best := Vector3.INF
	for d in doors:
		if not t.contains(d, float(_backup("door_m", 30.0))):
			continue
		if best != Vector3.INF and d.distance_to(h) >= best.distance_to(h):
			continue
		if _far_from_players(d) and not _seen(d):
			best = d
	return best


## A point on or near the turf's edge (walk-graph points when the pack has them) out of sight and
## away from the players, nearest the crew's home; INF when none.
func _edge_point(i: int) -> Vector3:
	var t := turfs[i]
	var h := _home_of(i)
	var points: Array[Vector3] = []
	var r := t.bounds()
	if walk != null:
		for p in walk.paths_near(h, maxf(r.size.x, r.size.y) * 0.5 + float(_backup("door_m", 30.0))):
			for q in p.points:
				# In a band along the edge: just outside it (within door_m) or just inside it
				# (within edge_band_m), never deep in the turf near the crew's home.
				var edge := t.distance_to_edge(Vector2(q.x, q.z))
				var inside := t.contains(q)
				if (inside and edge <= float(_backup("edge_band_m", 8.0))) or (not inside and edge <= float(_backup("door_m", 30.0))):
					points.append(q)
	if points.is_empty():
		for k in range(8):
			var a := TAU * float(k) / 8.0
			var e := Vector2(r.get_center().x + cos(a) * r.size.x * 0.5, r.get_center().y + sin(a) * r.size.y * 0.5)
			points.append(Vector3(e.x, _ground_y(Vector3(e.x, t.ground_y, e.y), t.ground_y), e.y))
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(h) < b.distance_squared_to(h))
	for p in points:
		if _far_from_players(p) and not _seen(p):
			return p
	return Vector3.INF


func _viewers() -> Array:
	var out: Array = targets.duplicate()
	for p in PlayerSight.remote_players():
		if not out.has(p):
			out.append(p)
	return out


func _nearest_player_m(p: Vector3) -> float:
	var best := INF
	for v in _viewers():
		if v is Node3D and is_instance_valid(v):
			best = minf(best, (v as Node3D).global_position.distance_to(p))
	return best


func _far_from_players(p: Vector3) -> bool:
	return _nearest_player_m(p) >= float(_backup("min_player_m", 25.0))


## Whether any player can see `p` (PlayerSight): the local camera, and remote players' eyes.
func _seen(p: Vector3) -> bool:
	if holder == null or not holder.is_inside_tree():
		return false
	var camera := holder.get_viewport().get_camera_3d()
	return PlayerSight.sees(holder.get_world_3d().direct_space_state, p, camera, PlayerSight.remote_players(), float(_backup("sight_far_m", 220.0)))


## Where a car starts: a road node between `car_start_min_m` and `car_start_max_m` from the nearest
## player and out of sight, nearest the turf; else the road node nearest the turf centre (within
## 400 m); INF without roads.
func _car_start(i: int) -> Vector3:
	if graph == null or graph.nodes.is_empty():
		return Vector3.INF
	var t := turfs[i]
	var centre := Vector3(t.centre.x, t.ground_y, t.centre.y)
	var lo := float(_backup("car_start_min_m", 90.0))
	var hi := float(_backup("car_start_max_m", 320.0))
	var candidates: Array = []
	var nearest := Vector3.INF
	for n: RoadGraph.RoadNode in graph.nodes.values():
		var d := Vector2(n.position.x, n.position.z).distance_to(t.centre)
		if d <= 400.0 and (nearest == Vector3.INF or d < Vector2(nearest.x, nearest.z).distance_to(t.centre)):
			nearest = n.position
		var dp := _nearest_player_m(n.position)
		if dp >= lo and dp <= hi:
			candidates.append([n.position.distance_squared_to(centre), n.position])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for k in range(mini(candidates.size(), 24)):
		if not _seen(candidates[k][1]):
			return candidates[k][1]
	# Nowhere out of sight and away from the players: no car (the backup walks in or waits). With
	# no players at all (nobody to see it) the old start, the road nearest the turf, will do.
	return nearest if _viewers().is_empty() else Vector3.INF


## ---- the faction car ----


## Full heat: the leader (or the first standing member) drives the faction car at the player
## once; it stops near them and the riders get out and attack.
func _send_car(i: int, target: Node3D, backup_riders: Array = []) -> VehicleBody3D:
	var c := _crews[i]
	if c["car"] != null or graph == null or graph.nodes.is_empty():
		return null
	var t := turfs[i]
	var f := faction(t.faction)
	# It comes in from a road out of every player's sight (update-gang-backup), not the nearest
	# node to the turf, which can be in plain view.
	var start := _car_start(i)
	if start == Vector3.INF:
		return null
	var car: VehicleBody3D = CAR_SCENE.instantiate()
	var spec: Dictionary = f.get("car", {})
	car.set("vehicle_id", str(spec.get("catalogue_id", "sedan")))
	holder.add_child(car)
	var col: Array = spec.get("colour", [0.1, 0.1, 0.12])
	car.call("set_body_color", Color(float(col[0]), float(col[1]), float(col[2])))
	car.global_position = start + Vector3.UP * 0.6
	var toward := target.global_position if target != null else _home_of(i)
	if Vector2(toward.x - start.x, toward.z - start.z).length() > 0.1:
		car.look_at(Vector3(toward.x, car.global_position.y, toward.z), Vector3.UP)
	car.set_meta("faction", t.faction)
	var riders: Array[GangMember] = []
	if backup_riders.is_empty():
		for m in _crew_members(i):
			if m.leader or riders.size() < 2:
				if riders.size() < 2:
					riders.append(m)
		for m in riders:
			_board(m)
	else:
		for m in backup_riders:
			riders.append(m)
		car.set_meta("backup", true)
	for m in riders:
		m.global_position = car.global_position
	car.set_meta("riders", riders)
	c["car"] = car
	c["car_t"] = 0.0
	car.set_meta("plan", {})  # each car keeps its own route plan
	car_sent.emit(car)
	return car


func _step_car(target: Node3D, delta: float) -> void:
	# Cars that have let their riders out stay parked until the player is far off and nobody sees
	# them go; the crew can send another meanwhile.
	for car in _parked_cars.duplicate():
		if not is_instance_valid(car):
			_parked_cars.erase(car)
			continue
		var far: bool = target == null or car.global_position.distance_to(target.global_position) > float(config.get("car_despawn_m", 220.0))
		if far and not _seen(car.global_position):
			_parked_cars.erase(car)
			car.queue_free()
	for i in range(turfs.size()):
		var c := _crews[i]
		var car: VehicleBody3D = c["car"]
		if car == null:
			continue
		if not is_instance_valid(car):
			c["car"] = null
			continue
		c["car_t"] = float(c["car_t"]) + delta
		# The heat car goes for the player; backup goes for the player while the crew fights them,
		# else to the crew's home.
		var chase := target != null and (not bool(car.get_meta("backup", false)) or int(c["state"]) == Crew.ATTACK)
		var goal := target.global_position if chase else _home_of(i)
		# By the tone (PursuitApproach): a player at the wheel is rammed and pinned; one on foot is
		# stopped short of where the tone stops short, and driven at where it runs them down.
		var stop_short := not chase or PursuitApproach.stops_short(PursuitApproach.is_driving(target))
		var arrive_m := float(config.get("car_arrive_m", 9.0)) if stop_short else float(config.get("car_ram_m", 3.5))
		var d := car.global_position.distance_to(goal)
		if (d <= arrive_m + 1.0 and (not stop_short or absf(float(car.call("speed_kph"))) < 8.0)) or float(c["car_t"]) > CAR_TIMEOUT_S:
			_car_arrives(i, car)
			continue
		_drive(car, goal, delta, stop_short)


func _drive(car: VehicleBody3D, goal: Vector3, delta: float, stop_short: bool = false) -> void:
	var d := car.global_position.distance_to(goal)
	var aim := goal
	if d > 35.0 and graph != null:
		var plan: Dictionary = car.get_meta("plan", {})
		var age := float(plan.get("age", REPLAN_S)) + delta
		if age >= REPLAN_S:
			var pts := RoadRoute.find(graph, car.global_position, goal)
			var nearest := 0
			for k in range(pts.size()):
				if car.global_position.distance_to(pts[k]) < car.global_position.distance_to(pts[nearest]):
					nearest = k
			plan = {"points": pts, "i": mini(nearest + 1, maxi(pts.size() - 1, 0)), "age": 0.0}
		else:
			plan["age"] = age
		var pts: PackedVector3Array = plan.get("points", PackedVector3Array())
		var k := int(plan.get("i", 0))
		while k < pts.size() - 1 and car.global_position.distance_to(pts[k]) < 8.0:
			k += 1
		plan["i"] = k
		car.set_meta("plan", plan)
		if not pts.is_empty():
			aim = pts[k]
	var stop_m := float(config.get("car_arrive_m", 9.0))
	if stop_short and d <= 35.0:
		aim = PursuitApproach.beside(car.global_position, goal, stop_m, float(config.get("car_stop_side_m", 3.0)))
	var local := car.to_local(aim)
	var angle := atan2(-local.x, -local.z)
	car.set("override_steer", clampf(angle * STEER_GAIN, -1.0, 1.0))
	var speed := float(car.call("speed_kph"))
	var limit := 80.0
	if d <= 35.0:
		limit = PursuitApproach.stop_short_limit(d, stop_m, 60.0) if stop_short else 50.0  # slowing to stop, or ramming
	if stop_short and d <= stop_m + 1.0:
		car.set("override_throttle", 0.0)
		car.set("override_hold", true)
		return
	car.set("override_throttle", 1.0 if speed < limit else 0.0)
	car.set("override_hold", false)
	if stop_short and d <= 35.0 and speed > limit + 5.0:
		car.set("override_brake", 1.0)  # slow to the falling limit, don't coast past it


func _car_arrives(i: int, car: VehicleBody3D) -> void:
	car.set("override_throttle", 0.0)
	car.set("override_steer", 0.0)
	car.set("override_hold", true)
	car.set_meta("arrived", true)
	_crews[i]["car"] = null
	_parked_cars.append(car)
	var riders: Array = car.get_meta("riders", [])
	var k := 0
	for m in riders:
		if not is_instance_valid(m):
			continue
		m.in_car = false
		m.visible = true
		if m.in_fight():
			m.body.enable()
		m.global_position = car.global_position + car.global_basis.x * (2.2 if k % 2 == 0 else -2.2) + Vector3.DOWN * 0.6
		k += 1
	if bool(car.get_meta("backup", false)):
		# Backup joins whatever the crew is doing.
		for m in riders:
			if is_instance_valid(m):
				_set_state(m, _member_state_for(int(_crews[i]["state"])))
		PlayLog.event("gang_backup", {"turf": turfs[i].id, "via": "car", "tone": ContentMode.current}, car.global_position)
	else:
		_set_crew(i, Crew.ATTACK)


## ---- poses ----


func _hold_pose(m: GangMember, arms: Dictionary, legs: Dictionary) -> void:
	if m.held != null:
		m.held.process_mode = Node.PROCESS_MODE_DISABLED
	m.rig.bone_override = arms
	m.rig.override_weight = 1.0 if not arms.is_empty() else 0.0
	m.rig.leg_override = legs
	m.rig.leg_weight = 1.0 if not legs.is_empty() else 0.0
	m.rig.repose()


func _release_pose(m: GangMember) -> void:
	m.rig.override_weight = 0.0
	m.rig.leg_weight = 0.0
	m.rig.repose()
	if m.held != null:
		m.held.process_mode = Node.PROCESS_MODE_INHERIT


## The warning: one arm up, palm out.
static func _hand_up_pose() -> Dictionary:
	return {
		"upper_arm_r": Quaternion(Vector3.RIGHT, 2.6),
		"forearm_r": Quaternion(Vector3.RIGHT, 0.3),
	}


## ---- co-op ----


## Members near `around` as floats: turf, faction, seed, leader, x, y, z, yaw, state, in_car.
func snapshot(around: Vector3, radius: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for m in members + downed:
		if not is_instance_valid(m) or m.global_position.distance_to(around) > radius:
			continue
		var fwd := -m.global_basis.z
		out.append_array(PackedFloat32Array([float(m.turf_index), float(m.faction_index), float(m.seed), 1.0 if m.leader else 0.0, m.global_position.x, m.global_position.y, m.global_position.z, atan2(fwd.x, fwd.z), float(m.state), float((1 if m.in_car else 0) | (2 if m.sit_at != Vector3.INF and m.sit_at.is_finite() else 0))]))
	return out


## Guest: builds or moves replicas from the host's snapshot and poses them by state.
func apply_snapshot(data: PackedFloat32Array) -> void:
	var seen := {}
	var k := 0
	while k + SNAPSHOT_STRIDE <= data.size():
		var turf_i := int(data[k])
		var seed := int(data[k + 2])
		seen[seed] = true
		var m := _replica(seed)
		if m == null:
			var f := factions[clampi(int(data[k + 1]), 0, maxi(factions.size() - 1, 0))] if not factions.is_empty() else {}
			if f.is_empty() or turf_i >= turfs.size():
				k += SNAPSHOT_STRIDE
				continue
			m = _make_member(f, turf_i, data[k + 3] > 0.5, Vector3(data[k + 4], data[k + 5], data[k + 6]), seed)
		var pos := Vector3(data[k + 4], data[k + 5], data[k + 6])
		var moved := pos.distance_to(m.global_position)
		m.global_position = pos
		var yaw := data[k + 7]
		m.global_basis = Basis(Vector3.UP, yaw + PI)
		var state := int(data[k + 8])
		if state != m.state:
			m.state = state
			_present_state(m)
		var flags := int(data[k + 9])  # 1: riding the car; 2: a cat sitting out
		m.in_car = flags & 1 != 0
		m.visible = not m.in_car
		if m.animal != null:
			m.sit_at = pos if flags & 2 != 0 else Vector3.INF
		_animate(m, 1.0 / 15.0, moved * 15.0)
		k += SNAPSHOT_STRIDE
	for m in members.duplicate():
		if not seen.has(m.seed):
			members.erase(m)
			m.queue_free()


func _replica(seed: int) -> GangMember:
	for m in members:
		if m.seed == seed:
			return m
	return null


## The member with `seed` (the host, on a guest's hit report).
func member_by_seed(seed: int) -> GangMember:
	return _replica(seed)


## A ground height at `p`: a ray down on the world layer, else `fallback`.
func _ground_y(p: Vector3, fallback: float) -> float:
	# The heightmap first: it is there before any chunk is built, which a crew a kilometre
	# from the spawn needs (the crew once stood 60 m underground on the Deck because the
	# raycast below found nothing at load). The ray then refines it where collision exists.
	var base := fallback
	if ground.is_valid():
		var h: float = ground.call(p.x, p.z)
		if not is_nan(h):
			base = h
	if holder == null or not holder.is_inside_tree():
		return base
	# Refine only within a few metres of that height: a ray from 60 m up found the viaduct deck
	# over the turf instead of the street under it.
	var window := 3.0 if ground.is_valid() else 60.0
	# Ground only: a car (or the player) standing there is not a floor to spawn on.
	var res := FootGround.probe(holder.get_world_3d().direct_space_state, Vector3(p.x, base, p.z), window, window)
	return float((res["position"] as Vector3).y) if not res.is_empty() else base


## Everything off the ground (a new pack, tests).
func reset() -> void:
	for m in members + downed:
		if is_instance_valid(m):
			m.queue_free()
	members = []
	downed = []
	for c in _crews:
		if c["car"] != null and is_instance_valid(c["car"]):
			(c["car"] as Node).queue_free()
	for car in _parked_cars:
		if is_instance_valid(car):
			car.queue_free()
	_parked_cars = []
	_crews = []
	turfs = []
	tags = 0
