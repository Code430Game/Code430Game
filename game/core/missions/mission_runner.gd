class_name MissionRunner
extends Node3D
## Runs story-pack missions in the world (add-story-pack): places the giver of each offered
## mission, talks through the dialogue on interact, then evaluates the active mission every
## physics tick from the world around the player, shows the objective, its beam and the
## outcome, drops the item where its carrier is caught, and completes stories.
## The testbed fills the providers; nothing here reads tone mode ids.

signal mission_started(key: String)
signal mission_ended(key: String, succeeded: bool)
signal story_completed(pack_id: String, story_id: String)

const TALK_M := 2.5  # reach to talk to a giver
const OUTCOME_S := 4.0
const STORY_CARD_S := 5.0
const BEAM_HEIGHT_M := 40.0
const GIVER_BEAM_HEIGHT_M := 6.0

## Providers, filled by the testbed (tests fill what they need).
var player: Node3D  # the local player (a Player)
var ground: Callable = func(_x: float, _z: float) -> float: return 0.0
var stars: Callable = func() -> int: return 0
var heat: Callable = func() -> float: return 0.0
var in_turf: Callable = func(_p: Vector3) -> bool: return false
var hud_parent: Node  # a CanvasLayer for the panels; the runner makes its own when null

var progress := StoryProgress.new()
var stories: Array = []  # registry items of type stories
var missions: Dictionary = {}  # "pack:id" -> Mission
var state: MissionState  # the active (or last) mission
var givers: Dictionary = {}  # "pack:id" -> PlacedCharacter

var _dialogue: DialogueBox
var _hud: MissionHud
var _story_card: StoryCard
var _beam: Node3D
var _item: Node3D
var _talking: String = ""  # mission key in the dialogue
var _interact_pending: bool = false
var _caught_at: Vector3 = Vector3.INF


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


## Places the givers of the offered missions (and removes the rest) unless a mission is running.
func refresh() -> void:
	var want: Dictionary = {}
	if state == null or not state.active():
		for o: Dictionary in progress.offered(stories, dependencies_of):
			var key := "%s:%s" % [o["pack_id"], o["mission_id"]]
			var m: Mission = missions.get(key)
			if m != null and m.available():
				want[key] = m
	for key: String in givers.keys():
		if not want.has(key):
			givers[key].queue_free()
			givers.erase(key)
	for key: String in want:
		if not givers.has(key):
			_place_giver(want[key])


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
	placed.rotation.y = -deg_to_rad(float(g.get("facing_deg", 0.0)))
	placed.add_child(_make_beam(GIVER_BEAM_HEIGHT_M, Color(0.3, 0.85, 1.0, 0.3)))
	givers[m.key()] = placed


func _profile_for(id: String, rng: RandomNumberGenerator) -> Dictionary:
	if id != "random" and id != "":
		for p: Dictionary in PackLoader.items("presets"):
			if str(p.get("id", "")) == id and p.get("profile") is Dictionary:
				return p["profile"]
	return CharacterProfile.random(rng)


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
		_interact_pending = true
		return true
	return false


func _giver_near(at: Vector3) -> String:
	for key: String in givers:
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


## Starts a mission by key for the local player (the dialogue's accept, or --mission=).
func start(key: String) -> bool:
	var m: Mission = missions.get(key)
	if m == null or not m.available():
		return false
	state = MissionState.new(m)
	state.start(Players.LOCAL_PEER_ID)
	refresh()
	_hud.show_objective(m.objective_text(0))
	_update_item()
	mission_started.emit(key)
	PlayLog.event("mission_start", {"mission": m.id})
	return true


## The local player was busted or downed at `at` (called before they're moved).
func caught(at: Vector3) -> void:
	if state != null and state.active():
		_caught_at = at


# --- the tick ---

func _physics_process(delta: float) -> void:
	if state == null or not state.active() or player == null:
		_interact_pending = false
		_caught_at = Vector3.INF
		return
	var w := MissionWorld.new()
	var peer := Players.LOCAL_PEER_ID
	w.positions[peer] = _caught_at if _caught_at != Vector3.INF else player.global_position
	w.driving[peer] = bool(player.call("is_driving")) if player.has_method("is_driving") else false
	w.stars[peer] = int(stars.call())
	w.heat[peer] = float(heat.call())
	w.in_turf = in_turf
	if _caught_at != Vector3.INF:
		w.caught = [peer]
		_caught_at = Vector3.INF
	if _interact_pending:
		w.interacting = [peer]
		_interact_pending = false
	for e: Dictionary in state.tick(w, delta):
		_on_event(e)
	_update_item()
	_update_beam()
	_hud.show_countdown(state.deadline_left() if state.active() else -1.0)


func _on_event(e: Dictionary) -> void:
	var m := state.mission
	match str(e["event"]):
		"advanced":
			_hud.show_objective(m.objective_text(state.step))
		"picked":
			if state.active() and state.step < m.objectives.size():
				_hud.show_objective(m.objective_text(state.step))
		"dropped":
			_hud.flash("You dropped %s." % m.item_name() if m.item_name() != "" else "Dropped it.", OUTCOME_S)
		"succeeded":
			_hud.show_objective("")
			_hud.flash(m.success_text(), OUTCOME_S)
			PlayLog.event("mission_end", {"mission": m.id, "result": "succeeded"})
			mission_ended.emit(m.key(), true)
			progress.complete_mission(m.pack_id, m.id, stories)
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


# --- the item and the beam ---

func _update_item() -> void:
	var where := Vector3.INF
	var carried := false
	if state != null and state.active() and state.mission.item_model() != "":
		if state.holder != 0 and player != null:
			where = player.global_position + Vector3(0, 1.15, 0)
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
