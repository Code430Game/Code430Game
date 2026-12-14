extends GdUnitTestSuite
## add-story-pack 2.4: in co-op the host runs the mission and guests mirror it. A host and a
## guest runner are joined by their `send` callables (WorldSync's RPCs do the same over the
## network): a guest can accept, grab and deliver; the bone drops where its holder is busted
## and the other player finishes; the guest's save is not changed; malformed requests are
## ignored.

const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const PATH := "user://test_coop_progress.json"
const GUEST := 2


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func after_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _mission() -> Mission:
	return Mission.from_dict({"id": "bone", "descriptors": {}, "pack_id": "p",
		"giver": {"x": 0, "z": 0, "seed": 1}, "item": {"model": "bone"},
		"objectives": [
			{"id": "grab", "type": "grab", "x": 30, "z": 0, "radius_m": 2},
			{"id": "home", "type": "deliver", "x": 0, "z": 60, "radius_m": 4}],
		"variants": {"fallback": {"title": "The Bone", "giver_name": "Owner", "giver_lines": ["Get it back."],
			"objectives": {"grab": "Grab the bone", "home": "Bring it home"}, "item": "the bone", "success": "Got it!", "failure": "Lost it."}}}, "p")


func _one(at: Vector3, mirror: bool) -> Array:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var player: Player = PLAYER_SCENE.instantiate()
	holder.add_child(player)
	player.global_position = at
	var r := MissionRunner.new()
	r.player = player
	r.progress.path = PATH
	r.progress.saving = not mirror
	holder.add_child(r)
	r.stories = [{"pack_id": "p", "id": "the-bone", "kind": "main", "missions": ["bone"], "variants": {"fallback": {"title": "The Bone"}}}]
	var m := _mission()
	r.missions = {m.key(): m}
	if mirror:
		r.set_mirror(true, GUEST)
	else:
		r.progress.load_saved()
		r.refresh()
	return [r, player]


## [host runner, host player, guest runner, guest player, the requests the host saw]
func _session() -> Array:
	var h := _one(Vector3(1, 0, 0), false)
	var g := _one(Vector3(-1, 0, 0), true)
	var host: MissionRunner = h[0]
	var guest: MissionRunner = g[0]
	var guest_player: Player = g[1]
	var sync: WorldSync = auto_free(WorldSync.new())
	sync.missions = host
	host.remotes = func() -> Dictionary: return {GUEST: {"at": guest_player.global_position, "driving": false}}
	host.send = func(what: String, args: Array) -> void:
		if what == "state":
			guest.apply_remote(args[0], args[1])
	guest.send = func(what: String, args: Array) -> void: sync.apply_mission_request(GUEST, what, args)
	host._broadcast([])  # as WorldSync does when a guest joins
	guest.apply_remote(host.snapshot(), [])
	return [host, h[1], guest, guest_player]


func _ticks(n: int = 2) -> void:
	for i in range(n):
		await get_tree().physics_frame


func test_the_guest_sees_the_hosts_giver_and_can_accept() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	assert_bool(guest.givers.has("p:bone")).is_true()
	assert_bool(guest.start("p:bone")).is_true()  # asks the host
	await _ticks()
	assert_bool(host.state.active()).is_true()
	assert_bool(guest.state != null and guest.state.active()).is_true()
	assert_array(guest.givers.keys()).contains_exactly(["p:bone"])  # waits for the bone
	assert_str(guest.prompt(guest.givers["p:bone"].global_position)).is_not_equal("talk")
	assert_bool(guest.givers["p:bone"].get_node("GiverBeam").visible).is_false()
	assert_bool(guest.map_markers().any(func(mk: Dictionary) -> bool: return mk["shape"] == "giver")).is_false()
	var hud: MissionHud = guest.find_child("MissionHud", true, false)
	assert_str(hud.objective_text()).is_equal("Grab the bone")


