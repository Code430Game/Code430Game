extends GdUnitTestSuite
## add-story-pack 2.2: the runner places the giver of an offered mission, talking opens the
## dialogue and accepting starts it, the objective shows on the HUD with a beam, the bone is
## grabbed with interact, and bringing it home completes the story with the card, the save and
## the signal; busted alone fails it and the giver offers it again; a mission with no variant
## for the mode places no giver. (The drop and pick-up in co-op are in test_missions.gd.)

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const PATH := "user://test_runner_progress.json"

var _mode_before: String


func before_test() -> void:
	_mode_before = ContentMode.current
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _mission_data() -> Dictionary:
	return {"id": "bone", "descriptors": {}, "pack_id": "p",
		"giver": {"x": 0, "z": 0, "seed": 1, "companion": "dog"}, "item": {"model": "bone"},
		"objectives": [
			{"id": "grab", "type": "grab", "x": 30, "z": 0, "radius_m": 2},
			{"id": "home", "type": "deliver", "x": 0, "z": 0, "radius_m": 4}],
		"variants": {"fallback": {"title": "The Bone", "giver_name": "Owner", "giver_lines": ["They took it.", "Get it back."],
			"objectives": {"grab": "Grab the bone", "home": "Bring it home"}, "item": "the bone", "success": "Got it!", "failure": "Lost it."}}}


func _runner() -> Array:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var player: Player = PLAYER_SCENE.instantiate()
	holder.add_child(player)
	player.global_position = Vector3(1, 0, 0)
	var r := MissionRunner.new()
	r.player = player
	r.progress.path = PATH
	holder.add_child(r)
	r.stories = [{"pack_id": "p", "id": "the-bone", "kind": "main", "missions": ["bone"], "variants": {"fallback": {"title": "The Bone"}}}]
	var m := Mission.from_dict(_mission_data(), "p")
	r.missions = {m.key(): m}
	r.progress.load_saved()
	r.refresh()
	return [r, player]


