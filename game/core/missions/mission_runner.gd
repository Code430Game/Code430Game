class_name MissionRunner
extends Node3D
## Runs story-pack missions in the world (add-story-pack): places the giver of each offered
## mission, talks through the dialogue on interact, then evaluates the active mission every
## physics tick from the world around the player, shows the objective, its beam and the
## outcome, drops the item where its carrier is caught, and completes stories.
## The testbed fills the providers; nothing here reads tone mode ids.
##
## Co-op (add-story-pack 2.4): the host runs every mission. Guests' positions come from
## `remotes`, their interact presses, catches and accepts arrive through `remote_interact`,
## `remote_caught` and `remote_start`, and after every change the host calls `send` with
## ("state", [snapshot, events]). A guest runs in `mirror` mode: it sends its presses with
## `send` ("start", "interact", "caught") and shows what `apply_remote` gives it. The host's
## progress decides what is offered; a guest's own save is not changed.

signal mission_started(key: String)
signal mission_ended(key: String, succeeded: bool)
signal story_completed(pack_id: String, story_id: String)

const TALK_M := 2.5  # reach to talk to a giver
const OUTCOME_S := 4.0
const STORY_CARD_S := 5.0
const BEAM_HEIGHT_M := 40.0
const GIVER_BEAM_HEIGHT_M := 6.0
const LINGER_M := 40.0  # a giver whose mission is done stays until the player is this far off
const RESYNC_S := 2.0  # the host resends the state this often even when nothing changed

## Providers, filled by the testbed (tests fill what they need).
var player: Node3D  # the local player (a Player)
var ground: Callable = func(_x: float, _z: float) -> float: return 0.0
var stars: Callable = func() -> int: return 0
var heat: Callable = func() -> float: return 0.0
var in_turf: Callable = func(_p: Vector3) -> bool: return false
var hud_parent: Node  # a CanvasLayer for the panels; the runner makes its own when null
## Co-op. `remotes` returns the other players as peer -> {"at": Vector3, "driving": bool,
## "stars": int, "heat": float}; `send` is (what: String, args: Array) -> void.
var mirror: bool = false
var local_peer: int = Players.LOCAL_PEER_ID
var remotes: Callable = func() -> Dictionary: return {}
var send: Callable = Callable()

var progress := StoryProgress.new()
var stories: Array = []  # registry items of type stories
var missions: Dictionary = {}  # "pack:id" -> Mission
var state: MissionState  # the active (or last) mission
var givers: Dictionary = {}  # "pack:id" -> PlacedCharacter
var _lingering: String = ""  # a finished mission whose giver stays till the player leaves

var _dialogue: DialogueBox
var _hud: MissionHud
var _story_card: StoryCard
var _beam: Node3D
var _item: Node3D
var _talking: String = ""  # mission key in the dialogue
var _interact_pending: bool = false
var _caught_at: Vector3 = Vector3.INF
var _remote_interacting: Array[int] = []  # host: guests who pressed interact since the last tick
var _remote_caught: Dictionary = {}  # host: guest peer -> where they were caught
var _sent: Dictionary = {}  # host: the last snapshot sent, without its clock
var _resync_t: float = 0.0
var _host_offered: Array = []  # guest: the mission keys the host offers
var _remote_status: Dictionary = {}  # host: guest peer -> [stars, heat] (each peer keeps its own police)
var _status_sent: Array = []  # guest: the last [stars, heat] sent
var _remote_at: Dictionary = {}  # host: each guest's last place, for a holder who leaves
var _tripped_at: Vector3 = Vector3.INF  # set by tripped(), used on the next tick


func _ready() -> void:
	var layer := hud_parent
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "MissionLayer"
		add_child(layer)
	_hud = MissionHud.new()
	_hud.name = "MissionHud"
	layer.add_child(_hud)
	_dialogue = DialogueBox.new()
	_dialogue.name = "DialogueBox"
	layer.add_child(_dialogue)
	_dialogue.accepted.connect(_on_accepted)
	_dialogue.closed.connect(_on_dialogue_closed)
	_story_card = StoryCard.new()
	_story_card.name = "StoryCard"
	layer.add_child(_story_card)
	_beam = _make_beam(BEAM_HEIGHT_M, Color(1.0, 0.82, 0.2, 0.35))
	_beam.visible = false
	add_child(_beam)
	progress.story_completed.connect(_on_story_completed)
	ContentMode.mode_changed.connect(_on_mode_changed)