func test_guest_grabs_and_delivers_for_the_session() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	var guest_player: Player = s[3]
	host.start("p:bone")
	await _ticks()
	guest_player.global_position = Vector3(30.5, 0, 0)
	assert_str(guest.prompt(guest_player.global_position)).is_equal("grab")
	assert_bool(guest.interact()).is_true()
	await _ticks()
	assert_int(host.state.holder).is_equal(GUEST)
	assert_int(guest.state.holder).is_equal(GUEST)
	assert_float(guest.holder_position().distance_to(guest_player.global_position)).is_less(0.01)
	guest_player.global_position = Vector3(0, 0, 60)
	await _ticks()
	assert_int(host.state.phase).is_equal(MissionState.Phase.SUCCEEDED)
	assert_int(guest.state.phase).is_equal(MissionState.Phase.SUCCEEDED)
	var hud: MissionHud = guest.find_child("MissionHud", true, false)
	assert_str(hud.flash_text()).is_equal("Got it!")
	assert_bool(host.progress.story_done("p", "the-bone")).is_true()
	assert_bool(guest.progress.story_done("p", "the-bone")).is_false()  # the guest's save is theirs


func test_the_holder_busted_drops_the_bone_and_the_other_player_finishes() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var host_player: Player = s[1]
	var guest: MissionRunner = s[2]
	var guest_player: Player = s[3]
	host.start("p:bone")
	await _ticks()
	guest_player.global_position = Vector3(30.5, 0, 0)
	guest.interact()
	await _ticks()
	guest_player.global_position = Vector3(20, 0, 10)
	guest.caught(guest_player.global_position)
	await _ticks()
	assert_bool(host.state.active()).is_true()  # the host is free: it goes on
	assert_int(host.state.holder).is_equal(0)
	assert_float(host.state.item_at.distance_to(Vector3(20, 0, 10))).is_less(0.01)
	var hud: MissionHud = guest.find_child("MissionHud", true, false)
	assert_str(hud.flash_text()).is_equal("You dropped the bone.")
	var host_hud: MissionHud = host.find_child("MissionHud", true, false)
	assert_str(host_hud.flash_text()).is_equal("Your partner dropped the bone.")
	guest_player.global_position = Vector3(-200, 0, 0)  # taken away
	host_player.global_position = Vector3(20.5, 0, 10)
	assert_str(host.prompt(host_player.global_position)).is_equal("pick up")
	host.interact()
	await _ticks()
	assert_int(host.state.holder).is_equal(Players.LOCAL_PEER_ID)
	host_player.global_position = Vector3(0, 0, 60)
	await _ticks()
	assert_int(guest.state.phase).is_equal(MissionState.Phase.SUCCEEDED)


func test_everyone_busted_fails_it() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var host_player: Player = s[1]
	var guest: MissionRunner = s[2]
	var guest_player: Player = s[3]
	host.start("p:bone")
	await _ticks()
	guest.caught(guest_player.global_position)
	host.caught(host_player.global_position)
	await _ticks()
	assert_int(host.state.phase).is_equal(MissionState.Phase.FAILED)
	assert_int(guest.state.phase).is_equal(MissionState.Phase.FAILED)


func test_a_guest_joining_mid_mission_sees_the_objective() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	host.start("p:bone")
	await _ticks()
	var late: MissionRunner = _one(Vector3(5, 0, 0), true)[0]
	late.apply_remote(host.snapshot(), [])  # as WorldSync sends a peer who joins
	var hud: MissionHud = late.find_child("MissionHud", true, false)
	assert_str(hud.objective_text()).is_equal("Grab the bone")
	assert_array(late.givers.keys()).contains_exactly(["p:bone"])
	assert_that(late.marker_xz()).is_equal(Vector2.INF)  # the beam follows on the next frame
	await _ticks()
	assert_that(late.marker_xz()).is_equal(Vector2(30, 0))


func test_a_holder_who_leaves_drops_the_bone_where_they_were() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	var guest_player: Player = s[3]
	host.start("p:bone")
	await _ticks()
	guest_player.global_position = Vector3(30.5, 0, 0)
	guest.interact()
	await _ticks()
	guest_player.global_position = Vector3(15, 0, 5)
	await _ticks()
	host.remotes = func() -> Dictionary: return {}  # they've gone
	host.remote_left(GUEST)
	assert_bool(host.state.active()).is_true()
	assert_int(host.state.holder).is_equal(0)
	assert_float(Vector2(host.state.item_at.x, host.state.item_at.z).distance_to(Vector2(15, 5))).is_less(0.01)