func test_talk_accept_grab_drop_and_bring_it_home() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var player: Player = got[1]
	assert_bool(r.givers.has("p:bone")).is_true()
	assert_str(r.prompt(player.global_position)).is_equal("talk")
	assert_bool(r.interact()).is_true()
	assert_bool(player.input_locked).is_true()
	var box: DialogueBox = r.find_child("DialogueBox", true, false)
	assert_bool(box.visible).is_true()
	box.advance()
	box.advance()  # the last line accepts
	assert_bool(r.state.active()).is_true()
	assert_bool(player.input_locked).is_false()
	assert_array(r.givers.keys()).contains_exactly(["p:bone"])  # the giver waits for the bone
	assert_str(r.prompt(player.global_position)).is_not_equal("talk")  # with nothing more to say
	var hud: MissionHud = r.find_child("MissionHud", true, false)
	assert_str(hud.objective_text()).is_equal("Grab the bone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_that(r.marker_xz()).is_equal(Vector2(30, 0))
	# Grab it
	player.global_position = Vector3(30.5, 0, 0)
	assert_str(r.prompt(player.global_position)).is_equal("grab")
	assert_bool(r.interact()).is_true()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_int(r.state.holder).is_equal(Players.LOCAL_PEER_ID)
	assert_str(hud.objective_text()).is_equal("Bring it home")
	# Home
	var completed: Array = []
	r.story_completed.connect(func(pack: String, sid: String) -> void: completed.append(sid))
	player.global_position = Vector3(1, 0, 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(r.state.phase == MissionState.Phase.SUCCEEDED).is_true()
	assert_str(hud.flash_text()).is_equal("Got it!")
	assert_array(completed).contains_exactly(["the-bone"])
	var card: StoryCard = r.find_child("StoryCard", true, false)
	assert_str(card.title()).is_equal("The Bone")
	assert_bool(r.progress.story_done("p", "the-bone")).is_true()
	assert_array(r.givers.keys()).contains_exactly(["p:bone"])  # still there to take the bone
	assert_str(r.prompt(player.global_position)).is_not_equal("talk")  # with nothing to offer
	player.global_position = Vector3(MissionRunner.LINGER_M + 5.0, 0, 0)  # the player leaves
	await get_tree().physics_frame
	assert_bool(r.givers.is_empty()).is_true()  # done: not offered again


func test_busted_alone_fails_and_the_giver_offers_it_again() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var player: Player = got[1]
	r.start("p:bone")
	player.global_position = Vector3(30.5, 0, 0)
	r.interact()
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_int(r.state.holder).is_equal(Players.LOCAL_PEER_ID)
	r.caught(player.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(r.state.phase == MissionState.Phase.FAILED).is_true()
	var hud: MissionHud = r.find_child("MissionHud", true, false)
	assert_str(hud.flash_text()).is_equal("Lost it.")
	assert_bool(r.givers.has("p:bone")).is_true()
	assert_bool(r.progress.mission_done("p", "bone")).is_false()


func test_a_catch_with_no_mission_running_does_not_fail_the_next_one() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var player: Player = got[1]
	r.caught(player.global_position)  # busted before taking the mission
	await get_tree().physics_frame
	r.start("p:bone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(r.state.active()).is_true()


func test_map_markers_show_the_giver_then_the_objective() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var marks := r.map_markers()
	assert_int(marks.size()).is_equal(1)
	assert_str(str(marks[0]["shape"])).is_equal("giver")
	r.start("p:bone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	marks = r.map_markers()
	assert_int(marks.size()).is_equal(1)  # the giver leaves while it runs
	assert_str(str(marks[0]["shape"])).is_equal("objective")
	assert_that(marks[0]["at"]).is_equal(Vector2(30, 0))


func test_an_objective_off_the_minimap_sits_on_its_edge() -> void:
	var inner := Rect2(Vector2(10, 10), Vector2(180, 180))
	var pinned := Minimap.pin_to_edge(Vector2(100, -900), Vector2(100, 100), inner)
	assert_float(pinned.y).is_equal_approx(10.0, 0.01)
	assert_float(pinned.x).is_equal_approx(100.0, 0.01)


func test_cancel_leaves_the_giver_to_talk_again() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var player: Player = got[1]
	r.interact()
	var box: DialogueBox = r.find_child("DialogueBox", true, false)
	box.cancel()
	assert_bool(r.state == null).is_true()
	assert_bool(player.input_locked).is_false()
	assert_str(r.prompt(player.global_position)).is_equal("talk")


func test_no_variant_for_the_mode_places_no_giver() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var data := _mission_data()
	data["variants"] = {"gritty": data["variants"]["fallback"]}
	var m := Mission.from_dict(data, "p")
	ContentMode.set_mode("clean", false)
	r.missions = {m.key(): m}  # a tone change re-reads the registry; this mission is the test's own
	r.stories = [{"pack_id": "p", "id": "the-bone", "kind": "main", "missions": ["bone"], "variants": {"fallback": {"title": "The Bone"}}}]
	r.refresh()
	assert_bool(r.givers.is_empty()).is_true()
	ContentMode.set_mode("gritty", false)
	r.missions = {m.key(): m}
	r.stories = [{"pack_id": "p", "id": "the-bone", "kind": "main", "missions": ["bone"], "variants": {"fallback": {"title": "The Bone"}}}]
	r.refresh()
	assert_bool(r.givers.has("p:bone")).is_true()


# --- review fixes (#382) ---

func test_a_tone_change_closes_the_dialogue_and_rewords_the_objective() -> void:
	ContentMode.set_mode("gritty", false)
	var got := _runner()
	var r: MissionRunner = got[0]
	var data := _mission_data()
	data["variants"]["clean"] = data["variants"]["fallback"].duplicate(true)
	data["variants"]["clean"]["objectives"] = {"grab": "Grab the toy", "home": "Bring it home"}
	data["variants"]["clean"]["giver_lines"] = ["The cats took it."]
	var m := Mission.from_dict(data, "p")
	r.missions = {m.key(): m}
	r.interact()
	var box: DialogueBox = r.find_child("DialogueBox", true, false)
	assert_bool(box.visible).is_true()
	ContentMode.mode_changed.emit("clean")
	assert_bool(box.visible).is_false()  # its lines were gritty's
	r.missions = {m.key(): m}  # the registry has no such pack in a test
	r.start("p:bone")
	ContentMode.set_mode("clean", false)
	r._on_mode_changed("clean")
	var hud: MissionHud = r.find_child("MissionHud", true, false)
	assert_str(hud.objective_text()).is_equal("Grab the toy")


func test_the_grab_prompt_uses_the_grab_radius() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var data := _mission_data()
	data["objectives"][0]["radius_m"] = 10
	var m := Mission.from_dict(data, "p")
	r.missions = {m.key(): m}
	r.start("p:bone")
	assert_str(r.prompt(Vector3(25, 0, 0))).is_equal("grab")  # 5 m off, inside its 10 m


func test_a_grab_with_marker_false_shows_no_beam() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	var data := _mission_data()
	data["objectives"][0]["marker"] = false
	var m := Mission.from_dict(data, "p")
	r.missions = {m.key(): m}
	r.start("p:bone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_that(r.marker_xz()).is_equal(Vector2.INF)


func test_the_item_is_rebuilt_when_the_next_mission_carries_something_else() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	r.start("p:bone")
	await get_tree().physics_frame
	var bone: Node3D = r._item
	assert_str(str(bone.get_meta("model"))).is_equal("bone")
	r.state.phase = MissionState.Phase.SUCCEEDED
	var data := _mission_data()
	data["id"] = "parcel"
	data["item"] = {"model": "package"}
	var m := Mission.from_dict(data, "p")
	r.missions[m.key()] = m
	r.start("p:parcel")
	await get_tree().physics_frame
	assert_str(str(r._item.get_meta("model"))).is_equal("package")


func test_escape_answers_an_open_dialogue_before_pausing() -> void:
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	if not (esc.is_action_pressed("pause") and esc.is_action_pressed("ui_cancel")):
		return  # bindings changed: the conflict this guards against is gone
	assert_bool(PauseMenu.defers_to_dialogue(esc, true)).is_true()
	assert_bool(PauseMenu.defers_to_dialogue(esc, false)).is_false()



func test_a_refused_or_ended_session_drops_what_was_done_meanwhile() -> void:
	var got := _runner()
	var r: MissionRunner = got[0]
	r.follow_session()
	var guest := [true]
	r.progress.may_save = func() -> bool: return not guest[0]  # as while joining
	r.progress.complete_mission("p", "bone", r.stories)
	assert_bool(r.progress.mission_done("p", "bone")).is_true()
	guest[0] = false  # the join failed: offline again
	Session.refused.emit("could not reach the host")
	assert_bool(r.progress.mission_done("p", "bone")).is_false()
	assert_bool(FileAccess.file_exists(PATH)).is_false()
	assert_bool(r.givers.has("p:bone")).is_true()  # offered again
	guest[0] = true
	r.progress.complete_mission("p", "bone", r.stories)
	guest[0] = false
	Session.session_ended.emit()
	assert_bool(r.progress.mission_done("p", "bone")).is_false()
	r.progress.complete_mission("p", "bone", r.stories)  # alone: saved
	assert_bool(FileAccess.file_exists(PATH)).is_true()
	Session.session_ended.disconnect(r._back_on_own_save)


func test_a_giver_placed_before_its_ground_streams_in_stands_on_it_once_it_does() -> void:
	# fix/giver-stands-on-late-ground: placed at the player's height (a street 4 m below the
	# park), the owner and the pug stood underground until the mission started.
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var player: Player = PLAYER_SCENE.instantiate()
	holder.add_child(player)
	player.global_position = Vector3(1, -4, 0)
	var r := MissionRunner.new()
	r.player = player
	r.progress.path = PATH
	var streamed := [false]
	r.ground = func(_x: float, _z: float) -> float: return 0.0 if streamed[0] else NAN
	holder.add_child(r)
	r.stories = [{"pack_id": "p", "id": "the-bone", "kind": "main", "missions": ["bone"], "variants": {"fallback": {"title": "The Bone"}}}]
	var m := Mission.from_dict(_mission_data(), "p")
	r.missions = {m.key(): m}
	r.progress.load_saved()
	r.refresh()
	var g: Node3D = r.givers["p:bone"]
	assert_float(g.global_position.y).is_equal(-4.0)  # a guess, for now
	streamed[0] = true  # the park loads
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_float(g.global_position.y).is_equal(0.0)