## Reads the enabled story packs' stories and missions and places the offered givers.
func load_from_registry() -> void:
	_read_registry()
	progress.load_saved()
	refresh()


## The registry is filtered by tone, so each change re-reads it (a mission whose fallback is
## too strong for clean appears in gritty). The running mission keeps going.
func _read_registry() -> void:
	stories = PackLoader.items("stories")
	missions = {}
	for d: Dictionary in PackLoader.items("missions"):
		var m := Mission.from_dict(d, str(d.get("pack_id", "")))
		missions[m.key()] = m
	if state != null and state.mission != null and not missions.has(state.mission.key()):
		missions[state.mission.key()] = state.mission


## A tone change: re-read the definitions, close an open dialogue (its lines were the old
## tone's), and show the running objective in the new tone's words.
func _on_mode_changed(_id: String) -> void:
	if _dialogue.visible:
		_dialogue.cancel()
	_read_registry()
	if state != null and state.active():
		_hud.show_objective(state.mission.objective_text(state.step))
	refresh()


## A guest's progress is the host's; their own save is kept for when they play alone. The role is
## asked at every save (it turns client before a join is accepted), and leaving a session, or a
## join that fails or is refused, reloads the save so nothing done meanwhile is written later.
func follow_session() -> void:
	progress.may_save = func() -> bool: return not Session.is_client()
	Session.session_ended.connect(_back_on_own_save)
	Session.refused.connect(func(_reason: String) -> void: _back_on_own_save())


func _back_on_own_save() -> void:
	progress.load_saved()
	refresh()


## A pack's declared dependency ids, for gates.
static func dependencies_of(pack_id: String) -> Array:
	var out := []
	var info: Variant = PackLoader.packs.get(pack_id)
	if info != null:
		for d: Dictionary in info.dependencies:
			out.append(str(d.get("id", "")))
	return out


## Places the givers of the offered missions (and removes the rest); while a mission runs,
## only its giver stays, waiting for the item, without the beam that offers a job.
func refresh() -> void:
	var want: Dictionary = {}
	if state == null or not state.active():
		for key: String in offered_keys():
			var m: Mission = missions.get(key)
			if m != null and m.available():
				want[key] = m
	elif state.mission != null:
		want[state.mission.key()] = state.mission  # the giver waits for the item to come home
	if _lingering != "" and not want.has(_lingering) and missions.has(_lingering):
		want[_lingering] = missions[_lingering]  # and is still there when it does
	for key: String in givers.keys():
		if not want.has(key):
			givers[key].queue_free()
			givers.erase(key)
	for key: String in want:
		if not givers.has(key):
			_place_giver(want[key])
	for key: String in givers:
		var beam: Node3D = (givers[key] as Node).get_node_or_null("GiverBeam")
		if beam != null:
			beam.visible = not _waiting(key)


## The keys of the missions offered now: from this player's progress, or a guest's host's.
func offered_keys() -> Array:
	if mirror:
		return _host_offered
	var out := []
	for o: Dictionary in progress.offered(stories, dependencies_of):
		out.append("%s:%s" % [o["pack_id"], o["mission_id"]])
	return out


func _place_giver(m: Mission) -> void:
	var g := m.giver()
	var at := m.giver_xz()
	var placed := PlacedCharacter.new()
	placed.name = "Giver_%s" % m.id
	var rng := RandomNumberGenerator.new()
	rng.seed = int(g.get("seed", hash(m.key())))
	placed.profile = _profile_for(str(g.get("profile", "random")), rng)
	placed.companion = str(g.get("companion", ""))
	add_child(placed)
	placed.global_position = Vector3(at.x, _ground_y(at.x, at.y), at.y)
	if is_nan(float(ground.call(at.x, at.y))):
		placed.set_meta("ungrounded", true)  # its ground isn't streamed in yet: stood on it when it is
	placed.rotation.y = -deg_to_rad(float(g.get("facing_deg", 0.0)))
	var beam := _make_beam(GIVER_BEAM_HEIGHT_M, Color(0.3, 0.85, 1.0, 0.3))
	beam.name = "GiverBeam"
	placed.add_child(beam)
	givers[m.key()] = placed


func _profile_for(id: String, rng: RandomNumberGenerator) -> Dictionary:
	if id != "random" and id != "":
		for p: Dictionary in PackLoader.items("presets"):
			if str(p.get("id", "")) == id and p.get("profile") is Dictionary:
				return p["profile"]
	return CharacterProfile.random(rng)