func test_a_guest_cannot_start_a_mission_that_is_not_offered() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	host.progress.saving = false
	host.progress.complete_mission("p", "bone", host.stories)  # the story is done: nothing offered
	host.refresh()
	host.remote_start(GUEST, "p:bone")
	assert_bool(host.state == null or not host.state.active()).is_true()


func test_a_holder_who_leaves_before_a_tick_drops_it_where_their_replica_was() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	host.start("p:bone")
	host.state.holder = GUEST  # picked up and gone before the host ticked them
	host.remote_left(GUEST, Vector3(12, 0, 34))
	assert_that(host.state.item_at).is_equal(Vector3(12, 0, 34))


func test_a_rejoining_guest_sends_its_status_again() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	var sent: Array = []
	guest.stars = func() -> int: return 2
	guest.send = func(what: String, args: Array) -> void: if what == "status": sent.append(args)
	host.start("p:bone")
	await _ticks()
	assert_int(sent.size()).is_equal(1)
	guest.set_mirror(false, Players.LOCAL_PEER_ID)
	guest.set_mirror(true, GUEST)
	guest.apply_remote(host.snapshot(), [{"event": "started"}])
	await _ticks()
	assert_int(sent.size()).is_equal(2)  # the same 2 stars, sent again for the new session


func test_a_little_heat_is_never_sent_as_none() -> void:
	assert_float(MissionRunner.status_heat(0.0)).is_equal(0.0)
	assert_float(MissionRunner.status_heat(0.005)).is_equal(0.0)
	assert_float(MissionRunner.status_heat(0.02)).is_equal(0.05)
	assert_float(MissionRunner.status_heat(0.62)).is_equal_approx(0.6, 0.001)


func test_malformed_requests_are_ignored() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var sync: WorldSync = auto_free(WorldSync.new())
	sync.missions = host
	sync.apply_mission_request(GUEST, "start", [42])
	sync.apply_mission_request(GUEST, "start", [])
	sync.apply_mission_request(GUEST, "caught", ["here"])
	sync.apply_mission_request(GUEST, "status", ["a", "b"])
	sync.apply_mission_request(GUEST, "nonsense", [])
	assert_bool(host.state == null or not host.state.active()).is_true()
	sync.apply_mission_request(GUEST, "start", ["p:nope"])
	assert_bool(host.state == null or not host.state.active()).is_true()


func test_leaving_the_session_runs_missions_alone_again() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	host.start("p:bone")
	await _ticks()
	assert_bool(guest.state.active()).is_true()
	guest.set_mirror(false, Players.LOCAL_PEER_ID)
	assert_bool(guest.state == null).is_true()
	guest.progress.load_saved()
	guest.refresh()
	assert_bool(guest.givers.has("p:bone")).is_true()


func test_a_guest_sees_the_finished_giver_wait_with_nothing_to_offer() -> void:
	var s := _session()
	var host: MissionRunner = s[0]
	var guest: MissionRunner = s[2]
	var guest_player: Player = s[3]
	host.start("p:bone")
	await _ticks()
	guest_player.global_position = Vector3(30.5, 0, 0)
	guest.interact()
	await _ticks()
	guest_player.global_position = Vector3(0, 0, 60)
	await _ticks()
	# A late guest gets the story_complete snapshot on its own (before succeeded)
	# (here the fixture's home is 60 m from the giver, so stand a late guest by the giver)
	var late: MissionRunner = _one(Vector3(0, 0, 2), true)[0]
	late.apply_remote(host.snapshot(), [{"event": "story_complete", "pack": "p", "story": "the-bone"}])
	assert_array(late.givers.keys()).contains_exactly(["p:bone"])
	assert_str(late.prompt(Vector3(0, 0, 1))).is_not_equal("talk")  # nothing more to offer
	assert_bool(late.map_markers().any(func(mk: Dictionary) -> bool: return mk["shape"] == "giver")).is_false()
