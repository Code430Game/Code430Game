class_name MissionState
extends RefCounted
## One mission's progress (add-story-pack) and the rules that move it on, kept apart from the
## scene so tests drive it with a hand-made MissionWorld. The host owns it in co-op; `to_dict`
## is what it sends.

const PICKUP_M := 2.5  # reach for a dropped item
const ABANDON_GRACE_S := 30.0  # this long beyond `abandon_radius_m` and the mission fails

enum Phase { IDLE, ACTIVE, SUCCEEDED, FAILED }

var mission: Mission
var phase: Phase = Phase.IDLE
var step: int = 0
var holder: int = 0  # peer carrying the item; 0: nobody
var item_at: Vector3 = Vector3.INF  # where the item lies when nobody carries it
var elapsed: float = 0.0
var step_t: float = 0.0  # survive_until timer, follow clock
var abandon_t: float = 0.0
var follow_id: Variant = null
var fail_reason: String = ""


func _init(m: Mission = null) -> void:
	mission = m


func active() -> bool:
	return phase == Phase.ACTIVE


## The peer who accepted: they carry the item unless it must be grabbed first.
func start(peer: int) -> void:
	phase = Phase.ACTIVE
	step = 0
	elapsed = 0.0
	abandon_t = 0.0
	fail_reason = ""
	item_at = Vector3.INF
	holder = 0 if mission.grab_index() >= 0 else peer
	_enter_step()


func deadline_left() -> float:
	return maxf(mission.deadline_s - elapsed, 0.0) if mission.deadline_s > 0.0 else -1.0