## Givers placed before their ground streamed in stood at a guess (the player's height, often a
## street below a park): put them on the ground once it's there.
func _ground_givers() -> void:
	for g: Node3D in givers.values():
		if g.has_meta("ungrounded"):
			var h: float = ground.call(g.global_position.x, g.global_position.z)
			if not is_nan(h):
				g.global_position.y = h
				g.remove_meta("ungrounded")


## The ground under (x, z): the provider's height, or the player's when the terrain has none.
func _ground_y(x: float, z: float) -> float:
	var h: float = ground.call(x, z)
	if is_nan(h):
		return player.global_position.y if player != null else 0.0
	return h


# --- interaction ---

## The HUD prompt for the player at `at`: "talk", "grab", "pick up" or "".
func prompt(at: Vector3) -> String:
	if _dialogue.visible:
		return ""
	if _giver_near(at) != "":
		return "talk"
	if state != null and state.active() and state.holder == 0 and state.item_at != Vector3.INF:
		var item := Vector2(state.item_at.x, state.item_at.z)
		var grabbing: bool = state.mission.objectives[state.step].get("type") == "grab"
		var reach := float(state.mission.objectives[state.step].get("radius_m", 0.0)) if grabbing else MissionState.PICKUP_M
		if Vector2(at.x, at.z).distance_to(item) <= reach:
			return "grab" if grabbing else "pick up"
	return ""


## The player pressed interact with no car in reach: true when the runner used it.
func interact() -> bool:
	if player == null or _dialogue.visible:
		return false
	var what := prompt(player.global_position)
	if what == "talk":
		_talking = _giver_near(player.global_position)
		var m: Mission = missions[_talking]
		_set_player_locked(true)
		_dialogue.open(m.giver_name(), m.lines())
		return true
	if what != "":
		if mirror:
			_send("interact", [])
		else:
			_interact_pending = true
		return true
	return false


## The giver of the mission under way, or of the one just done: still there (the item comes
## home to them), but with nothing to offer, so no talk prompt and no giver ring on the map.
func _waiting(key: String) -> bool:
	if key == _lingering and not (state != null and state.active()):
		return true
	return state != null and state.active() and state.mission != null and state.mission.key() == key


func _giver_near(at: Vector3) -> String:
	for key: String in givers:
		if _waiting(key):
			continue
		var g: Node3D = givers[key]
		if Vector2(at.x, at.z).distance_to(Vector2(g.global_position.x, g.global_position.z)) <= TALK_M:
			return key
	return ""


func _on_accepted() -> void:
	start(_talking)


func _on_dialogue_closed() -> void:
	_talking = ""
	_set_player_locked(false)


func _set_player_locked(on: bool) -> void:
	if player != null and "input_locked" in player:
		player.input_locked = on


## Starts a mission by key for the local player (the dialogue's accept, or --mission=). A guest
## asks the host, which starts it for the session.
func start(key: String) -> bool:
	if mirror:
		_send("start", [key])
		return missions.has(key)
	return _start_for(key, local_peer)


func _start_for(key: String, peer: int) -> bool:
	var m: Mission = missions.get(key)
	if m == null or not m.available() or (state != null and state.active()):
		return false
	state = MissionState.new(m)
	state.start(peer)
	_on_event({"event": "started"})
	_broadcast([{"event": "started"}])
	return true


## A cat tripped the local player: what they carry lands at `at` (a few metres off, beyond
## the pickup reach, so it takes a step back to get it).
func tripped(at: Vector3) -> void:
	if state != null and state.active() and not mirror:  # the host runs the mission
		_tripped_at = at


## The local player was busted or downed at `at` (called before they're moved).
func caught(at: Vector3) -> void:
	if state == null or not state.active():
		return
	if mirror:
		_send("caught", [at])
	else:
		_caught_at = at


# --- co-op ---

## Host: a guest accepted a mission.
func remote_start(peer: int, key: String) -> void:
	if not mirror and offered_keys().has(key):  # a guest can't skip a gate or the story's order
		_start_for(key, peer)


## Host: a guest pressed interact by the item.
func remote_interact(peer: int) -> void:
	if not mirror and state != null and state.active() and not _remote_interacting.has(peer):
		_remote_interacting.append(peer)


## Host: a guest was busted or downed at `at`.
func remote_caught(peer: int, at: Vector3) -> void:
	if not mirror and state != null and state.active():
		_remote_caught[peer] = at


## The heat a guest sends: rounded to 0.05 so it isn't sent every frame, but never rounded to
## zero while there is any (the escape waits for none at all).
static func status_heat(h: float) -> float:
	return 0.0 if h <= 0.01 else maxf(snappedf(h, 0.05), 0.05)


## Host: a guest left the session. If they held the item it drops where they were last: `at`
## (their replica's place as it goes), else the last place a tick saw them, else by the host.
func remote_left(peer: int, at: Vector3 = Vector3.INF) -> void:
	_remote_status.erase(peer)
	if at == Vector3.INF:
		at = _remote_at.get(peer, Vector3.INF)
	_remote_at.erase(peer)
	if mirror or state == null or not state.active() or state.holder != peer:
		return
	if at == Vector3.INF:
		at = player.global_position if player != null else Vector3.ZERO
	state.holder = 0
	state.item_at = at
	var e := {"event": "dropped", "peer": peer, "at": state.item_at}
	_on_event(e)
	_broadcast([e])


## Host: a guest's own wanted level and gang heat, for their escape.
func remote_status(peer: int, peer_stars: int, peer_heat: float) -> void:
	_remote_status[peer] = [peer_stars, peer_heat]


## Joining or leaving a session: a guest mirrors the host (its own mission, if any, ends
## without a result); back alone, it runs its own again.
func set_mirror(on: bool, peer: int) -> void:
	mirror = on
	local_peer = peer
	state = null
	_status_sent = []  # each session sends its first status, even if it hasn't changed
	_host_offered = []
	_sent = {}
	_remote_status.clear()
	_hud.show_objective("")
	_hud.show_countdown(-1.0)
	_update_item()
	_update_beam()
	refresh()


## Host: what a guest needs to catch up (on joining).
func snapshot() -> Dictionary:
	var d := state.to_dict() if state != null else {"mission": "", "phase": MissionState.Phase.IDLE}
	d["offered"] = offered_keys()
	return d


## Guest: the host's snapshot and what happened since the last one.
func apply_remote(snap: Dictionary, events: Array) -> void:
	_host_offered = snap.get("offered", [])
	var key := str(snap.get("mission", ""))
	var m: Mission = missions.get(key)
	if m != null and (state == null or state.mission != m or events.any(func(e: Dictionary) -> bool: return e.get("event") == "started")):
		state = MissionState.new(m)
	if state != null and (m == null or state.mission == m):
		state.apply_dict(snap)
	for e: Variant in events:
		if e is Dictionary and state != null:
			_on_event(e)
	if state != null and state.phase == MissionState.Phase.SUCCEEDED:
		_lingering = state.mission.key()  # the giver stays to take the item, as on the host
	refresh()  # every snapshot, events or not: the givers follow the host's state
	if state != null and state.active():
		_hud.show_objective(state.mission.objective_text(state.step))  # a guest who joined mid-mission


func _send(what: String, args: Array) -> void:
	if send.is_valid():
		send.call(what, args)


## Host: sends the state when it changed, when there are events, or every RESYNC_S.
func _broadcast(events: Array, delta: float = 0.0) -> void:
	if mirror or not send.is_valid():
		return
	_resync_t += delta
	var snap := snapshot()
	var bare := snap.duplicate()
	bare.erase("elapsed")
	if events.is_empty() and bare == _sent and _resync_t < RESYNC_S:
		return
	_sent = bare
	_resync_t = 0.0
	_send("state", [snap, events])


# --- the tick ---