## Advances by one tick. Returns what happened, in order: dictionaries with `event` one of
## "advanced", "picked", "dropped", "succeeded", "failed" (with `reason`), plus `peer` / `at`.
func tick(world: MissionWorld, delta: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if phase != Phase.ACTIVE:
		return out
	elapsed += delta
	# Busted or downed: the carrier drops the item where they fell; everyone at once fails it
	if not world.caught.is_empty():
		if world.caught.has(holder):
			item_at = world.pos(holder)
			out.append({"event": "dropped", "peer": holder, "at": item_at})
			holder = 0
		var everyone := not world.peers().is_empty()
		for p: int in world.peers():
			if not world.caught.has(p):
				everyone = false
		if everyone:
			return out + _fail("caught")
	# Tripped by a cat: the item flies a few metres; it's no catch, so nothing fails
	if holder != 0 and world.tripped.has(holder):
		item_at = world.tripped[holder]
		out.append({"event": "dropped", "peer": holder, "at": item_at})
		holder = 0
	# A dropped item is picked up again by anyone in reach
	var g := mission.grab_index()
	if holder == 0 and item_at != Vector3.INF and (g < 0 or step > g):
		var p := _peer_in_reach(world, Vector2(item_at.x, item_at.z), PICKUP_M, true)
		if p != 0:
			holder = p
			item_at = Vector3.INF
			out.append({"event": "picked", "peer": p})
	if mission.deadline_s > 0.0 and elapsed >= mission.deadline_s:
		return out + _fail("deadline")
	if _abandoned(world, delta):
		return out + _fail("abandoned")
	if _step_done(world, delta, out):
		step += 1
		if step >= mission.objectives.size():
			phase = Phase.SUCCEEDED
			holder = 0
			item_at = Vector3.INF
			out.append({"event": "succeeded"})
		else:
			_enter_step()
			out.append({"event": "advanced", "step": step})
	return out


func _fail(reason: String) -> Array[Dictionary]:
	phase = Phase.FAILED
	fail_reason = reason
	holder = 0
	item_at = Vector3.INF
	return [{"event": "failed", "reason": reason}]


func _enter_step() -> void:
	step_t = 0.0
	follow_id = null
	var o := mission.objectives[step]
	if o.get("type") == "grab":
		var t := mission.target(step)
		item_at = Vector3(t.x, 0.0, t.y)
		holder = 0  # each grab places its own item; a later grab is not already in hand


func _step_done(world: MissionWorld, delta: float, out: Array[Dictionary]) -> bool:
	var o := mission.objectives[step]
	var t := mission.target(step)
	var r := float(o.get("radius_m", 0.0))
	match str(o.get("type")):
		"go_to":
			return _peer_in_reach(world, t, r, false) != 0
		"deliver":
			return holder != 0 and _xz(world.pos(holder)).distance_to(t) <= r
		"enter_vehicle":
			if holder != 0:
				return bool(world.driving.get(holder, false))
			for p: int in world.peers():
				if world.driving.get(p, false):
					return true
			return false
		"survive_until":
			step_t += delta
			return step_t >= float(o.get("s", 0.0))
		"follow":
			return _follow(world, o, delta)
		"grab":
			# Where the item lies: its spot, or where it was dropped or placed since.
			var at := t if item_at == Vector3.INF else Vector2(item_at.x, item_at.z)
			var p := _peer_in_reach(world, at, r, true)
			if p != 0:
				holder = p
				item_at = Vector3.INF
				out.append({"event": "picked", "peer": p})
				return true
			return false
		"escape":
			if holder == 0:
				return false
			var at := world.pos(holder)
			return int(world.stars.get(holder, 0)) == 0 and float(world.heat.get(holder, 0.0)) <= 0.01 and not bool(world.in_turf.call(at))
	return false


func _follow(world: MissionWorld, o: Dictionary, delta: float) -> bool:
	var keep := float(o.get("keep_within_m", 20.0))
	if follow_id == null or not world.traffic.has(follow_id):
		follow_id = null
		step_t = 0.0  # the agent was lost: time with it doesn't carry to another
		var kind := str(o.get("target", "nearest_traffic"))
		var best := INF
		for p: int in world.peers():
			for aid: Variant in world.traffic:
				if kind != "nearest_traffic" and str(world.traffic_kind.get(aid, "")) != kind:
					continue
				var d: float = world.pos(p).distance_to(world.traffic[aid])
				if d < best:
					best = d
					follow_id = aid
		if follow_id == null:
			return false
	var near := false
	for p: int in world.peers():
		if world.pos(p).distance_to(world.traffic[follow_id]) <= keep:
			near = true
	step_t = step_t + delta if near else 0.0
	return step_t >= float(o.get("for_s", 0.0))


func _abandoned(world: MissionWorld, delta: float) -> bool:
	if mission.abandon_radius_m <= 0.0:
		return false
	var t := mission.target(step)
	if t == Vector2.INF:
		t = Vector2(item_at.x, item_at.z) if item_at != Vector3.INF else Vector2.INF
	if t == Vector2.INF:
		abandon_t = 0.0
		return false
	var near := false
	for p: int in world.peers():
		if _xz(world.pos(p)).distance_to(t) <= mission.abandon_radius_m:
			near = true
	abandon_t = 0.0 if near else abandon_t + delta
	return abandon_t >= ABANDON_GRACE_S


## The first peer within `r` of `t` (pressing interact, when `need_interact`), else 0.
func _peer_in_reach(world: MissionWorld, t: Vector2, r: float, need_interact: bool) -> int:
	if t == Vector2.INF:
		return 0
	for p: int in world.peers():
		if need_interact and not world.interacting.has(p):
			continue
		if _xz(world.pos(p)).distance_to(t) <= r:
			return p
	return 0


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z) if v != Vector3.INF else Vector2.INF


## What the host sends peers on every change (co-op).
func to_dict() -> Dictionary:
	return {"mission": mission.key() if mission != null else "", "phase": phase, "step": step, "holder": holder,
		"item_at": [item_at.x, item_at.y, item_at.z] if item_at != Vector3.INF else [], "elapsed": elapsed}


func apply_dict(d: Dictionary) -> void:
	phase = int(d.get("phase", Phase.IDLE)) as Phase
	step = int(d.get("step", 0))
	holder = int(d.get("holder", 0))
	var a: Array = d.get("item_at", [])
	item_at = Vector3(float(a[0]), float(a[1]), float(a[2])) if a.size() == 3 else Vector3.INF
	elapsed = float(d.get("elapsed", 0.0))