func _physics_process(delta: float) -> void:
	_ground_givers()
	if _lingering != "" and givers.has(_lingering) and player != null:
		var g: Node3D = givers[_lingering]
		if Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(g.global_position.x, g.global_position.z)) > LINGER_M:
			_lingering = ""
			refresh()
	if mirror:
		if state != null and state.active():
			state.elapsed += delta  # the host's clock corrects it with every snapshot
			var status := [int(stars.call()), status_heat(float(heat.call()))]
			if status != _status_sent:
				_status_sent = status
				_send("status", status)
		_update_item()
		_update_beam()
		_hud.show_countdown(state.deadline_left() if state != null and state.active() else -1.0)
		return
	if state == null or not state.active() or player == null:
		_interact_pending = false
		_caught_at = Vector3.INF
		_remote_interacting.clear()
		_remote_caught.clear()
		_tripped_at = Vector3.INF
		return
	var w := MissionWorld.new()
	var peer := local_peer
	w.positions[peer] = _caught_at if _caught_at != Vector3.INF else player.global_position
	w.driving[peer] = bool(player.call("is_driving")) if player.has_method("is_driving") else false
	w.stars[peer] = int(stars.call())
	w.heat[peer] = float(heat.call())
	w.in_turf = in_turf
	if _caught_at != Vector3.INF:
		w.caught.append(peer)
		_caught_at = Vector3.INF
	if _tripped_at != Vector3.INF:
		w.tripped[peer] = _tripped_at
		_tripped_at = Vector3.INF
	if _interact_pending:
		w.interacting.append(peer)
		_interact_pending = false
	var others: Dictionary = remotes.call()
	for p: int in others:
		var r: Dictionary = others[p]
		w.positions[p] = _remote_caught.get(p, r.get("at", Vector3.INF))
		_remote_at[p] = w.positions[p]
		w.driving[p] = bool(r.get("driving", false))
		var st: Array = _remote_status.get(p, [r.get("stars", 0), r.get("heat", 0.0)])
		w.stars[p] = int(st[0])
		w.heat[p] = float(st[1])
	for p: int in _remote_caught:
		if w.positions.has(p):
			w.caught.append(p)
	for p: int in _remote_interacting:
		if w.positions.has(p):
			w.interacting.append(p)
	_remote_caught.clear()
	_remote_interacting.clear()
	var events: Array[Dictionary] = state.tick(w, delta)
	var sent: Array = []
	for e: Dictionary in events:
		_on_event(e)
		sent.append(e)
	_broadcast(sent, delta)
	_update_item()
	_update_beam()
	_hud.show_countdown(state.deadline_left() if state.active() else -1.0)


func _on_event(e: Dictionary) -> void:
	var m := state.mission
	match str(e["event"]):
		"started":
			refresh()
			_hud.show_objective(m.objective_text(state.step))
			_update_item()
			mission_started.emit(m.key())
			PlayLog.event("mission_start", {"mission": m.id})
		"story_complete":
			_on_story_completed(str(e.get("pack", "")), str(e.get("story", "")))
		"advanced":
			_hud.show_objective(m.objective_text(state.step))
		"picked":
			if state.active() and state.step < m.objectives.size():
				_hud.show_objective(m.objective_text(state.step))
		"dropped":
			_hud.flash(dropped_text(m.item_name(), int(e.get("peer", 0)) == local_peer), OUTCOME_S)
		"succeeded":
			_hud.show_objective("")
			_hud.flash(m.success_text(), OUTCOME_S)
			PlayLog.event("mission_end", {"mission": m.id, "result": "succeeded"})
			mission_ended.emit(m.key(), true)
			if not mirror:
				progress.complete_mission(m.pack_id, m.id, stories)  # may complete a story
			_lingering = m.key()
			refresh()
		"failed":
			_hud.show_objective("")
			_hud.flash(m.failure_text(), OUTCOME_S)
			PlayLog.event("mission_end", {"mission": m.id, "result": str(e.get("reason", "failed"))})
			mission_ended.emit(m.key(), false)
			refresh()


func _on_story_completed(pack_id: String, story_id: String) -> void:
	var title := story_id
	for st: Variant in stories:
		if st is Dictionary and st.get("pack_id") == pack_id and st.get("id") == story_id:
			title = str(ContentMode.allowed_variant(st).get("title", story_id))
	_story_card.show_story(title, STORY_CARD_S)
	PlayLog.event("story_complete", {"story": story_id})
	story_completed.emit(pack_id, story_id)
	if not mirror:
		_broadcast([{"event": "story_complete", "pack": pack_id, "story": story_id}])


## The flash when the item drops: "You dropped the bone." for the holder, else "Your partner
## dropped the bone."
static func dropped_text(item: String, mine: bool) -> String:
	if item == "":
		return "You dropped it." if mine else "Your partner dropped it."
	return ("You dropped %s." if mine else "Your partner dropped %s.") % item


# --- the item and the beam ---

func _update_item() -> void:
	var where := Vector3.INF
	var carried := false
	if state != null and state.active() and state.mission.item_model() != "":
		var at := holder_position()
		if at != Vector3.INF:
			where = at + Vector3(0, 1.15, 0)
			carried = true
		elif state.item_at != Vector3.INF:
			where = Vector3(state.item_at.x, _ground_y(state.item_at.x, state.item_at.z) + 0.15, state.item_at.z)
	if where == Vector3.INF:
		if _item != null:
			_item.visible = false
		return
	var model := state.mission.item_model()
	if _item != null and _item.get_meta("model", "") != model:
		_item.queue_free()  # the next mission carries something else
		_item = null
	if _item == null:
		_item = MissionItem.make(model)
		_item.set_meta("model", model)
		add_child(_item)
	_item.visible = true
	_item.global_position = where
	_item.rotate_y(0.0 if carried else 0.03)


## The grab objective an item belongs to: with the item out (`placed`), the latest grab at or
## before `step`; else the first grab from `step` on. -1 when there is none.
static func _grab_for(mission: Mission, step: int, placed: bool) -> int:
	if mission == null:
		return -1
	var found := -1
	for i in range(mission.objectives.size()):
		if mission.objectives[i].get("type") != "grab":
			continue
		if placed and i <= step:
			found = i
		elif not placed and i >= step:
			return i
	if placed and found < 0:
		return mission.grab_index()
	return found


## Where faction `faction_id` keeps a mission item it guards (update-gang-guards-item): the
## grab place of an offered or active mission whose grab is `guarded_by` it, until someone
## picks the item up; a dropped item where it lies. INF when it guards nothing (carried, done).
func guarded_spot(faction_id: String) -> Vector3:
	if state != null and state.active():
		# A placed or dropped item belongs to the latest grab entered; before it, the next grab.
		var gi := _grab_for(state.mission, state.step, state.item_at != Vector3.INF)
		if gi < 0 or str(state.mission.objectives[gi].get("guarded_by", "")) != faction_id or state.holder != 0:
			return Vector3.INF
		if state.item_at != Vector3.INF:
			return Vector3(state.item_at.x, _ground_y(state.item_at.x, state.item_at.z), state.item_at.z)
		var t := state.mission.target(gi)
		return Vector3(t.x, _ground_y(t.x, t.y), t.y)
	if mirror:
		return Vector3.INF
	for key: String in offered_keys():
		var m: Mission = missions.get(key)
		if m == null or not m.available():
			continue
		var gi := m.grab_index()
		if gi >= 0 and str(m.objectives[gi].get("guarded_by", "")) == faction_id:
			var t := m.target(gi)
			return Vector3(t.x, _ground_y(t.x, t.y), t.y)
	return Vector3.INF


## Where the holder is: the local player, or a remote one from `remotes`; INF when nobody holds it.
func holder_position() -> Vector3:
	if state == null or state.holder == 0:
		return Vector3.INF
	if state.holder == local_peer:
		return player.global_position if player != null else Vector3.INF
	var r: Dictionary = remotes.call().get(state.holder, {})
	return r.get("at", Vector3.INF)


func _update_beam() -> void:
	if state == null or not state.active():
		_beam.visible = false
		return
	var t := Vector2.INF
	var grabbing: bool = state.mission.objectives[state.step].get("type") == "grab"
	if state.holder == 0 and state.item_at != Vector3.INF and (not grabbing or state.mission.shows_marker(state.step)):
		t = Vector2(state.item_at.x, state.item_at.z)  # a dropped item is always marked
	elif state.mission.shows_marker(state.step):
		t = state.mission.target(state.step)
	_beam.visible = t != Vector2.INF
	if _beam.visible:
		_beam.global_position = Vector3(t.x, _ground_y(t.x, t.y), t.y)


## Markers for the minimap and overview map: the objective (when there is one) and every
## placed giver, as [{"at": Vector2 xz, "shape": "objective" | "giver"}].
func map_markers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t := marker_xz()
	if t != Vector2.INF:
		out.append({"at": t, "shape": "objective"})
	for key: String in givers:
		if _waiting(key):
			continue
		var g: Node3D = givers[key]
		out.append({"at": Vector2(g.global_position.x, g.global_position.z), "shape": "giver"})
	return out


## The current objective's place for maps and markers, or Vector2.INF.
func marker_xz() -> Vector2:
	if _beam == null or not _beam.visible:
		return Vector2.INF
	return Vector2(_beam.global_position.x, _beam.global_position.z)


static func _make_beam(height: float, colour: Color) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.6
	mesh.bottom_radius = 0.6
	mesh.height = height
	mesh.radial_segments = 12
	mesh.cap_top = false
	mesh.cap_bottom = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = colour
	mesh.material = mat
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	beam.mesh = mesh
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The mesh is centred: lift it so it stands on the ground
	var holder := Node3D.new()
	beam.position.y = height * 0.5
	holder.name = "BeamAt"
	holder.add_child(beam)
	return holder
