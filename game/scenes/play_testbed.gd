extends Node3D
## Play testbed: loads the Ottawa map pack, builds all chunks (static load,
## streaming comes later), and spawns the local player on foot beside the
## placeholder car on the Queensway. Press Y (interact) to get in and out.
##
## Command line (after `--`): --benchmark=<seconds> records frame times with
## vsync off, prints a summary and quits; --autodrive holds the throttle;
## --preset=deck|high forces a graphics preset; --screenshot=<path> saves a PNG
## at the end of the benchmark.

const PACK_ID := "code430.ottawa-centretown"
const CAR_SCENE := preload("res://actors/vehicles/placeholder_car.tscn")
const CAR_SCRIPT := preload("res://actors/vehicles/placeholder_car.gd")
const PLAYER_SCENE := preload("res://actors/player/player.tscn")
const ON_FOOT_OFFSET_M := 2.2
const GO_TO_STEP_M := 4.0  # "Go to": how far from the place, toward its street, the player stands
const GO_TO_CLEAR_M := 1.0  # and at least this far outside any building on the way
const GO_TO_GARAGE_BACK_M := 30.0  # a garage: at most this far back up its driveway to stand clear of buildings
const GO_TO_GARAGE_STREET_M := 120.0  # a garage with no clear ramp top: the nearest street within this
const TURF_GO_TO_OUT_M := 10.0  # "Go to" a turf: this far outside one of its corners
const FALL_BELOW_GROUND_M := 25.0  # this far under the terrain: fell out of the world
const GROUND_GUARD_MAX_ALTITUDE_M := 30.0  # a body (a helicopter) higher above the terrain needs no ground guard
const FOOT_RESET_REACH_M := 150.0  # on-foot reset: the nearest street within this, else the start
const FOOT_RESET_DY_M := 12.0  # prefer a street about level with the player (not a bridge overhead)
const BENCH_WARMUP_S := 3.0
const HORN_STARTLE_M := 25.0  # pedestrians this close turn to look when the horn sounds

@onready var _world: Node3D = $World
@onready var _camera: ChaseCamera = $ChaseCamera
@onready var _hud: Label = $HUD/Label
@onready var _prompt: Label = $HUD/Prompt
@onready var _net_timer: ProgressBar = $HUD/NetTimer
@onready var _interior_fade: ColorRect = $HUD/InteriorFade
@onready var _graph_view: RoadGraphDebugView = $GraphView
@onready var _minimap: Minimap = $HUD/Minimap
@onready var _overview: OverviewMap = $OverviewMap
@onready var _pause_menu: PauseMenu = $PauseMenu
@onready var _creator: CharacterCreator = $CharacterCreator
@onready var _report_form: ReportForm = $ReportForm
var _report_from_pause: bool = false  # where the report form returns to
var _billboards: Billboards = null
var _street_lights: StreetLights = null
var _obstacles: Billboards.Obstacles = null  # built once, shared by the billboards and the street lights
var _shop_signs: ShopSigns = null
const SESSION_SEED := 430  # until sessions carry their own seed
var _map_renderer: MapRenderer
var _occupancy := WorldOccupancy.new()
var _player_cars: Array[VehicleBody3D] = []
var _occupancy_samples: int
var _occupancy_totals: PackedFloat64Array = PackedFloat64Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
var _traffic: TrafficManager
var _traffic_cap: int = -1
var _peds: PedestrianManager
var _peds_cap: int = -1
var _parked: ParkedCars
var _parking_occupancy: float = -1.0  # --parking-occupancy=0..1: pin the share of full stalls (screenshots)
var _knockdown_every: float = 0.0  # --knockdown-every=S: benchmark knocks down the nearest pedestrian every S seconds
var _knockdown_timer: float = 0.0
var _knockdowns: int = 0
var _bench_falling: PackedFloat32Array = PackedFloat32Array()  # ragdolls simulating per frame after warm-up
var _player_sync: PlayerSync
var _world_sync: WorldSync
var _host_port: int = -1  # --host[=port]
var _join_address: String = ""  # --join=address[:port]
var _spawn_transform: Transform3D
var _keyboard: bool = false  # last input came from keyboard or mouse: show those hints
var _net_prompt_keyboard: bool = false
var _day_night: DayNight
var _weather: WeatherController
var _weather_pin: String = ""  # --weather=<state>: hold that state all session
var _weather_seed: int = -1  # --weather-seed=N; otherwise random per session (the host's travels to guests)
var _weather_start: String = ""  # --weather-start=<state>: begin there but keep the table running (the forecast shows)
var _vehicle_audio: VehicleAudio
var _kerb_feel := KerbFeel.new()
var _reset_ring: HoldRing
var _foot_reset_s: float = 0.0  # seconds reset has been held on foot; -1 once it fired
var _hit_feedback: PlayerHitFeedback
var _shooter: Shooter
var _combat_effects: CombatEffects
var _wanted: Wanted
var _stars_label: Label
## The top-right HUD (update-player-hud): the stars at one padding from the top and right
## edges, the round badges in a row under them, centred on one line, HUD_GAP apart.
const HUD_PAD := 20.0
const HUD_GAP := 8.0
const HUD_STARS_H := 36.0
const HUD_BADGE_PX := 44.0
var _seen_badge: SeenBadge
var _vitals: VitalsBadge
var _police: PoliceManager
var _ambulances: AmbulanceManager
var _ambulance_log: bool = false  # --ambulance-log: print calls and ambulances each second
var _banner: Label
var _banner_shown: int = 0  # counts banners, so only the latest one's timer hides it
var _lit_car: VehicleBody3D  # the car whose headlights the lights setting drives: the one driven last
var _radio: Radio
var _radio_start: String = ""  # --radio=<station id|off>: tune to it at start
var _record_music: String = ""  # --record-music=<path.wav>: record the Music bus, saved when the benchmark ends
var _music_recorder: AudioEffectRecord
var _ambience: AmbienceAudio
var _mute: bool = false
var _start_hour: float = -1.0  # --time=HH
var _day_minutes: float = -1.0  # --day-minutes=N

## Emitted once the map has loaded and the player is in it; `map_loaded` is then true.
signal map_ready
var map_loaded: bool = false
var _loading: LoadingScreen
var _pack: MapPack
var _interior_doors := InteriorDoors.new()
var _interior_loader: InteriorLoader
var _streamer: ChunkStreamer
var _first_playable_ms: int = -1
var _car: VehicleBody3D
var _player: Player
var _start_in_car: bool = false
var _bench_seconds: float = 0.0
var _bench_elapsed: float = 0.0
var _bench_frames: PackedFloat32Array = PackedFloat32Array()
var _bench_cpu: PackedFloat32Array = PackedFloat32Array()
var _bench_gpu: PackedFloat32Array = PackedFloat32Array()
var _bench_physics: PackedFloat32Array = PackedFloat32Array()  # each second's slowest physics process ms, after warm-up
var _bench_physics_next_s := 0.0  # bench time of the next physics reading
var _bench_clock := BenchClock.new()  # wall-clock frame times, slow motion, helicopter flight
var _bench_heli: FlyableHelicopter = null
var _max_fps: int = -1  # --max-fps=N: cap the frame rate (pacing experiments); -1 keeps the preset's
var _fly_reverse_at: float = -1.0  # --fly-reverse-at=S: flip the held stick S seconds into the benchmark
var _autodrive: bool = false
var _screenshot_path: String = ""
var _open_creator_at_start: bool = false  # --creator: open the character creator once loaded (screenshots)
var _police_log: bool = false  # --police-log: print the chase each second
var _wanted_at_start: int = 0  # --wanted=N: start with N stars (screenshots, chases on demand)
var _weapon_at_start: int = 0  # --weapon=1|2: hold the melee weapon or the gun from the start (screenshots)
var _shots_at_start: int = 0  # --shoot=N: aim and fire N times once the world is up (screenshots)
var _holdout: bool = false  # --holdout: a code-built firing range and scripted return fire (police firefight benchmarks)
var _fists_at_start: String = ""  # --fists=punch|kick: hold a punch or kick mid-move (screenshots)
var _officer_at_start: String = ""  # --officer=stagger|down|tagged: an officer in front, hit into that state (screenshots)
var _factions: FactionManager  # hostile crews on their turf (add-hostile-gang)
var _missions: MissionRunner  # story-pack missions (add-story-pack)
var _mission_at_start: String = ""  # --mission=pack:id starts it at spawn (screenshots, tests)
var _pickups: PickupManager  # health and armour lying about (add-pickups)
var _pickups_near: bool = false  # --pickups-near: one of each kind beside the start (screenshots)
var _pickups_under: bool = false  # --pickups-near=under: the health kit at the player's feet
var _vitals_at_start := Vector2(-1.0, -1.0)  # --vitals=H,A: health and armour at the start (screenshots)
var _heat_glyph: HeatGlyph
var _shout_label: Label
var _gang_at_start: int = -1  # --gang=N: a turf of N members and a leader around the player at start
var _turf_log: bool = false  # --turf-log: print each crew's state and heat every second
var _fly_at_start: bool = false  # --fly: start in the police helicopter on its pad (add-flyable-helicopter)
var _fly_at: Vector3 = Vector3.INF  # --fly-at=x,y,z: start flying it there instead (screenshots)
var _fly_input: Dictionary = {}  # --fly-input=x,z,climb,yaw: hold these controls (screenshots)
var _land_first_s: float = 0.0  # seconds the "Land first" hint still shows
var _wheel_at_start: int = -2  # --wheel=N: open the weapon wheel pointing at entry N (-1: none) (screenshots)
var _menu_at_start: String = ""  # --menu=game|coop|controls|options|settings[,keyboard]: open the pause menu on that tab (screenshots)
var _report_at_start: String = ""  # --report: open the report form once loaded; --report-send: and save/send it
var _report_title: String = ""  # --report-title=...: the title for --report-send (tests of the relay)
var _report_tags: PackedStringArray = []  # --report-tags=stuck,police: quick tags picked on the opened form
var _junction_report := false  # --junction-report: print bulging, gapped and hull junctions with x, z once loaded
var _free_camera: PackedFloat64Array = PackedFloat64Array()  # --camera=px,py,pz,tx,ty,tz: fixed camera for screenshots
var _fixed_cam: Camera3D = null
var hud_hidden: bool = false  # a scenario render (add-trailer-scenarios): no HUD in the shot
var mouse_free: bool = false  # a scenario render: never capture the mouse (the machine stays usable)
var scenario_anchors: PackedVector3Array = PackedVector3Array()  # where a scenario's camera and actors are: streamed in too
var _bus_share_override: float = -1.0  # --bus-share=0..1: fraction of traffic spawned as buses (screenshots)
enum Headlights { AUTO, ON, OFF }
var _headlights: int = Headlights.AUTO  # D-pad right / H cycles auto (dusk to dawn), on, off
var _start_position: Vector3 = Vector3.ZERO
var _bench_done: bool = false
var _autodrive_edge: RoadGraph.RoadEdge
var _autodrive_reverse: bool = false
var _autodrive_distance: float = 0.0
var _telemetry: bool = false
var _telemetry_next: float = 0.0
var _bumps: bool = false
var _last_vy: float = 0.0
const BUMP_THRESHOLD_MPS2 := 90.0
var _spawn_override: Vector3 = Vector3.INF
var _prewarm_facades: bool = false
var _pack_id: String = ""  # --pack=<id>; resolved against Settings.map_pack and PACK_ID at load
var _packs_pinned: PackedStringArray = PackedStringArray()  # --packs=id,id: the enabled non-map set for this run
var _lap: LapTimer  # laps across the pack's start line (add-proving-ground), local to this player
var _lap_label: Label
var _spawn_on_foot_at: Vector3 = Vector3.INF  # --spawn=x,y,z: the player starts on foot exactly here (a garage floor)
var _interior_at_start: String = ""  # --interior=back_room: start inside the first door's room
var _spawn_at_door: bool = false  # --spawn-at-door: stand outside the first door
var _car_id: String = ""  # --car=<vehicle id>: start in this catalogue vehicle (default: the catalogue's)
var _start_damage: float = 0.0  # --damage=N: the start car takes N health of hits around its body (screenshots)
var _road_label: String = ""
var _road_label_next: float = 0.0
var _open_map_on_start: bool = false
var _map_pick: String = ""  # --map-pick=kind[,n]: open that kind in the legend and pick place n
var _survey_path: String = ""  # --survey=<summary.json>: map survey spots to show (add-map-survey; turns on Tester options for the run)
## Arguments parsed before the command line's (the scenario player's, add-trailer-scenarios).
var extra_args: PackedStringArray = PackedStringArray()
var _go_to_pick: String = ""  # --go-to=kind[,n]: the legend's "Go to" on place n of that kind (turns on Tester options for the run)


func _ready() -> void:
	# Physics interpolation is on for the moving bodies only (they turn it on themselves): props,
	# pickups and markers placed by script would otherwise slide in from their old spot for a frame.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if SingleInstance.rejected:
		return  # another copy is running; this one is quitting, so load nothing
	# The testbed itself keeps running while the overview map pauses the game, so the
	# HUD, benchmark, and screenshot logic work with the map open. Children that must
	# freeze are set pausable explicitly.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	_camera.process_mode = Node.PROCESS_MODE_PAUSABLE
	_graph_view.process_mode = Node.PROCESS_MODE_PAUSABLE
	# A scenario's own arguments first (set before the testbed enters the tree, parsed here once
	# its nodes exist), then the command line's, which win.
	_parse_args(extra_args)
	_parse_args(OS.get_cmdline_user_args())
	# The loader discovered every pack at start; --packs=id,id pins the non-map set for this run.
	if not _packs_pinned.is_empty():
		PackLoader.pin(_packs_pinned)
	# --pack=<id> wins, then the saved map_pack setting, then the Ottawa default.
	if _pack_id.is_empty():
		_pack_id = PackLoader.start_map_id(Settings.map_pack if not Settings.map_pack.is_empty() else PACK_ID)
	if _prewarm_facades:
		set_process(false)
		set_physics_process(false)
		_prewarm_facade_cache()
		return
	_reset_ring = HoldRing.new()
	_reset_ring.name = "ResetRing"
	_reset_ring.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_reset_ring.position = Vector2(-20.0, -170.0)
	_reset_ring.text = "reset"
	$HUD.add_child(_reset_ring)
	_pause_menu.overview_map = _overview
	_pause_menu.quit_requested.connect(func() -> void: get_tree().quit())
	_pause_menu.character_requested.connect(_open_creator)
	_creator.profile_changed.connect(func(p: Dictionary) -> void: if _player != null: _player.apply_profile(p))
	_creator.closed.connect(_on_creator_closed)
	var report_config := ReportConfig.read()
	_report_form.store = ReportStore.new()
	_report_form.repo = report_config["repo"]
	_report_form.store.prune()
	# Reports go to the relay once one is configured; until then they are saved (and can be filed
	# in the browser on desktop).
	var relay := RelayClient.new()
	relay.name = "RelayClient"
	relay.store = _report_form.store
	relay.relay_url = report_config["relay_url"]
	add_child(relay)
	if relay.configured():
		_report_form.sender = relay
		relay.report_state_changed.connect(_report_form.on_report_state)
		relay.send_due()
	_pause_menu.report_requested.connect(func() -> void: _open_report(true))
	_report_form.closed.connect(_on_report_closed)
	_pause_menu.host_requested.connect(_host_game)
	_pause_menu.join_requested.connect(_join_game)
	Session.peer_joined.connect(func(_id: int, _info: Dictionary) -> void: _refresh_session_status())
	Session.peer_joined.connect(_on_interior_peer_joined)
	Session.peer_left.connect(func(_id: int) -> void: _refresh_session_status())
	Session.joined.connect(_on_joined)
	Session.refused.connect(func(reason: String) -> void: _pause_menu.set_status("join refused: " + reason); _set_mirror(false))
	Session.session_ended.connect(func() -> void: _pause_menu.set_status("offline"); _set_mirror(false); _begin_play_log())
	PackLoader.set_active_map(_pack_id)
	var dir := PackLoader.map_pack_dir(_pack_id)
	if dir == "":
		_hud.text = "Map pack %s not found.\nSearched: %s" % [_pack_id, "\n".join(PackLoader.dirs())]
		push_error(_hud.text)
		return
	print("packs: %s" % ", ".join(PackLoader.loaded_ids))
	_loading = LoadingScreen.new()
	add_child(_loading)
	_load_and_start(dir)  # on into the map once it has loaded, frames from now



## Warm the selected map's cache without running the testbed or starting the benchmark.
func _prewarm_facade_cache() -> void:
	if DisplayServer.get_name() != "headless":
		push_error("Facade prewarm requires --headless before the -- separator")
		get_tree().quit(2)
		return
	PackLoader.set_active_map(_pack_id)
	var dirs := PackLoader.district_dirs(_pack_id)
	var pack := MapPack.new()
	var start := Time.get_ticks_usec()
	if dirs.is_empty() or not await _load_pack(pack, dirs):
		push_error("Facade prewarm: could not load %s" % _pack_id)
		get_tree().quit(1)
		return
	var loaded := Time.get_ticks_usec()
	var built := await _build_cold_cache(pack)
	# The serial pass reads what the parallel build wrote and tiles anything it could not.
	var counts := pack.prewarm_facades()
	var written: int = built["cold"] - built["failed"]
	counts["hits"] -= written
	counts["misses"] += written
	var elapsed := Time.get_ticks_usec() - start
	print("facade prewarm: %s, %d chunks, %d hits, %d written, %d failed, %.2f s total (%.2f s map, %.2f s cache)" % [
		_pack_id, pack.facade_bounds.size(), counts["hits"], counts["misses"], counts["failed"],
		elapsed / 1000000.0, (loaded - start) / 1000000.0, (elapsed + start - loaded) / 1000000.0])
	print("facade prewarm source: %s %s" % [pack.manifest["version"], pack.pack_dir])
	get_tree().quit(0 if counts["failed"] == 0 else 1)


## Loads the map under the loading screen, then builds everything on it. Runs from _ready and
## finishes frames later: wait for `map_ready` (or `map_loaded`) before touching the map.
func _load_and_start(dir: String) -> void:
	var pack := MapPack.new()
	# The map's neighbouring districts, when installed, load with it as one map.
	if not await _load_pack(pack, PackLoader.district_dirs(_pack_id)):
		_hud.text = "Failed to load pack at %s%s" % [dir, (": " + pack.set_refusal) if pack.set_refusal != "" else ""]
		push_error(_hud.text)
		_end_loading()
		return
	_pack = pack
	_interior_doors.setup(pack)
	_interior_doors.add_meshes(_world)
	_interior_loader = InteriorLoader.new(pack)
	_interior_loader.name = "InteriorLoader"
	_interior_loader.entered.connect(_log_interior_entered)
	_world.add_child(_interior_loader)
	if not _pack.districts.is_empty():
		print("districts: %s, %d crossings joined" % [", ".join(_pack.districts), _pack.joined_crossings])
	VehicleCatalogue.merge_pack_dir(dir)  # a pack may add vehicles
	_lap = LapTimer.new()
	if _lap.load(dir):
		_lap_label = Label.new()
		_lap_label.name = "Lap"
		_lap_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_lap_label.position = Vector2(-220.0, 12.0)
		_lap_label.size = Vector2(440.0, 36.0)
		_lap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_lap_label.add_theme_font_size_override("font_size", 26)
		_lap_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
		_lap_label.add_theme_color_override("font_shadow_color", Color.BLACK)
		_lap_label.visible = false
		$HUD.add_child(_lap_label)
	await _build_cold_cache(_pack)
	await _loading_step(0.8, "Building the streets around you...")
	var t0 := Time.get_ticks_msec()
	_streamer = ChunkStreamer.new()
	_streamer.name = "Streamer"
	_streamer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_streamer)
	_streamer.setup(_pack, _world)
	print("testbed: streamer ready (%d chunks indexed, glb cache %s) in %d ms" % [_pack.chunk_coords().size(), _streamer.use_glb, Time.get_ticks_msec() - t0])
	if _junction_report:
		print(JunctionReport.format(JunctionReport.analyse(_pack)))
	_graph_view.set_graph(_pack.graph)
	_car = CAR_SCENE.instantiate()
	_car.set("vehicle_id", _car_id)
	_car.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_car)
	_player_cars.append(_car)
	var spawn := _pack.spawn_transform()
	var spawn_edge: RoadGraph.RoadEdge = _pack.spawn_edge()
	var spawn_reverse := false
	var spawn_distance := 20.0
	if _spawn_override != Vector3.INF:
		var hit := _pack.graph.nearest_edge(_spawn_override, 200.0)
		if not hit.is_empty():
			spawn = _spawn_on_edge(hit)
			spawn_edge = hit["edge"]
			spawn_distance = RoadGeometry.length_xz(spawn_edge.polyline.slice(0, int(hit["segment"]) + 1)) + float(hit["t"]) if hit.has("t") else 0.0
	await _loading_step(0.86, "Building where you start...")
	FacadeTiler.warm_assets()  # first use of a cached batch needs no asset import while driving
	# Compile every facade and house material behind the loading screen, not on first sight.
	var t_warm := Time.get_ticks_msec()
	var warm := FacadeTiler.warm_render(_world, Transform3D(Basis.IDENTITY, spawn.origin) if _camera == null else _camera.global_transform)
	for i: int in range(2):
		await get_tree().process_frame
	warm.queue_free()
	print("testbed: facade shaders warmed in %d ms" % (Time.get_ticks_msec() - t_warm))
	var t_ring := Time.get_ticks_msec()
	var ring := _streamer.build_now(spawn.origin)
	var start_door: InteriorDoors.Door = _start_door()
	if start_door != null:
		ring += _streamer.build_now(start_door.standing_point)
	await _loading_step(0.9, "Fitting car doors...")
	var t_doors := Time.get_ticks_msec()
	var door_models := CAR_SCRIPT.prepare_doors()
	print("testbed: doors cut for %d models in %d ms" % [door_models, Time.get_ticks_msec() - t_doors])
	CharacterClips.load_all()  # add-character-animations: parsed here, not on the first crouch
	_first_playable_ms = Time.get_ticks_msec() - t0
	print("testbed: spawn ring %d chunks in %d ms; first playable at %d ms" % [ring, Time.get_ticks_msec() - t_ring, _first_playable_ms])
	_spawn_transform = spawn
	_car.recover_callback = _recover_car
	_car.global_transform = spawn
	_car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	if _start_damage > 0.0:
		_damage_around(_car, _start_damage)
	_car.set_spawn(spawn)
	_camera.target = _car
	_camera.global_position = spawn.origin + spawn.basis.z * 8.0 + Vector3.UP * 3.0
	_start_position = spawn.origin
	_player = PLAYER_SCENE.instantiate()
	_player.process_mode = Node.PROCESS_MODE_PAUSABLE
	_player.profile = CharacterStore.last_or_random()
	Session.local_profile = _player.profile
	add_child(_player)
	_player.global_position = _on_foot_start(spawn)
	if _spawn_on_foot_at != Vector3.INF:
		_player.global_position = _spawn_on_foot_at
	if start_door != null:
		_player.global_position = start_door.standing_point
		_player.reset_facing(atan2(start_door.outward.x, start_door.outward.z))
		_player.reset_physics_interpolation()
	_player.entered_vehicle.connect(_on_entered_vehicle)
	_player.exited_vehicle.connect(_on_exited_vehicle)
	_player.take_vehicle_requested.connect(_on_take_vehicle_requested)
	_player.interact_requested.connect(_on_interact_requested)
	if start_door == null and (_start_in_car or _autodrive):
		_player.enter_vehicle(_car)
	else:
		_player.activate_camera()
	await _loading_step(0.92, "Adding traffic and people...")
	_setup_maps()
	_setup_traffic()
	_setup_pedestrians()
	_setup_day_night()  # before the parked cars, which fill their stalls for the clock's hour
	_begin_play_log()
	if start_door != null and _interior_at_start == start_door.kit_id:
		_interior_loader.enter(_player, start_door)
	if _player.is_driving():
		PlayLog.vehicle_entered(_player.vehicle)
	_setup_parked_cars()
	_setup_audio()
	_setup_combat()
	_setup_net()
	_setup_billboards()
	_setup_street_lights()
	_setup_shop_signs()
	ContentMode.mode_changed.connect(func(_id: String) -> void:
		_refresh_session_status()
		if _vitals != null:
			_vitals.queue_redraw())  # the health glyph and accent follow the tone
	if _open_creator_at_start:
		get_tree().create_timer(1.5).timeout.connect(_open_creator)
	if _wanted_at_start > 0 and _wanted != null:
		get_tree().create_timer(1.0).timeout.connect(func() -> void: _wanted.set_stars(_wanted_at_start))
	if _weapon_at_start > 0 and _shooter != null:
		get_tree().create_timer(1.2).timeout.connect(_demo_fire)
	if _holdout and _shooter != null and _police != null:
		get_tree().create_timer(0.5).timeout.connect(_start_holdout)
	if _wheel_at_start > -2 and _shooter != null:
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			_shooter.wheel.open_wheel()
			_shooter.wheel.select(_wheel_at_start))
	if _officer_at_start != "" and _police != null:
		get_tree().create_timer(1.5).timeout.connect(func() -> void: _police.demo_officer(_officer_at_start, _player))
	if _fly_at_start and _police != null:
		get_tree().create_timer(1.2).timeout.connect(_start_flying)
	if _fists_at_start != "" and _shooter != null:
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			if _shooter.held != null:
				_shooter.held.hold_move = _fists_at_start
				_shooter.held.hold_t = 0.45 if _fists_at_start == "punch" else 0.58)
	if _menu_at_start != "":
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			_pause_menu.open()
			_pause_menu.showing_pad = not _menu_at_start.ends_with(",keyboard")
			var want := _menu_at_start.get_slice(",", 0).to_lower().replace("-", "")
			var index := 0
			for i in range(PauseMenu.TABS.size()):
				if PauseMenu.TABS[i].to_lower().replace("-", "") == want:
					index = i
			_pause_menu.show_tab(index))
	if _report_at_start != "":
		get_tree().create_timer(2.0).timeout.connect(func() -> void:
			_pause_menu.capture()
			_open_report(false)
			if _report_title != "":
				_report_form._title.text = _report_title
			for tag in _report_tags:
				_report_form.toggle_tag(tag)
			if _report_at_start == "send":
				print("report: saved %s" % _report_form.send()))
	if _free_camera.size() == 6:
		var cam := Camera3D.new()
		cam.far = 8000.0
		add_child(cam)
		cam.global_position = Vector3(_free_camera[0], _free_camera[1], _free_camera[2])
		cam.look_at(Vector3(_free_camera[3], _free_camera[4], _free_camera[5]), Vector3.UP)
		cam.current = true
		_fixed_cam = cam
	_autodrive_edge = spawn_edge
	_autodrive_reverse = spawn_reverse
	_autodrive_distance = spawn_distance
	if _bench_seconds > 0.0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if _max_fps >= 0:
		Engine.max_fps = _max_fps
	_end_loading()
	map_loaded = true
	map_ready.emit()



## Loads `dirs` into `pack` on a thread, moving the loading bar with the pack's own progress
## (the first 80% of the bar). Returns whether it loaded.
func _load_pack(pack: MapPack, dirs: PackedStringArray) -> bool:
	SurfaceDetail.preset()  # the graphics preset, read here: the thread may not reach Settings
	VegetationBuilder.read_preset()
	FacadeTiler.read_preset()
	if DisplayServer.get_name() == "headless":
		# The headless renderer isn't thread-safe (see ChunkStreamer.threaded): tests load the map
		# on the main thread, so building materials and meshes never races the rest of the tree.
		var started := Time.get_ticks_msec()
		var loaded: bool = pack.load_districts(dirs)
		print("testbed: map loaded in %d ms (main thread, headless)" % (Time.get_ticks_msec() - started))
		return loaded
	var thread := Thread.new()
	thread.start(pack.load_districts.bind(dirs))
	var t0 := Time.get_ticks_msec()
	while thread.is_alive():
		_loading.set_progress(pack.progress * 0.8, "Loading " + pack.progress_text if pack.progress_text != "" else "Loading...")
		await get_tree().process_frame
	var ok: bool = thread.wait_to_finish()
	var slowest := pack.step_times.duplicate()
	slowest.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	print("testbed: map loaded in %d ms; slowest: %s" % [Time.get_ticks_msec() - t0, ", ".join(slowest.slice(0, 3).map(func(x: Array) -> String: return "%s %d ms" % [x[0], int(x[1])]))])
	return ok


## Builds the facade chunks missing from the cache behind a loading step (ColdCacheBuild).
func _build_cold_cache(pack: MapPack) -> Dictionary:
	return await ColdCacheBuild.run(pack, _loading, get_tree())


## Moves the bar to `fraction` on `text`, and lets it draw before the next blocking step.
func _loading_step(fraction: float, text: String) -> void:
	if _loading == null:
		return
	_loading.set_progress(fraction, text)
	await get_tree().process_frame
	await get_tree().process_frame


func _end_loading() -> void:
	if _loading != null:
		_loading.queue_free()
		_loading = null

func _on_entered_vehicle(car: VehicleBody3D) -> void:
	PlayLog.vehicle_entered(car)
	if not _player_cars.has(car):
		_player_cars.append(car)
	if _vehicle_audio != null and not (car is FlyableHelicopter):
		_vehicle_audio.attach(car)  # the engine follows the player into whichever car they take (the helicopter has its rotor)
	if _radio != null:
		_radio.car_entered(car)  # tunes to the car's own station
	_camera.target = car
	_camera.global_position = car.global_position + car.global_basis.z * 7.5 + Vector3.UP * 3.0
	_camera.current = true
	_minimap.player = car
	_overview.player = car
	_set_map_heading(false)


func _on_take_vehicle_requested(traffic_body: Node3D) -> void:
	if traffic_body is FlyableHelicopter:
		_world_sync.request_take_helicopter()  # a guest's copy of the host's helicopter: the host answers
		return
	if _parked != null and traffic_body.has_meta("parked_key"):
		if Session.is_client():
			_world_sync.request_take_parked(str(traffic_body.get_meta("parked_key")))  # the host answers via _on_take_granted
			return
		var parked_car := _parked.take(traffic_body)
		if parked_car != null:
			_report_theft(parked_car.global_position)
			_player.begin_enter(parked_car)  # in through the driver's door, as into any car
		return
	if _traffic == null or not (traffic_body is TrafficCar):
		return
	if Session.is_client():
		_world_sync.request_take(traffic_body.global_position)  # the host owns the car; answer in _on_take_granted
		return
	var car := _traffic.take_car(traffic_body as TrafficCar)
	if car != null:
		_report_theft(car.global_position)
		_player.begin_enter(car)  # in through the driver's door, as into any car


## --fly / --fly-at: into the police helicopter (taken from its pad, or placed in the air at
## `_fly_at`), out of the start car first.
func _start_flying() -> void:
	var heli := _police.park_helicopter()
	if heli == null:
		return
	if _fly_at != Vector3.INF:
		heli.place_at(Transform3D(Basis(), _fly_at))
	_streamer.build_now(heli.global_position)
	if _player.is_driving() and not _player.try_exit_vehicle():
		_player.vehicle.driver_peer_id = 0
		_player.vehicle = null
	_player.enter_vehicle(heli)
	heli.test_input = _fly_input
	_bench_heli = heli
	_bench_clock.watch_helicopter(heli)
	print("fly: in the helicopter at (%.0f, %.0f, %.0f), input %s" % [heli.global_position.x, heli.global_position.y, heli.global_position.z, _fly_input])


## Guest: the host gave them its helicopter (add-flyable-helicopter): theirs, from where it stood.
func _on_helicopter_granted(t: Transform3D) -> void:
	if _police == null or _player.is_driving():
		return
	var heli := _police.fly_granted_helicopter(t)
	_wanted.report("aircraft_theft", heli.global_position, true)
	_player.enter_vehicle(heli)


## A car was taken at `at`: a theft, if the police see it.
func _report_theft(at: Vector3) -> void:
	if _wanted != null and _wanted.police_sees(at):
		_wanted.report("theft", at)


func _on_take_granted(t: Transform3D, color: Color, vehicle_id: String, station: String) -> void:
	var car: VehicleBody3D = TrafficManager.DRIVABLE_CAR_SCENE.instantiate()
	car.set("body_color", color)
	car.set("vehicle_id", vehicle_id)
	car.set("radio_station", station)  # the host's pick, so the car plays the same on every peer
	add_child(car)
	car.global_transform = t.translated_local(Vector3(0.0, 0.1, 0.0))
	car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	car.set_spawn(car.global_transform)
	_report_theft(car.global_position)
	if not _player.is_driving() and not _player.in_car_move():
		_player.begin_enter(car)  # in through the driver's door, as into any car


func _on_exited_vehicle(_car_left: VehicleBody3D) -> void:
	if _radio != null:
		_radio.car_exited()
	_player.activate_camera()
	_minimap.player = _player
	_overview.player = _player
	_set_map_heading(true)


func _setup_day_night() -> void:
	_day_night = DayNight.new()
	_day_night.name = "DayNight"
	_day_night.process_mode = Node.PROCESS_MODE_PAUSABLE
	if _start_hour >= 0.0:
		_day_night.load_config()
		_day_night.config["start_hour"] = _start_hour
	if _day_minutes > 0.0:
		if _day_night.config.is_empty():
			_day_night.load_config()
		_day_night.config["day_minutes"] = _day_minutes
	add_child(_day_night)
	_day_night.grid_rotation_deg = MapGrid.rotation_of(_pack.manifest)
	_day_night.setup($Sun as DirectionalLight3D, ($WorldEnvironment as WorldEnvironment).environment)
	_day_night.register_shader(_pack.building_material as ShaderMaterial, true)
	_day_night.register_shader(KitPieces.glass_material(), true)
	_day_night.register_emissive(VehicleMesh.light_material(), VehicleMesh.LIGHT_NIGHT_ENERGY)
	_day_night.register_emissive(VehicleMesh.tail_material(), VehicleMesh.LIGHT_NIGHT_ENERGY * 0.6)
	if _traffic != null and _traffic.tail_material != null:
		_day_night.register_shader(_traffic.tail_material)
	_day_night.register_shader(SignalHeads.head_material())
	var preset: Dictionary = Settings.presets.get(Settings.current_preset_name, {})
	_car.add_headlights(bool(preset.get("headlight_shadows", false)))
	_day_night.cloud_layers = int(preset.get("cloud_layers", 1))
	_day_night.cloud_shadows = bool(preset.get("cloud_shadows", false))
	_setup_horizon(preset)
	_setup_weather()


var _horizon_material: ShaderMaterial


## A preset switch (the settings menu) moves the horizon's fade.
func _on_preset_for_horizon(_preset_name: String, preset: Dictionary) -> void:
	if _horizon_material != null:
		Horizon.apply_preset(_horizon_material, preset)


## Ground past the map's edge and the invisible walls on it (add-map-horizon).
func _setup_horizon(preset: Dictionary) -> void:
	var extent := _pack.map_extent()
	if extent.is_empty():
		return
	var t0 := Time.get_ticks_msec()
	var samples := extent.samples(_pack.ground_height)
	var horizon := Horizon.build(extent, samples, _pack.ground_height, preset)
	add_child(horizon)
	var mat := horizon.material_override as ShaderMaterial
	_day_night.register_shader(mat, true)
	_horizon_material = mat
	Settings.preset_applied.connect(_on_preset_for_horizon)
	var low := INF
	var high := -INF
	for sm: Dictionary in samples:
		low = minf(low, float(sm["h"]))
		high = maxf(high, float(sm["h"]))
	if samples.is_empty():
		low = 0.0
		high = 0.0
	add_child(Horizon.build_walls(extent, low, high))
	print("horizon: %d edge runs, %d samples, %d triangles in %d ms" % [extent.edges().size(), samples.size(),
		(horizon.mesh as ArrayMesh).surface_get_array_len(0) / 3, Time.get_ticks_msec() - t0])


## The weather rides on the clock: seeded table, or one state held by --weather=.
func _setup_weather() -> void:
	_weather = WeatherController.new()
	_weather.name = "Weather"
	_weather.process_mode = Node.PROCESS_MODE_PAUSABLE
	_weather.day_night = _day_night
	_weather.bias_wet = ContentMode.flag("weather_bias")
	var seed := _weather_seed if _weather_seed >= 0 else randi()
	if _weather_pin != "" and not _weather.load_data():
		return
	if _weather_pin != "" and not _weather.states.has(_weather_pin):
		push_warning("--weather=%s is not a state; known: %s" % [_weather_pin, ", ".join(_weather.states.keys())])
		_weather_pin = ""
	_weather.setup(seed, _weather_pin if _weather_pin != "" else _weather_start, _weather_pin != "")
	_weather.ground_snow_changed.connect(_streamer.set_snow)
	_streamer.set_snow(_weather.has_ground_snow())
	add_child(_weather)
	_pause_menu.weather = _weather  # the Testing tab (add-world-menu)
	_pause_menu.day_night = _day_night
	_setup_weather_strip()  # the maps were wired before the sky existed
	# Outputs: the shared ground, terrain and facade materials take wetness and snow; the
	# particle box follows the camera; traffic reads the speed table.
	for m in [_pack.road_material, _pack.marking_material, _pack.sidewalk_material, _pack.terrain_material, _pack.building_material, _pack.underpass_material]:
		if m is ShaderMaterial:
			_weather.surfaces.append(m)
	var precip := Precipitation.new()
	precip.name = "Precipitation"
	precip.configure(Settings.presets.get(Settings.current_preset_name, {}))
	add_child(precip)
	_weather.precipitation = precip
	if _traffic != null:
		_weather.traffic = _traffic
		_weather.speed_table = _traffic.config.get("weather_speed_factor", {})


func _setup_audio() -> void:
	if _mute:
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	_vehicle_audio = VehicleAudio.new()
	_vehicle_audio.name = "VehicleAudio"
	_vehicle_audio.attach(_car)
	_radio = Radio.new()
	_radio.name = "Radio"
	add_child(_radio)
	_pause_menu.radio = _radio
	if _radio_start != "":
		_radio.select(_radio_start if _radio_start == Radio.OFF or _radio_start.contains(".") else "code430.base." + _radio_start)
	if _player != null and _player.is_driving():
		_radio.car_entered(_player.vehicle)
	if _record_music != "":
		_music_recorder = AudioEffectRecord.new()
		AudioServer.add_bus_effect(AudioServer.get_bus_index("Music"), _music_recorder)
		_music_recorder.set_recording_active(true)
	_ambience = AmbienceAudio.new()
	_ambience.name = "Ambience"
	_ambience.traffic = _traffic
	add_child(_ambience)
	if _weather != null:
		_weather.ambience = _ambience


## --holdout: builds the firing range where the player stands, puts them on its dock with the
## gun out and lets the range return fire for them (see HoldoutRange).
func _start_holdout() -> void:
	if _player.is_driving():
		_player.try_exit_vehicle()
	var at := _player.global_position
	at.y = _pack.ground_height(at.x, at.z)
	var holdout := HoldoutRange.new()
	holdout.name = "HoldoutRange"
	holdout.process_mode = Node.PROCESS_MODE_PAUSABLE  # the testbed itself always runs; the range stops with the game
	add_child(holdout)
	var stand := holdout.build(at, _player._yaw)
	_player.global_position = stand + Vector3.UP * 0.2
	_player.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	_player.velocity = Vector3.ZERO
	_shooter.weapons.slot = 2
	_shooter.weapons.refill()
	holdout.player = _player
	holdout.shooter = _shooter
	holdout.police = _police
	print("holdout: range built at (%.0f, %.1f, %.0f), tone %s" % [stand.x, stand.y, stand.z, ContentMode.current])


## --weapon / --shoot: holds a weapon, aims and fires a few times for screenshots.
func _demo_fire() -> void:
	_shooter.weapons.slot = _weapon_at_start
	_shooter.hold_aim = _shots_at_start > 0 and _weapon_at_start != 1  # melee swings without aiming
	for i in range(_shots_at_start):
		_player.aiming = true
		_shooter._cooldown = 0.0
		_shooter._reload_left = 0.0
		_shooter.pull_trigger()
		await get_tree().create_timer(0.25).timeout
		if i % 3 == 2:
			_player._yaw += 0.15  # spread the marks along the wall
	_player.aiming = true


## Weapons on foot (add-weapons-and-combat): the shooter, its marks and sounds, and the HUD
## line and reticle.
## The top of a badge `h` tall in the badge row, so every badge centres on one line.
static func _badge_row_y(h: float) -> float:
	return HUD_PAD + HUD_STARS_H + HUD_GAP + (HUD_BADGE_PX - h) * 0.5


func _update_stars() -> void:
	var text := _wanted.stars_text()  # health and armour are on the vitals badge (update-player-hud)
	_stars_label.text = text


## Commits the existing accepted-hit outcome and sends one local presentation and log event.
func _receive_player_hit(hit: PlayerHit) -> void:
	if hit.restraint_s > 0.0:
		if not _player.apply_police_net(hit.restraint_s, float(_police.cfg("net_tap_cut_s", 0.35)),
				float(_police.cfg("net_immunity_s", 2.5))):
			return
		var fields := _police.net_landing_officers(_player.global_position)
		fields["net_s"] = hit.restraint_s
		fields["refreshed"] = false
		PlayLog.event("player_netted", fields, _player.global_position)
	var applied_damage: float = hit.damage if ContentMode.flag("lethal_weapons") else 0.0
	var contact: Vector3 = hit.contact_on(_player)
	var toward: Vector3 = hit.toward_source(contact)
	var direction: String = PlayerHit.direction(_player.aim_transform().basis, toward)
	var severity: String = _hit_feedback.severity(hit, applied_damage)
	var terminal: bool = false
	if applied_damage > 0.0:
		_player.health -= _player.absorb_with_armour(applied_damage)  # armour first (add-pickups)
		_update_stars()
		terminal = _player.health <= 0.0
	PlayLog.event("player_hit", {
		"tone": ContentMode.current, "source_kind": hit.source_kind, "impact": hit.impact,
		"direction": direction, "severity": severity, "damage": applied_damage, "location": hit.location,
	}, contact)
	if terminal:
		_caught("wasted")
	else:
		_player.refresh_low_health()
	_hit_feedback.present(hit, direction, contact, toward, severity, terminal)


func _log_player_low_health(entered: bool, fraction: float) -> void:
	PlayLog.event("player_low_health", {
		"tone": ContentMode.current, "entered": entered, "health_fraction": fraction,
	}, _player.global_position)


func _log_net_release(held_s: float, taps: int, escaped: bool) -> void:
	PlayLog.event("net_escaped" if escaped else "net_expired", {"held_s": held_s, "taps": taps}, _player.global_position)


## Busted or wasted: a banner, the wanted level and the police cleared, health and weapons
## refilled, and the player respawned on foot.
func _caught(how: String) -> void:
	if _missions != null:
		_missions.caught(_player.global_position)  # the carried item drops here
	var fields: Dictionary = {}
	if how == "busted":
		fields = {"netted": _police.arrest_was_netted(), "reach_s": _police.arrest_reach_seconds()}
	PlayLog.event(how, fields)
	# Taken to the nearest police station when busted, the nearest hospital when wasted
	# (add-emergency-services); the start when the pack has none.
	var place := Services.nearest(_pack.services, "hospital" if how == "wasted" else "police", _player.global_position)
	var arrive_at := Services.arrival(place, _pack.graph) if place != null else _pack.spawn_transform().origin
	var text := "WASTED" if how == "wasted" else "BUSTED"
	if not ContentMode.flag("lethal_weapons"):
		text = "CAUGHT! Fined for mischief"
	if place != null and place.name != "":
		text += "\n" + place.name
	_show_banner(text)
	_police.reset()
	if _ambulances != null:
		_ambulances.reset()
	_wanted.clear()
	_place_player(arrive_at)
	_player.health = _player.max_health
	_player.armour = 0.0
	_player.exit_vehicle()
	_player.refresh_low_health()
	_shooter.reset()
	_shooter.weapons.refill()
	_update_stars()


## "Go to" from the map legend (add-world-menu, Tester options): the player on foot a few
## metres from the place toward its street, facing the street; refused while wanted.
func _go_to_place(place: Services.Place) -> void:
	if _wanted != null and _wanted.stars > 0:
		_overview.legend.show_note("Lose the police first")
		return
	var at := place.at
	var toward := Vector3.ZERO
	var street_yaw: float = NAN
	var node: RoadGraph.RoadNode = _pack.graph.nodes.get(place.road_node) if place.road_node != "" else null
	if place.kind == "turf" and _factions != null:
		# Outside a corner of the turf, facing in: arriving among the crew starts the fight
		# before the player has looked around.
		for t: Turf in _factions.turfs:
			if "turf:%s" % t.id == place.id:
				var corner := turf_arrival(t.bounds(), _pack.buildings)
				at = Vector3(corner.x, at.y, corner.y)
				street_yaw = atan2(at.x - t.centre.x, at.z - t.centre.y)
				node = null
	var keep_height := place.kind.begins_with("survey_")
	if place.kind == "garage":
		# A garage's place is the middle of its outline, under the building above it: arriving there
		# stood the player inside that building (#390). Arrive at the top of its ramp, or on the
		# nearest street, instead.
		var dest := garage_destination(place.at, place.id, _pack.garages, _pack.buildings, _pack.graph)
		if not dest.is_empty():
			at = dest[0]
			street_yaw = dest[1]
			node = null
			keep_height = true
	if node != null:
		toward = Vector3(node.position.x - at.x, 0.0, node.position.z - at.z)
	if toward.length() > 1.0:
		at = go_to_point(at, node.position, _pack.buildings)
		street_yaw = atan2(-toward.x, -toward.z)
	# A survey spot keeps its own height: the surface it was found on (a deck, a ramp), not the
	# terrain under it.
	if not keep_height:
		at.y = _pack.ground_height(at.x, at.z)
	_overview.close()
	if _player.is_driving():
		_player.try_exit_vehicle()
	_place_player(at, street_yaw)
	PlayLog.event("go_to", {"kind": place.kind, "id": place.id}, _player.global_position)


## Puts the player on foot 1 m above `at`, building the ground there first: after a jump across
## the map the chunk's collision may not have streamed in yet, and the player fell through it.
## The streamer's anchor moves there at once too: still on the old position, its next update
## could downgrade the chunks just built (dropping their collision) as far away (#81).
func _place_player(at: Vector3, heading: float = NAN) -> void:
	_player.abort_car_move()  # a move under way would carry the player back to its car
	if _interior_loader != null:
		_interior_loader.leave(_player)
	_player.clear_police_net()
	if _police != null:
		_police.cancel_net_flight()
	_streamer.anchors = PackedVector3Array([at])
	_streamer.build_now(at)
	_player.global_position = at + Vector3.UP * 1.0
	_player.velocity = Vector3.ZERO
	if is_nan(heading):
		_player.reset_facing()
	else:
		_player.global_rotation.y = heading
		_player.reset_facing(0.0)
	_player.reset_physics_interpolation()  # placed and turned, not moved: no slide or swing from the old pose


## Where the player stands at the start: on the shoulder beside the start car, not in it.
func _on_foot_start(spawn: Transform3D) -> Vector3:
	return spawn.origin + spawn.basis.x * ON_FOOT_OFFSET_M + Vector3.UP * 0.2


## Safety net: a player (on foot, or in the car they drive) more than FALL_BELOW_GROUND_M under
## the terrain (deeper than any garage or tunnel) has fallen out of the world; they go back to the
## nearest road, a car facing along it at rest.
func _catch_fallen_player() -> void:
	if _player == null or (_interior_loader != null and _interior_loader.is_inside()):
		return
	var car := _player.vehicle as RigidBody3D if _player.is_driving() and is_instance_valid(_player.vehicle) else null
	var p := car.global_position if car != null else _player.global_position
	var ground := _pack.ground_height(p.x, p.z)
	if is_nan(ground) or p.y > ground - FALL_BELOW_GROUND_M:
		return
	var hit := _pack.graph.nearest_edge(p, 120.0)
	var at: Vector3 = hit["point"] if not hit.is_empty() else Vector3(p.x, ground, p.z)
	PlayLog.event("fell_out", {"driving": car != null}, p)
	print("player fell out of the world at %s; back to %s" % [p.round(), at.round()])
	if car == null:
		_place_player(at)
		return
	put_back_fallen_vehicle(car, at, hit, _streamer)


## The bodies the ground guard follows: `positions` less any more than
## GROUND_GUARD_MAX_ALTITUDE_M over the terrain (a helicopter in flight, local or remote). The
## terrain height, not a ground ray: a ray finds nothing over a chunk that is not solid yet.
static func ground_guard_bodies(positions: PackedVector3Array, pack: MapPack) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in positions:
		var ground := pack.ground_height(p.x, p.z)
		if is_nan(ground) or p.y - ground <= GROUND_GUARD_MAX_ALTITUDE_M:
			out.append(p)
	return out


## Puts a fallen vehicle on the road at `at` (nearest_edge's `hit`), facing along it the way it
## was heading, at rest, with the ground there built first.
static func put_back_fallen_vehicle(vehicle: RigidBody3D, at: Vector3, hit: Dictionary, streamer: ChunkStreamer) -> void:
	streamer.anchors = PackedVector3Array([at])
	streamer.build_now(at)
	var t := Transform3D(Basis(Vector3.UP, fallen_car_yaw(hit, vehicle.global_basis)), at + Vector3.UP * 0.5)
	if vehicle is FlyableHelicopter:
		(vehicle as FlyableHelicopter).place_at_rest(t)
		return
	vehicle.global_transform = t
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.angular_velocity = Vector3.ZERO
	vehicle.reset_physics_interpolation()  # placed, not moved: no slide from the old spot


## The yaw a fallen car is put back with: along the road at `hit` (nearest_edge's result), in
## the direction closer to the car's own heading; with no road, the car's own heading.
static func fallen_car_yaw(hit: Dictionary, car_basis: Basis) -> float:
	var forward := -car_basis.z
	var own := atan2(-forward.x, -forward.z)
	if hit.is_empty():
		return own
	var pl: PackedVector3Array = (hit["edge"] as RoadGraph.RoadEdge).polyline
	var i := clampi(int(hit.get("segment", 0)), 0, pl.size() - 2)
	var along := Vector3(pl[i + 1].x - pl[i].x, 0.0, pl[i + 1].z - pl[i].z)
	if along.length() < 0.01:
		return own
	if along.dot(Vector3(forward.x, 0.0, forward.z)) < 0.0:
		along = -along
	return atan2(-along.x, -along.z)


## On foot, holding reset (R3 / R, like a stuck car) for the hold time puts the player on the
## nearest street (the start if none is near), so a player stuck somewhere, even in a building's
## wall, needn't restart the game. Returns the hold's progress (0..1) for the HUD ring.
func _step_foot_reset(held: bool, delta: float) -> float:
	if not held:
		_foot_reset_s = 0.0
		return 0.0
	if _foot_reset_s < 0.0:
		return 0.0  # already reset on this hold
	_foot_reset_s += delta
	if _foot_reset_s < Controls.hold_s():
		return _foot_reset_s / Controls.hold_s()
	_foot_reset_s = -1.0
	if _interior_loader == null or not _interior_loader.leave(_player):
		_place_player(foot_reset_point(_pack.graph, _player.global_position, _on_foot_start(_pack.spawn_transform()) - Vector3.UP * 1.0))
	return 0.0


## Where "Go to" puts the player for the garage whose parking lot is `lot_id`: [position, yaw] at
## the top of its first ramp (the driveway's end, on the street), facing down it; [] when the
## garage has no ramp, or when the driveway is built over the whole way back. Stepped back up the driveway, at most GO_TO_GARAGE_BACK_M, until clear of
## every building.
static func garage_arrival(lot_id: String, garages: Array[GarageBuilder.Garage], buildings: Array[BuildingBuilder.Building]) -> Array:
	for g in garages:
		if g.lot == null or g.lot.id != lot_id or g.ramps.is_empty():
			continue
		var r: GarageBuilder.Ramp = g.ramps[0]
		var down := Vector3(r.dir.x, 0.0, r.dir.y).normalized()
		var at := r.start
		# Back up the driveway, away from the ramp, until clear of every building (a ramp that
		# starts inside an arcade or under an overhang).
		for i in range(int(GO_TO_GARAGE_BACK_M)):
			if not _in_a_building(Vector2(at.x, at.z), buildings, GO_TO_CLEAR_M):
				break
			at -= down
		if _in_a_building(Vector2(at.x, at.z), buildings, GO_TO_CLEAR_M):
			return []  # built over the whole way back: no ramp arrival
		return [at, atan2(-down.x, -down.z)]
	return []


## Where "Go to" puts the player for a garage: [position, yaw]. The top of its ramp
## (garage_arrival), or else the nearest street point within GO_TO_GARAGE_STREET_M of the garage,
## facing unset (NAN); [] when neither exists, for the caller's usual arrival.
static func garage_destination(centre: Vector3, lot_id: String, garages: Array[GarageBuilder.Garage],
		buildings: Array[BuildingBuilder.Building], graph: RoadGraph) -> Array:
	var top := garage_arrival(lot_id, garages, buildings)
	if not top.is_empty():
		return top
	var hit := graph.nearest_edge(centre, GO_TO_GARAGE_STREET_M) if graph != null else {}
	if hit.is_empty():
		return []
	return [hit["point"], NAN]


## Where "Go to" puts the player for a place at `at` whose street is at `node`: GO_TO_STEP_M
## toward the street (at most half way), and on from there, a metre at a time, until the spot is
## outside every building footprint with a metre to spare. A shop's place is its OSM point,
## usually inside the building, and a player put down inside a block's building could not get
## out. Falls back to the street itself when the whole way is built over.
static func go_to_point(at: Vector3, node: Vector3, buildings: Array[BuildingBuilder.Building]) -> Vector3:
	var toward := Vector3(node.x - at.x, 0.0, node.z - at.z)
	var length := toward.length()
	if length <= 1.0:
		return at
	var dir := toward / length
	var s := minf(GO_TO_STEP_M, length * 0.5)
	while s < length:
		var p := at + dir * s
		if not _in_a_building(Vector2(p.x, p.z), buildings, GO_TO_CLEAR_M):
			return p
		s += 1.0
	return Vector3(node.x, at.y, node.z)


## Where "Go to" puts the player for a turf with `bounds`: TURF_GO_TO_OUT_M diagonally outside
## the first corner that is clear of every building, so the player arrives at the edge with the
## whole block ahead of them. Falls back to the first corner when all four are built over.
static func turf_arrival(bounds: Rect2, buildings: Array[BuildingBuilder.Building]) -> Vector2:
	var centre := bounds.get_center()
	var first := Vector2.INF
	for corner: Vector2 in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		var p := corner + (corner - centre).normalized() * TURF_GO_TO_OUT_M
		if first == Vector2.INF:
			first = p
		if not _in_a_building(p, buildings, GO_TO_CLEAR_M):
			return p
	return first


## Whether `p` lies inside a building's outer ring (and not in a courtyard it holds), or within
## `clear` of one.
static func _in_a_building(p: Vector2, buildings: Array[BuildingBuilder.Building], clear: float) -> bool:
	for b in buildings:
		if b.rings.is_empty():
			continue
		var outer := b.rings[0]
		var box := Rect2(outer[0], Vector2.ZERO)
		for v in outer:
			box = box.expand(v)
		if not box.grow(clear).has_point(p):
			continue
		var inside := Geometry2D.is_point_in_polygon(p, outer)
		if not inside:
			var n := outer.size()
			for i in range(n):
				var q := Geometry2D.get_closest_point_to_segment(p, outer[i], outer[(i + 1) % n])
				if p.distance_to(q) <= clear:
					inside = true
					break
		if not inside:
			continue
		var in_court := false
		for k in range(1, b.rings.size()):
			if Geometry2D.is_point_in_polygon(p, b.rings[k]):
				in_court = true
				break
		if not in_court:
			return true
	return false


## Where an on-foot reset from `at` goes: the nearest point on a street within FOOT_RESET_REACH_M,
## else `start` (the on-foot start beside the start car: the car's own spot put the player inside
## it if it was still there, and the push out could go down through the road, #81).
static func foot_reset_point(graph: RoadGraph, at: Vector3, start: Vector3) -> Vector3:
	if graph == null:
		return start
	var hit := graph.nearest_edge(at, FOOT_RESET_REACH_M, FOOT_RESET_DY_M)
	if hit.is_empty():
		hit = graph.nearest_edge(at, FOOT_RESET_REACH_M)
	return hit["point"] if not hit.is_empty() else start


## Shows `text` on the banner for `banner_s`; a newer banner restarts the time.
func _show_banner(text: String) -> void:
	_banner.text = text
	_banner.visible = true
	_banner_shown += 1
	var shown := _banner_shown
	get_tree().create_timer(float(_wanted.config.get("banner_s", 3.0))).timeout.connect(func() -> void:
		if shown == _banner_shown:
			_banner.visible = false)


func _setup_combat() -> void:
	if _player == null:
		return
	_combat_effects = CombatEffects.new()
	_combat_effects.name = "CombatEffects"
	_world.add_child(_combat_effects)
	var impacts := CharacterImpactEffects.new()
	impacts.name = "CharacterImpactEffects"
	impacts.combat = _combat_effects
	_combat_effects.add_child(impacts)
	var reticle := ColorRect.new()
	reticle.name = "Reticle"
	reticle.color = Color(1, 1, 1, 0.9)
	reticle.size = Vector2(6, 6)
	reticle.set_anchors_preset(Control.PRESET_CENTER)
	reticle.position = Vector2(-3, -3)
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.visible = false
	$HUD.add_child(reticle)
	_shooter = Shooter.new()
	_shooter.name = "Shooter"
	_shooter.player = _player
	_shooter.peds = _peds
	_shooter.effects = _combat_effects
	_shooter.impacts = impacts
	_shooter.reticle = reticle
	# The weapon wheel on its own layer after the pause menu, so B / Esc close it first; the
	# idle tile under the wanted stars (add-weapon-selector).
	var wheel_layer := CanvasLayer.new()
	wheel_layer.name = "WheelLayer"
	wheel_layer.layer = ($HUD as CanvasLayer).layer
	add_child(wheel_layer)
	_shooter.wheel = WeaponWheel.new()
	_shooter.wheel.name = "WeaponWheel"
	wheel_layer.add_child(_shooter.wheel)
	_shooter.tile = WeaponTile.new()
	_shooter.tile.name = "WeaponTile"
	_shooter.tile.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_shooter.tile.position = Vector2(-HUD_PAD - _shooter.tile.size.x, _badge_row_y(_shooter.tile.size.y))
	$HUD.add_child(_shooter.tile)
	add_child(_shooter)
	var hit_hud := PlayerHitHUD.new()
	hit_hud.name = "IncomingHitHUD"
	hit_hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	$HUD.add_child(hit_hud)
	$HUD.move_child(hit_hud, 0)
	_hit_feedback = PlayerHitFeedback.new()
	_hit_feedback.name = "PlayerHitFeedback"
	_hit_feedback.process_mode = Node.PROCESS_MODE_PAUSABLE
	_hit_feedback.player = _player
	_hit_feedback.hud = hit_hud
	_hit_feedback.paint_palette = _combat_effects.palette
	_hit_feedback.effects = impacts
	_shooter.hit_hud = hit_hud
	_player.low_health_changed.connect(_log_player_low_health)
	_player.police_net_released.connect(_log_net_release)
	add_child(_hit_feedback)
	add_to_group(VehicleDamage.BLAST_GROUP)
	_setup_wanted()


## A wreck exploded at `at` (add-vehicle-and-building-damage; vehicles in reach were already
## flung and damaged by the wreck): the flash, fire, scorch and boom; the player on foot hurt
## and thrown by distance; walkers in reach knocked down, and everyone near runs.
func on_blast(at: Vector3, radius: float, source: Node) -> void:
	if _combat_effects != null:
		var spark: bool = source != null and "damage" in source and source.damage != null and source.damage.wreck_outcome == "spark"
		_combat_effects.blast(at, Color(0.6, 0.85, 1.0) if spark else Color(1.0, 0.6, 0.25))
	if _player != null and not _player.is_driving():
		var off := _player.global_position - at
		var k := 1.0 - off.length() / radius
		if k > 0.0:
			_player.velocity += (Vector3(off.x, 0.0, off.z).normalized() * 9.0 + Vector3.UP * 5.0) * k
			if ContentMode.flag("lethal_weapons"):
				_receive_player_hit(PlayerHit.new("wreck", "blast", at,
					VehicleDamage.tun("blast_player_damage") * k, 0.0, 0, source))
	if _peds != null:
		for a in _peds.agents:
			if a.state != Pedestrian.State.WALKING:
				continue
			var off: Vector3 = a.position() - at
			if off.length() < radius * 0.7:
				var push := (Vector3(off.x, 0.0, off.z).normalized() * 500.0 + Vector3.UP * 250.0) * (1.0 - off.length() / radius)
				_peds.knock_down(a, push, a.position() + Vector3.UP * 1.0)
		_peds.flee(at, radius * 5.0)


## The wanted level (add-police): crimes from weapons, car hits and car theft; stars on the HUD.
func _setup_wanted() -> void:
	_wanted = Wanted.new()
	_wanted.name = "Wanted"
	_wanted.peds = _peds
	add_child(_wanted)
	_player.max_health = float(_wanted.config.get("player_health", 100.0))
	_stars_label = Label.new()
	_stars_label.name = "Stars"
	_stars_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_stars_label.position = Vector2(-HUD_PAD - 300.0, HUD_PAD)
	_stars_label.size = Vector2(300.0, HUD_STARS_H)
	_stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stars_label.add_theme_font_size_override("font_size", 28)
	_stars_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_stars_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	$HUD.add_child(_stars_label)
	# Health and armour, beside the weapon tile, centred on its row (update-player-hud).
	_vitals = VitalsBadge.new()
	_vitals.name = "VitalsBadge"
	_vitals.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	var tile_w := _shooter.tile.size.x if _shooter != null and _shooter.tile != null else 40.0
	_vitals.position = Vector2(-HUD_PAD - tile_w - HUD_GAP - _vitals.size.x, _badge_row_y(_vitals.size.y))
	_vitals.visible = VitalsBadge.shown_in_tone()
	$HUD.add_child(_vitals)
	# Whether the police can see the player, left of the vitals badge under the stars
	# (update-police-pursuit).
	_seen_badge = SeenBadge.new()
	_seen_badge.name = "SeenBadge"
	_seen_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_seen_badge.position = Vector2(_vitals.offset_left - HUD_GAP - _seen_badge.size.x, _badge_row_y(_seen_badge.size.y))
	_seen_badge.visible = false
	$HUD.add_child(_seen_badge)
	_wanted.stars_changed.connect(func(_n: int) -> void: _update_stars())
	_police = PoliceManager.new()
	_police.name = "Police"
	_police.process_mode = Node.PROCESS_MODE_PAUSABLE
	_police.wanted = _wanted
	_police.graph = _pack.graph
	_police.player = _player
	_police.holder = _world
	_police.stations = _pack.services.filter(func(p: Services.Place) -> bool: return p.kind == "police")
	_police.helipads = _pack.services.filter(func(p: Services.Place) -> bool: return p.kind == "helipad")
	_police.log_chase = _police_log
	_police.canopy = CanopyCover.from_chunks(_pack.vegetation_chunks, _wanted.config.get("canopy", {}))
	add_child(_police)
	_shooter.police = _police
	_police.busted.connect(func() -> void: _caught("busted"))
	_police.player_hit.connect(_receive_player_hit)
	_police.taken.connect(func(car: VehicleBody3D) -> void: _wanted.report("theft", car.global_position))
	var b := Projector_bounds()
	_police.air_bounds = Rect2(b.x, b.y, b.z - b.x, b.w - b.y)
	_police.aircraft_taken.connect(func(heli: FlyableHelicopter) -> void: _wanted.report("aircraft_theft", heli.global_position, true))
	_setup_factions()
	_setup_missions()
	_player.exit_refused.connect(func(_reason: String) -> void: _land_first_s = 2.0)
	_banner = Label.new()
	_banner.name = "Banner"
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.position = Vector2(-400.0, -120.0)
	_banner.size = Vector2(800.0, 80.0)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 52)
	_banner.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_banner.add_theme_color_override("font_shadow_color", Color.BLACK)
	_banner.visible = false
	$HUD.add_child(_banner)
	_shooter.fired.connect(func(w: Dictionary) -> void:
		if str(w.get("mechanic", "")) != "melee" and bool(w.get("lethal", false)):
			_wanted.report("gunfire", _player.global_position))
	_shooter.hit_person.connect(func(a: Pedestrian, _w: Dictionary, downed: bool) -> void:
		_wanted.report("assault_down" if downed else "assault", a.position()))
	if _peds != null:
		_peds.struck_by_vehicle.connect(func(a: Pedestrian, vehicle: Node3D) -> void:
			if vehicle == _driven_car() and _player.is_driving():
				_wanted.report("run_down", a.position()))
		_ambulances = AmbulanceManager.new()
		_ambulances.name = "Ambulances"
		_ambulances.process_mode = Node.PROCESS_MODE_PAUSABLE
		_ambulances.peds = _peds
		_ambulances.graph = _pack.graph
		_ambulances.holder = _world
		_ambulances.player = _player
		_ambulances.bases = _pack.services.filter(func(p: Services.Place) -> bool: return p.kind in ["ambulance", "hospital"])
		_ambulances.log_runs = _ambulance_log
		add_child(_ambulances)
		_ambulances.taken.connect(func(car: VehicleBody3D) -> void: _wanted.report("theft", car.global_position))
		_ambulances.rammed.connect(func(by: Node3D, at: Vector3) -> void:
			if by == _driven_car() and _player.is_driving():
				_wanted.report("assault", at))


## Hostile factions (add-hostile-gang): the pack's turfs get their crews, the weapons reach the
## members, member crimes go to the police as theirs, and the heat glyph sits beside the seen
## badge with the crew's shout under the stars.
func _setup_factions() -> void:
	_factions = FactionManager.new()
	_factions.name = "Factions"
	_factions.process_mode = Node.PROCESS_MODE_PAUSABLE
	_factions.load_data(_pack.pack_dir)
	for path in PackLoader.content_paths("factions"):  # story packs bring their own crews
		if not path.begins_with(_pack.pack_dir):
			_factions.merge_factions_file(path)
	_factions.holder = _world
	_factions.targets = [_player]
	_factions.graph = _pack.graph
	_factions.walk = _peds.walk if _peds != null else null
	_factions.police = _police
	# Backup comes out of the same street entrances the interiors use (update-gang-backup).
	for door in _interior_doors.doors:
		_factions.doors.append(door.standing_point)
	_factions.wanted = _wanted
	_factions.peds = _peds
	_factions.effects = _combat_effects
	# Stray shots (update-firefight-cover 3.2): misses carry on and hit what's behind the player.
	var strays := StrayShots.new()
	strays.grid = _occupancy
	strays.peds = _peds
	strays.police = _police
	strays.factions = _factions
	strays.traffic = _traffic
	strays.effects = _combat_effects
	strays.weapons = _shooter.weapons if _shooter != null else null
	_factions.stray = strays
	if _police != null:
		_police.effects = _combat_effects
		_police.stray = strays
	_factions.log_turf = _turf_log
	_factions.ground = _pack.ground_height
	_factions.mirror = Session.is_client()
	add_child(_factions)
	_factions.setup_turfs(_story_turfs(_pack.turfs))
	_shooter.factions = _factions
	_police.factions = _factions
	_factions.player_hit.connect(_receive_player_hit)
	# A cat's trip (add-story-pack): the player goes down a moment and the carried item flies
	# forward, beyond the pickup reach.
	_factions.tripped.connect(func(at: Vector3) -> void:
		var cat_cfg: Dictionary = _factions.config.get("cat", {})
		_player.tumble(float(cat_cfg.get("trip_lock_s", 1.0)))
		if _missions != null:
			var ahead := -_player.aim_transform().basis.z
			ahead.y = 0.0
			ahead = ahead.normalized() if not ahead.is_zero_approx() else Vector3.FORWARD
			_missions.tripped(_toss_landing(at, ahead * float(cat_cfg.get("trip_toss_m", 3.0)))))
	# A gang member run down by the player's car is `run_down` where someone sees it
	# (add-car-strikes-on-foot); a stagger from a slow nudge is no crime.
	_factions.member_struck.connect(func(m: GangMember, vehicle: Node3D, result: String) -> void:
		if result in ["down", "tagged"] and vehicle != null and vehicle == _driven_car() and _player.is_driving():
			_wanted.report("run_down", m.global_position))
	_setup_pickups()
	_heat_glyph = HeatGlyph.new()
	_heat_glyph.name = "HeatGlyph"
	_heat_glyph.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# Left of the seen badge: offsets from the right edge, like the badge's own (its `position`
	# reads back as a screen x once anchored).
	_heat_glyph.position = Vector2(_seen_badge.offset_left - HUD_GAP - _heat_glyph.size.x, _badge_row_y(_heat_glyph.size.y))
	_heat_glyph.visible = false
	$HUD.add_child(_heat_glyph)
	_shout_label = Label.new()
	_shout_label.name = "Shout"
	_shout_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_shout_label.position = Vector2(-HUD_PAD - 400.0, _badge_row_y(HUD_BADGE_PX) + HUD_BADGE_PX + HUD_GAP + 18.0)  # under the rounds line
	_shout_label.size = Vector2(400.0, 30.0)
	_shout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shout_label.add_theme_font_size_override("font_size", 20)
	_shout_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.75))
	_shout_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_shout_label.visible = false
	$HUD.add_child(_shout_label)
	_factions.warned.connect(func(text: String, _at: Vector3) -> void:
		_shout_label.text = "\"%s\"" % text
		_shout_label.visible = text != ""
		get_tree().create_timer(3.0).timeout.connect(func() -> void: _shout_label.visible = false))
	if _gang_at_start >= 0:
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			_factions.add_turf_around(_player.global_position, 45.0, _gang_at_start))


## The map's turfs plus those of enabled story packs placed on it (add-story-pack).
func _story_turfs(map_turfs: Array[Turf]) -> Array[Turf]:
	var out: Array[Turf] = map_turfs.duplicate()
	var seen := {}
	for t in map_turfs:
		seen[t.id] = true
	for path in PackLoader.content_paths("turf"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not (parsed is Dictionary):
			continue
		for d: Variant in parsed.get("turfs", []):
			if d is Dictionary and d.get("ring") is Array and not seen.has(str(d.get("id", ""))):
				seen[str(d.get("id", ""))] = true
				out.append(Turf.from_dict(d))
	return out


## Story-pack missions (add-story-pack): the runner places the givers of offered missions,
## takes interact near them or the mission item, and reads the world around the player.
func _setup_missions() -> void:
	_missions = MissionRunner.new()
	_missions.name = "Missions"
	_missions.process_mode = Node.PROCESS_MODE_PAUSABLE
	_missions.player = _player
	_missions.ground = _pack.ground_height
	_missions.stars = func() -> int: return _wanted.stars if _wanted != null else 0
	_missions.heat = func() -> float: return _factions.heat_shown() if _factions != null else 0.0
	_missions.in_turf = func(p: Vector3) -> bool: return _factions != null and _factions.in_turf(p)
	_missions.hud_parent = $HUD
	_missions.progress.saving = not Session.is_client()
	_missions.follow_session()
	_world.add_child(_missions)
	_missions.load_from_registry()
	# The crew keeps what it stole (update-gang-guards-item): a sentry on the item, the patrol in reach.
	_factions.guard_at = func(faction_id: String) -> Vector3: return _missions.guarded_spot(faction_id)
	if _mission_at_start != "":
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if not _missions.start(_mission_at_start):
				push_warning("--mission=%s: no such mission available in this mode" % _mission_at_start))


## Where a tossed item lands: `toss` from `at`, or short of the first wall or car in the way.
func _toss_landing(at: Vector3, toss: Vector3) -> Vector3:
	var from := at + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(from, from + toss)
	q.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return at + toss
	var back: Vector3 = (hit["position"] as Vector3) - toss.normalized() * 0.4
	return Vector3(back.x, at.y, back.z)


## Pickups (add-pickups stage 1): the pack's placed health and armour, and health a downed
## officer or gang member sometimes drops. Each peer keeps its own until co-op lands (task 2.5).
func _setup_pickups() -> void:
	_pickups = PickupManager.new()
	_pickups.name = "Pickups"
	_pickups.process_mode = Node.PROCESS_MODE_PAUSABLE
	_pickups.player = _player
	_pickups.ground = _pack.ground_height
	_world.add_child(_pickups)
	_pickups.place_all(PickupManager.load_spots(_pack.pack_dir))
	if _vitals_at_start.x >= 0.0:  # --vitals, with or without --pickups-near
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			_player.health = _vitals_at_start.x
			_player.armour = _vitals_at_start.y)
	if _pickups_near:  # once the player stands at the start, as --gang does
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			var start := _player.global_position
			var side := _player.global_basis.x
			var ahead := -_player.global_basis.z
			var kit_at := start if _pickups_under else start + ahead * 4.0 - side * 1.2
			_pickups.place("health", kit_at, 10.0, "near-health")
			_pickups.place("armour", start + ahead * 4.0 + side * 1.2, 10.0, "near-armour"))
	if _police != null:
		_police.officer_down.connect(_pickups.on_downed)
	_factions.member_down.connect(_pickups.on_downed)
	_pickups.standing_full.connect(func(meters: Array) -> void:
		if _vitals != null:
			_vitals.pulse(meters))
	_pickups.taken.connect(func(kind: String, _name: String, amount: float, at: Vector3, dropped: bool) -> void:
		if _vitals != null:
			_vitals.flash(_pickups.gives_of(kind))
		PlayLog.event("pickup_taken", {"kind": kind, "tone": ContentMode.current, "amount": amount, "dropped": dropped}, at))


func _setup_net() -> void:
	Session.local_manifest = _pack.manifest_summary()
	Session.local_packs = PackLoader.manifest_summary()
	_player_sync = PlayerSync.new()
	_player_sync.name = "PlayerSync"
	# Backup and bodies check co-op guests' sight too (update-gang-backup).
	PlayerSight.remote_source = func() -> Array: return _player_sync.remotes.values() if is_instance_valid(_player_sync) else []
	_player_sync.player = _player
	_player_sync.remote_parent = _world
	_player_sync.remote_horn.connect(func(at: Vector3) -> void: if _peds != null and Session.is_host(): _peds.startle(at, HORN_STARTLE_M))
	add_child(_player_sync)
	_world_sync = WorldSync.new()
	_world_sync.name = "WorldSync"
	_world_sync.traffic = _traffic
	_world_sync.peds = _peds
	_world_sync.parked = _parked
	if _parked != null:
		_parked.stall_taken.connect(_world_sync.announce_stall_taken)
		_parked.stall_restored.connect(_world_sync.announce_stall_restored)
		_parked.restores = not Session.is_client()
	_world_sync.player_sync = _player_sync
	_world_sync.day_night = _day_night
	_world_sync.weather = _weather
	_world_sync.take_granted.connect(_on_take_granted)
	_world_sync.police = _police
	_world_sync.factions = _factions
	_world_sync.missions = _missions
	if _factions != null:
		_factions.on_guest_hit = func(turf: int, seed: int, weapon_id: String, pos: Vector3, from: Vector3) -> void:
			_world_sync.report_member_hit(turf, seed, weapon_id, pos, from)
		_factions.on_guest_strike = func(seed: int, velocity: Vector3, closing: float) -> void:
			_world_sync.report_member_strike(seed, velocity, closing)
		# The host accepted this guest's strike: bump their own car and let their own police
		# count a run-down (each peer keeps its own police for now, add-coop-multiplayer 6.1).
		_world_sync.member_strike_result.connect(func(result: String, velocity: Vector3, at: Vector3) -> void:
			if result in ["down", "tagged"]:
				var car := _driven_car()
				if car != null and velocity.length() > 0.01:
					car.apply_central_impulse(-velocity.normalized() * float(_factions.config.get("strike_car_impulse_ns", 2000.0)))
				if _wanted != null:
					_wanted.report("run_down", at))
	_world_sync.helicopter_granted.connect(_on_helicopter_granted)
	if _traffic != null:
		_traffic.mirror_hit.connect(func(p: Vector3, v: Vector3) -> void: _world_sync.report_hit(p, v))
	add_child(_world_sync)
	if _host_port > 0:
		_host_game(_host_port)
	elif _join_address != "":
		_join_game(_join_address)


## Boards draw from the content registry: the map's ads plus any enabled pack's (a story pack
## can add ads to the map it depends on).
func _setup_billboards() -> void:
	var ads := PackLoader.items("ads")
	if ads.is_empty():
		return
	_billboards = Billboards.new()
	_billboards.name = "Billboards"
	_billboards.process_mode = Node.PROCESS_MODE_PAUSABLE
	_world.add_child(_billboards)
	_billboards.setup(_pack.graph.edges.values(), ads, SESSION_SEED, _world_obstacles())
	var first: Vector3 = _billboards.sites[0]["transform"].origin if _billboards.count() > 0 else Vector3.ZERO
	print("billboards: %d boards from %d ads, tone %s, first at (%.0f, %.1f, %.0f)" % [_billboards.count(), ads.size(), ContentMode.current, first.x, first.y, first.z])
	var warning := _tone_warning()
	if warning != "":
		print("content: " + warning)


## What props on the street keep clear of (roads, crossings, buildings, water, trees), built once.
func _world_obstacles() -> Billboards.Obstacles:
	if _obstacles == null:
		_obstacles = Billboards.obstacles_from_pack(_pack)
	return _obstacles


## Street lights along the lit roads (add-street-lights-and-signals): glowing after dusk, real
## lights on the nearest per the preset, and lamps out or flickering by the tone.
func _setup_street_lights() -> void:
	var t0 := Time.get_ticks_msec()
	_street_lights = StreetLights.new()
	_street_lights.name = "StreetLights"
	_street_lights.process_mode = Node.PROCESS_MODE_PAUSABLE
	_world.add_child(_street_lights)
	var preset: Dictionary = Settings.presets.get(Settings.current_preset_name, {})
	_street_lights.setup(_pack.graph, _pack.junctions, _world_obstacles(), int(preset.get("street_light_real", 0)), ContentMode.mode().get("world", {}))
	StreetLights.apply_preset(preset)
	if _traffic != null and _traffic.heads != null:
		_traffic.heads.set_style(String(ContentMode.mode().get("world", {}).get("signal_style", SignalHeads.STYLE_ROUND)))
	if _day_night != null:
		_day_night.register_shader(StreetLights.lamp_material())
		_day_night.register_shader(StreetLights.pool_material())
	Settings.preset_applied.connect(func(_name: String, p: Dictionary) -> void:
		StreetLights.apply_preset(p)
		_street_lights.set_real_lights(int(p.get("street_light_real", 0))))
	ContentMode.mode_changed.connect(func(_id: String) -> void:
		_street_lights.apply_tone(ContentMode.mode().get("world", {}))
		if _traffic != null and _traffic.heads != null:
			_traffic.heads.set_style(String(ContentMode.mode().get("world", {}).get("signal_style", SignalHeads.STYLE_ROUND))))
	print("street lights: %d lamps in %d chunks in %d ms" % [_street_lights.lamps.size(), _street_lights.chunk_count(), Time.get_ticks_msec() - t0])


## Shop signs on the map's storefront bays (add-shop-signs), branded from the registry's
## brands so a story pack can add local ones; lit at night with the lit windows.
func _setup_shop_signs() -> void:
	if _pack.storefronts.is_empty():
		return
	var by_id := {}
	for b in _pack.buildings:
		by_id[b.id] = b
	var started := Time.get_ticks_msec()
	_shop_signs = ShopSigns.new()
	_shop_signs.name = "ShopSigns"
	_shop_signs.process_mode = Node.PROCESS_MODE_PAUSABLE
	_world.add_child(_shop_signs)
	# A mad-lib sign with no street takes the map's whole name as its place word; when that
	# makes the name too long for a sign, ShopBrands.madlib_name drops the place word.
	_shop_signs.setup(_pack.storefronts, by_id, PackLoader.items("brands"), str(_pack.manifest.get("name", "")))
	if _day_night != null:
		_day_night.register_shader(_shop_signs.panel_material)
		_day_night.register_shader(_shop_signs.icon_material)
	print("shop signs: %d signs from %d bays in %d ms" % [_shop_signs.count(), _pack.storefronts.size(), Time.get_ticks_msec() - started])


## Empty when the pack lists the active tone (or lists nothing).
func _tone_warning() -> String:
	var supported: Array = _pack.manifest.get("supported_modes", [])
	if supported.is_empty() or supported.has(ContentMode.current):
		return ""
	return "%s does not list tone %s; its content may be hidden" % [_pack.manifest.get("name", _pack_id), ContentMode.mode_name()]


func _open_creator() -> void:
	_pause_menu.visible = false
	_creator.open(_player.profile if _player != null else {})


## F8 opens the report form straight from play (controllers hold Menu instead).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("report_open") and not get_tree().paused and _pack != null:
		_pause_menu.capture()
		_open_report(false)
		get_viewport().set_input_as_handled()


## Opens "Report a problem" with the frame and frame times the pause menu captured, the place,
## the loaded pack and the log tail.
func _open_report(from_pause: bool) -> void:
	_report_from_pause = from_pause
	_pause_menu.visible = false
	var body: Node3D = Players.local_controlled_body()
	var driving := _player != null and _player.is_driving()
	var clock := _day_night.clock_text() if _day_night != null else ""
	var place := Diagnostics.place_for(_pack.graph if _pack != null else null, body, driving, clock)
	var packs := []
	for row: Dictionary in PackLoader.manifest_summary():
		packs.append({"id": row["id"], "version": row["version"]})
	var redactor := Diagnostics.local_redactor()
	var diag := Diagnostics.collect(place, packs, _pause_menu.captured_frame_stats, redactor, _report_state(body, driving))
	_report_form.open(_pause_menu.captured_frame, diag, Diagnostics.log_tail(redactor))


## The player's state for the report (update-report-state).
func _report_state(body: Node3D, driving: bool) -> Dictionary:
	if body == null:
		return {}
	var velocity := Vector3.ZERO
	var vehicle := ""
	if driving and _player.vehicle != null:
		velocity = _player.vehicle.linear_velocity
		vehicle = PlayLog.vehicle_kind(_player.vehicle)
	elif body is CharacterBody3D:
		velocity = (body as CharacterBody3D).velocity
	var p := body.global_position
	var hit := _pack.graph.nearest_edge(p, Diagnostics.EDGE_RADIUS_M) if _pack != null and _pack.graph != null else {}
	var edge: RoadGraph.RoadEdge = hit.get("edge") if not hit.is_empty() else null
	var ground := _pack.ground_height(p.x, p.z) if _pack != null else NAN
	var garage := _minimap.garage.id if _minimap != null and _minimap.garage != null else ""
	return Diagnostics.state_for(
		_wanted.stars if _wanted != null else 0, _wanted != null and _wanted.seen(), velocity, vehicle,
		_player.health if _player != null else 0.0, p.y, ground, edge, garage)


func _on_report_closed() -> void:
	if _report_from_pause:
		_pause_menu.reopen()
	else:
		get_tree().paused = false


func _on_creator_closed(p: Dictionary) -> void:
	if _player != null:
		_player.apply_profile(p)
	Session.set_profile(p)
	_pause_menu.reopen()


func _host_game(port: int = Session.DEFAULT_PORT) -> void:
	if Session.is_online():
		return
	if Session.host(port) == OK:
		_set_mirror(false)
		_begin_play_log()
		_refresh_session_status()


func _join_game(address: String) -> void:
	if Session.is_online() or address == "":
		return
	var port := Session.DEFAULT_PORT
	var host := address
	if address.contains(":"):
		host = address.get_slice(":", 0)
		port = int(address.get_slice(":", 1))
	if Session.join(host, port) == OK:
		_pause_menu.set_status("joining %s:%d..." % [host, port])
		print("net: joining %s:%d" % [host, port])


func _on_joined(_info: Dictionary) -> void:
	_set_mirror(true)
	_begin_play_log()
	# Wait a moment for the other players' positions, then take the first slot along the road
	# from the host's spawn that nobody is standing in.
	await get_tree().create_timer(1.0).timeout
	var taken := _player_sync.remote_positions() if _player_sync != null else PackedVector3Array()
	var slot := 1
	for k in range(1, 12):
		var candidate := _spawn_transform.translated_local(Vector3(0.0, 0.0, 8.0 * k)).origin
		var clear := true
		for p in taken:
			if p.distance_to(candidate) < 6.0:
				clear = false
		if clear:
			slot = k
			break
	var t := _spawn_transform.translated_local(Vector3(0.0, 0.0, 8.0 * slot))
	_car.global_transform = t
	_car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	_car.linear_velocity = Vector3.ZERO
	_car.set_spawn(t)
	if not _player.is_driving():
		_player.global_position = t.origin + t.basis.x * ON_FOOT_OFFSET_M + Vector3.UP * 0.2
		_player.reset_facing()
		_player.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	_refresh_session_status()


## Clients mirror the host's traffic and people instead of simulating their own.
func _set_mirror(on: bool) -> void:
	if _traffic != null:
		_traffic.mirror = on
		if on:
			_traffic.clear_agents()
	if _peds != null:
		_peds.mirror = on
		if on:
			_peds.clear_agents()
	if _parked != null:
		_parked.restores = not on  # the host says when a showroom stall fills again


func _refresh_session_status() -> void:
	var tone := "tone %s" % ContentMode.mode_name()
	var tone_warning := _tone_warning()
	if tone_warning != "":
		tone += "\n" + tone_warning
	if not Session.is_online():
		_pause_menu.set_status("offline, " + tone)
		return
	var names: Array = []
	for id in Session.peers:
		names.append(str(Session.peers[id].get("name", id)))
	var warn := "   (Deck host: 2 players is the comfortable limit)" if Session.is_host() and Session.peers.size() > 2 else ""
	var where := ""
	if Session.is_host():
		where = "\nfriends join at: %s  port %d" % [", ".join(Session.local_addresses()), Session.DEFAULT_PORT]
	_pause_menu.set_status("%s: %d/%d players: %s, %s%s%s" % [Session.role, Session.peers.size(), Session.max_players, ", ".join(names), tone, warn, where])


func _begin_play_log() -> void:
	if _day_night == null:
		return
	var packs := PackLoader.loaded_ids.duplicate()
	for id in _pack.districts:
		if not packs.has(id):
			packs.append(id)
	PlayLog.begin(_pack_id, packs, _weather.state if _weather != null else "unknown", _day_night.hour, _sample_play_log)


func _sample_play_log() -> void:
	var body := Players.local_controlled_body()
	if body == null:
		return
	var driving := body is VehicleBody3D
	var speed: float = 0.0
	if not get_tree().paused:
		speed = body.linear_velocity.length() if driving else _player.velocity.length()
	PlayLog.event("sample", {
		"frame_ms": Performance.get_monitor(Performance.TIME_PROCESS) * PlayLog.MSEC_PER_SECOND,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * PlayLog.MSEC_PER_SECOND,
		"fps": Engine.get_frames_per_second(), "driving": driving, "hour": _day_night.hour, "speed_mps": speed,
	}, body.global_position)
	if _traffic != null and _traffic.night >= TrafficManager.HEADLIGHT_NIGHT_MIN:
		PlayLog.event("traffic_night_headlights", {
			"count": _traffic.headlights_near(body.global_position), "driving": driving,
			"speed_mps": speed, "hour": _day_night.hour,
		}, body.global_position)


func _exit_tree() -> void:
	PlayerSight.remote_source = Callable()  # the co-op replicas go with this scene
	MapRenderer.drain()  # a map still being worked out on a worker is collected, not left running
	if _day_night != null:
		PlayLog.end()


func _setup_parked_cars() -> void:
	_parked = ParkedCars.new()
	_parked.name = "ParkedCars"
	_parked.process_mode = Node.PROCESS_MODE_PAUSABLE
	_parked.occupancy_override = _parking_occupancy
	if _day_night != null:
		_parked.hour = _day_night.hour
	add_child(_parked)
	_parked.setup(_pack.parking_lots, _pack.showroom_lots)
	print("parking: %d lots, %d parked cars at %.0f:00" % [_pack.parking_lots.size(), _parked.cars.size(), _parked.hour])


func _setup_pedestrians() -> void:
	var t0 := Time.get_ticks_msec()
	var walk := WalkGraph.build(_pack.graph.pedestrian)
	_peds = PedestrianManager.new()
	_peds.occupancy = _occupancy
	_peds.name = "Pedestrians"
	_peds.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_peds)
	_peds.setup(walk, _pack.graph, _traffic)
	if _peds_cap >= 0:
		_peds.max_agents = _peds_cap
	_peds.enabled = _peds_cap != 0
	print("pedestrians: %d walk paths in %d ms, cap %d" % [walk.paths.size(), Time.get_ticks_msec() - t0, _peds.max_agents])


func _setup_traffic() -> void:
	var t0 := Time.get_ticks_msec()
	var lane_graph := LaneGraph.build(_pack.graph, _pack.junctions, GarageBuilder.access_edges(_pack.garages, _pack.graph))
	_traffic = TrafficManager.new()
	_traffic.occupancy = _occupancy
	_traffic.lane_occupancy.measure_cost = _bench_seconds > 0.0
	_occupancy.measure_cost = _bench_seconds > 0.0
	_traffic.name = "Traffic"
	_traffic.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_traffic)
	if _bus_share_override >= 0.0:
		# The bus's catalogue weight that gives this share of an arterial's traffic.
		var others := 0.0
		for id in VehicleCatalogue.ids():
			if id != "bus":
				others += VehicleCatalogue.spawn_weight(VehicleCatalogue.entry(id), "primary", 12.0)
		var share := clampf(_bus_share_override, 0.0, 0.95)
		(VehicleCatalogue.entry("bus")["spawn"] as Dictionary)["weight"] = others * share / (1.0 - share)
	_traffic.setup(lane_graph, _pack.graph, _pack.junctions)
	if _traffic_cap >= 0:
		_traffic.max_agents = _traffic_cap
	_traffic.enabled = _traffic_cap != 0
	print("traffic: %d lane paths, %d signalised approaches (%d heads, %d walk signals), %d stop signs in %d ms, cap %d" % [lane_graph.paths.size(), _traffic.heads.count() if _traffic.heads != null else 0, _traffic.heads.head_count() if _traffic.heads != null else 0, _traffic.heads.walk_count() if _traffic.heads != null else 0, _traffic.heads.sign_count() if _traffic.heads != null else 0, Time.get_ticks_msec() - t0, _traffic.max_agents])


func _setup_maps() -> void:
	_map_renderer = MapRenderer.new()
	var b := Projector_bounds()
	_map_renderer.set_bounds(b)
	_minimap.renderer = _map_renderer
	_minimap.player = Players.local_controlled_body()
	_minimap.garages = _pack.garages
	_set_map_heading(Players.local_controlled_body() == _player)
	_setup_weather_strip()
	_setup_map_credits()
	_overview.renderer = _map_renderer
	_overview.graph = _pack.graph
	_minimap.grid_rotation_deg = MapGrid.rotation_of(_pack.manifest)
	_overview.grid_rotation_deg = MapGrid.rotation_of(_pack.manifest)
	_overview.player = Players.local_controlled_body()
	var places: Array = _pack.services.duplicate()
	places.append_array(Services.garage_places(_pack.parking_lots, _pack.graph, PlaceIcons.num("garage_street_m", 120.0)))
	places.append_array(Services.turf_places(_pack.turfs, _pack.ground_height))
	if Settings.tester():
		# A map survey's spots (add-map-survey): Map problems in the legend, posts in the world.
		var spots := SurveySpots.load_spots(PackLoader.map_pack_dir(_pack_id).get_file(), _survey_path)
		if not spots.is_empty():
			places.append_array(SurveySpots.to_places(spots))
			add_child(SurveySpots.markers(spots))
	PlaceIcons.assign_titles(places)
	_overview.places = places
	_overview.legend.go_to_requested.connect(_go_to_place)
	_minimap.places = places
	_map_renderer.edge = _pack.map_extent().edges()
	var t0 := Time.get_ticks_msec()
	await _map_renderer.render(self, _pack.graph, _pack.water_polygons, _pack.buildings, _pack.parking_lots, _pack.green_areas, _pack.turfs)
	print("map texture %s rendered in %d ms (shapes on a worker in %d ms)" % [_map_renderer.size_px, Time.get_ticks_msec() - t0, _map_renderer.last_layers_ms])
	if _open_map_on_start or _map_pick != "":
		_overview.open()
	if _map_pick != "":
		var kinds := _overview.legend.kinds_present()
		_overview.legend.select(maxi(kinds.find(_map_pick.get_slice(",", 0)), 0))
		_overview.legend.accept()
		if _map_pick.contains(","):
			_overview.legend.select(int(_map_pick.get_slice(",", 1)))
			_overview.legend.accept()
	if _go_to_pick != "":
		_overview.open()
		var kinds := _overview.legend.kinds_present()
		_overview.legend.select(maxi(kinds.find(_go_to_pick.get_slice(",", 0)), 0))
		_overview.legend.accept()
		_overview.legend.select(int(_go_to_pick.get_slice(",", 1)) if _go_to_pick.contains(",") else 0)
		_overview.legend.go_to()


## Local-metre bounds of the loaded pack: min_x, min_z, max_x, max_z, from the terrain chunks.
func Projector_bounds() -> Vector4:
	var min_c := Vector2i(1 << 30, 1 << 30)
	var max_c := Vector2i(-(1 << 30), -(1 << 30))
	for c in _pack.chunk_coords():
		min_c = Vector2i(mini(min_c.x, c.x), mini(min_c.y, c.y))
		max_c = Vector2i(maxi(max_c.x, c.x), maxi(max_c.y, c.y))
	var s := RoadGeometry.CHUNK_SIZE_M
	return Vector4(min_c.x * s, min_c.y * s, (max_c.x + 1) * s, (max_c.y + 1) * s)


## Transform on the road surface at the nearest-edge hit, facing along the edge.
func _spawn_on_edge(hit: Dictionary) -> Transform3D:
	var e: RoadGraph.RoadEdge = hit["edge"]
	var i: int = hit["segment"]
	var forward := e.polyline[i + 1] - e.polyline[i]
	forward.y = 0.0
	if forward.length_squared() < 1e-6:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	# Sit in the first forward lane (right of the divider), not on the centreline.
	var lanes_total := e.lanes_forward + e.lanes_backward
	var lane_w := e.carriageway_m() / maxf(lanes_total, 1)
	var divider := e.carriageway_offset() + e.carriageway_m() * 0.5 - e.lanes_forward * lane_w
	var right := Vector3(-forward.z, 0.0, forward.x)
	var offset := right * (divider + 0.5 * lane_w)
	return Transform3D(Basis.looking_at(forward, Vector3.UP), hit["point"] + offset + Vector3.UP * 1.0)


## --damage: `amount` health of hits of 20 taken front, right, rear and left in turn.
func _damage_around(car: VehicleBody3D, amount: float) -> void:
	var l: float = car.length_m * 0.5
	var spots := [Vector3(-0.4, 0.6, -l), Vector3(0.9, 0.7, 0.3), Vector3(0.3, 0.6, l), Vector3(-0.9, 0.7, -0.6)]
	var i := 0
	while amount > 0.0:
		car.damage.take(minf(amount, 20.0), spots[i % spots.size()])
		amount -= 20.0
		i += 1


## Puts a rolled or lost car back on the nearest road, or at the spawn if none is near.
func _recover_car(car: VehicleBody3D) -> void:
	var hit := _pack.graph.nearest_edge(car.global_position, 80.0)
	if hit.is_empty() or car.global_position.y < car.world_floor_y:
		car.reset_to_spawn()
		return
	car.global_transform = _spawn_on_edge(hit)
	car.reset_physics_interpolation()  # placed, not moved: no slide from the old spot
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO


func _bench_elapsed_hud(delta: float) -> void:
	_road_label_next -= delta
	if _road_label_next > 0.0:
		return
	_road_label_next = 0.25
	var body: Node3D = Players.local_controlled_body()
	var hit := _pack.graph.nearest_edge(body.global_position, 40.0)
	if hit.is_empty():
		_road_label = "off road"
		return
	var e: RoadGraph.RoadEdge = hit["edge"]
	var name := e.name if e.name != "" else e.road_class.replace("_", " ")
	_road_label = "%s (%s%s)" % [name, e.road_class, ", one-way" if e.oneway else ""]


func _parse_args(args: PackedStringArray) -> void:
	for arg: String in args:
		if arg == "--prewarm-facades":
			_prewarm_facades = true
		elif arg.begins_with("--benchmark="):
			_bench_seconds = float(arg.get_slice("=", 1))
		elif arg == "--autodrive":
			_autodrive = true
		elif arg == "--pickups-near" or arg == "--pickups-near=under":
			_pickups_near = true
			_pickups_under = arg.ends_with("=under")
		elif arg.begins_with("--vitals="):
			var hp_ar := arg.get_slice("=", 1).split(",")
			_vitals_at_start = Vector2(float(hp_ar[0]), float(hp_ar[1]) if hp_ar.size() > 1 else 0.0)
		elif arg.begins_with("--weather="):
			_weather_pin = arg.get_slice("=", 1)
		elif arg.begins_with("--weather-start="):
			_weather_start = arg.get_slice("=", 1)
		elif arg.begins_with("--weather-seed="):
			_weather_seed = int(arg.get_slice("=", 1))
		elif arg.begins_with("--pack="):
			_pack_id = arg.get_slice("=", 1)
		elif arg.begins_with("--packs="):
			_packs_pinned = arg.get_slice("=", 1).split(",", false)
		elif arg.begins_with("--preset="):
			Settings.apply_preset(arg.get_slice("=", 1))
		elif arg.begins_with("--screenshot="):
			_screenshot_path = arg.get_slice("=", 1)
		elif arg == "--creator":
			_open_creator_at_start = true
		elif arg == "--police-log":
			_police_log = true
		elif arg == "--ambulance-log":
			_ambulance_log = true
		elif arg.begins_with("--wanted="):
			_wanted_at_start = int(arg.get_slice("=", 1))
		elif arg.begins_with("--weapon="):
			_weapon_at_start = int(arg.get_slice("=", 1))
		elif arg == "--holdout":
			_holdout = true
		elif arg.begins_with("--shoot="):
			_shots_at_start = int(arg.get_slice("=", 1))
		elif arg.begins_with("--fists="):
			_fists_at_start = arg.get_slice("=", 1)
		elif arg.begins_with("--officer="):
			_officer_at_start = arg.get_slice("=", 1)
		elif arg.begins_with("--gang="):
			_gang_at_start = int(arg.get_slice("=", 1))
		elif arg.begins_with("--mission="):
			_mission_at_start = arg.get_slice("=", 1)
		elif arg == "--turf-log":
			_turf_log = true
		elif arg == "--fly":
			_fly_at_start = true
		elif arg.begins_with("--fly-input="):
			var fi := arg.get_slice("=", 1).split(",")
			if fi.size() == 4:
				_fly_input = {"move": Vector2(float(fi[0]), float(fi[1])), "climb": float(fi[2]), "yaw": float(fi[3])}
		elif arg.begins_with("--fly-reverse-at="):
			_fly_reverse_at = float(arg.get_slice("=", 1))
		elif arg.begins_with("--fly-at="):
			var f := arg.get_slice("=", 1).split(",")
			if f.size() == 3:
				_fly_at_start = true
				_fly_at = Vector3(float(f[0]), float(f[1]), float(f[2]))
		elif arg.begins_with("--wheel="):
			_wheel_at_start = int(arg.get_slice("=", 1))
		elif arg.begins_with("--menu="):
			_menu_at_start = arg.get_slice("=", 1)
		elif arg.begins_with("--record-music="):
			_record_music = arg.get_slice("=", 1)
		elif arg.begins_with("--radio="):
			_radio_start = arg.get_slice("=", 1)
		elif arg.begins_with("--report-tags="):
			_report_tags = arg.get_slice("=", 1).split(",", false)
		elif arg.begins_with("--report-title="):
			_report_title = arg.get_slice("=", 1)
		elif arg == "--report" or arg == "--report-send":
			_report_at_start = "send" if arg == "--report-send" else "open"
		elif arg.begins_with("--tone="):
			ContentMode.set_mode(arg.get_slice("=", 1), false)
		elif arg.begins_with("--bus-share="):
			_bus_share_override = float(arg.get_slice("=", 1))
		elif arg.begins_with("--camera="):
			for v in arg.get_slice("=", 1).split(","):
				_free_camera.append(float(v))
		elif arg == "--telemetry":
			_telemetry = true
		elif arg == "--junction-report":
			_junction_report = true
		elif arg == "--bumps":
			_bumps = true
		elif arg.begins_with("--topdown"):
			_camera.mode = ChaseCamera.Mode.HIGH
			if arg.contains("="):
				_camera.height_override = float(arg.get_slice("=", 1))
		elif arg == "--graph":
			_graph_view.visible = true
		elif arg == "--map":
			_open_map_on_start = true
		elif arg.begins_with("--map-pick="):
			_map_pick = arg.get_slice("=", 1)
		elif arg.begins_with("--survey="):
			_survey_path = arg.get_slice("=", 1)
			Settings.tester_for_run = true
		elif arg.begins_with("--go-to="):
			_go_to_pick = arg.get_slice("=", 1)
			Settings.tester_for_run = true
		elif arg == "--drive":
			_start_in_car = true
		elif arg.begins_with("--traffic="):
			_traffic_cap = int(arg.get_slice("=", 1))
		elif arg.begins_with("--parking-occupancy="):
			_parking_occupancy = float(arg.get_slice("=", 1))
		elif arg.begins_with("--car="):
			_car_id = arg.get_slice("=", 1)
		elif arg.begins_with("--damage="):
			_start_damage = float(arg.get_slice("=", 1))
		elif arg.begins_with("--peds="):
			_peds_cap = int(arg.get_slice("=", 1))
		elif arg.begins_with("--knockdown-every="):
			_knockdown_every = float(arg.get_slice("=", 1))
		elif arg == "--no-facades":
			FacadeTiler.disabled = true
		elif arg.begins_with("--max-fps="):
			_max_fps = int(arg.get_slice("=", 1))
		elif arg == "--mute":
			_mute = true
		elif arg.begins_with("--time="):
			_start_hour = float(arg.get_slice("=", 1))
		elif arg.begins_with("--day-minutes="):
			_day_minutes = float(arg.get_slice("=", 1))
		elif arg.begins_with("--host"):
			_host_port = int(arg.get_slice("=", 1)) if arg.contains("=") else Session.DEFAULT_PORT
		elif arg.begins_with("--join="):
			_join_address = arg.get_slice("=", 1)
		elif arg.begins_with("--interior="):
			_interior_at_start = arg.get_slice("=", 1)
		elif arg == "--spawn-at-door":
			_spawn_at_door = true
		elif arg.begins_with("--spawn="):
			var parts := arg.get_slice("=", 1).split(",")
			if parts.size() == 2:
				_spawn_override = Vector3(float(parts[0]), 0.0, float(parts[1]))
			elif parts.size() == 3:
				_spawn_override = Vector3(float(parts[0]), 0.0, float(parts[2]))
				_spawn_on_foot_at = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


## Remembers which device the player last used so the hints match it; captures the mouse
## for looking around on foot on the desktop, releasing it for menus.
func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		if event is InputEventMouseMotion and not _keyboard:
			return  # a resting mouse jitters; a key or click switches
		_keyboard = true
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.3):
		_keyboard = false
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and _player != null and not _player.is_driving() and not get_tree().paused and not mouse_free:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _hint(controller: String, keyboard: String) -> String:
	return keyboard if _keyboard else controller


func _start_door() -> InteriorDoors.Door:
	if _interior_doors.doors.is_empty() or not _solo_interiors():
		return null
	var first: InteriorDoors.Door = _interior_doors.doors[0]
	return first if _spawn_at_door or _interior_at_start == first.kit_id else null


func _solo_interiors() -> bool:
	# PlayerSync owns remote replicas, so check the session roster as well as Players.
	return Players.all().size() <= 1 and Session.player_count() <= 1


func _on_interior_peer_joined(_id: int, _info: Dictionary) -> void:
	if _interior_loader != null and not _solo_interiors():
		_interior_loader.leave(_player)


func _interior_target() -> InteriorDoors.Door:
	if _interior_loader == null or _player.is_driving() or _player.stuck_s > 0.0 or not _solo_interiors():
		return null
	var reach: float = _interior_doors.reach_m
	if _interior_loader.is_inside():
		return _interior_loader.current_door() if _interior_loader.exit_in_reach(_player, reach) else null
	return _interior_doors.nearest(_player.global_position, reach)


func _on_interact_requested() -> void:
	if not map_loaded or _player.input_locked:
		return
	if _missions != null and _missions.interact():
		return
	var door: InteriorDoors.Door = _interior_target()
	if door == null:
		return
	var leaving: bool = _interior_loader.is_inside()
	_player.input_locked = true
	_player.velocity = Vector3.ZERO
	_interior_fade.modulate.a = 0.0
	_interior_fade.show()
	var seconds: float = float(InteriorLoader.CONFIG.data["fade_half_s"])
	var fade: Tween = create_tween()
	fade.tween_property(_interior_fade, "modulate:a", 1.0, seconds)
	fade.tween_callback(_cross_interior_door.bind(door, leaving))
	fade.tween_property(_interior_fade, "modulate:a", 0.0, seconds)
	fade.finished.connect(func() -> void:
		_interior_fade.hide()
		_player.input_locked = false)


func _cross_interior_door(door: InteriorDoors.Door, leaving: bool) -> void:
	if _interior_loader.is_inside() != leaving or _interior_target() != door:
		return
	if leaving:
		_interior_loader.leave(_player)
	else:
		_interior_loader.enter(_player, door)


func _log_interior_entered(door: InteriorDoors.Door) -> void:
	PlayLog.event("interior_entered", {"bay": door.bay_id, "kit": door.kit_id}, door.position)


func _update_action_prompt() -> void:
	if not _prompt.visible:
		_net_timer.hide()
		return
	var remaining := _player.net_time_fraction()
	if remaining > 0.0:
		if not _net_timer.visible or _keyboard != _net_prompt_keyboard:
			var binding := Controls.binding_text(Player.NET_STRUGGLE_ACTION, not _keyboard)
			_prompt.text = "NETTED: tap %s to break free" % (binding if not binding.is_empty() else "Jump")
			_net_prompt_keyboard = _keyboard
		_net_timer.value = remaining
		_net_timer.show()
		return
	_net_timer.hide()
	if _player.is_driving() or _player.in_car_move():  # nothing to offer while getting in or out
		_prompt.text = "Land first" if _land_first_s > 0.0 else ""
	elif _player.input_locked or _player.stuck_s > 0.0:
		_prompt.text = ""
	elif _player.nearest_vehicle() != null or _player.nearest_traffic_car() != null:
		_prompt.text = _hint("Y  get in", "E  get in")
	elif _missions != null and _missions.prompt(_player.global_position) != "":
		var what := _missions.prompt(_player.global_position)
		_prompt.text = _hint("Y  " + what, "E  " + what)
	elif _interior_target() == null:
		_prompt.text = ""
	elif _interior_loader.is_inside():
		_prompt.text = _hint("Y  leave", "E  leave")
	else:
		_prompt.text = _hint("Y  enter", "E  enter")


## The HUD's one-line pointer to the full list (the pause menu's Controls tab), which used to be
## the whole layout and ran off the screen.
## The car the player is in, or the one they last drove (the start car until they take another).
## The headlights, the HUD's speed, the reset ring and the horn follow it; a taken car used to
## leave them all on the start car.
func _driven_car() -> VehicleBody3D:
	if _player != null and _player.is_driving() and _player.vehicle != null:
		return _player.vehicle
	return _lit_car if is_instance_valid(_lit_car) else _car


## Moves the headlights to the car being driven (adding them the first time), switches off the
## one left behind, and sets their brightness.
func _light_driven_car(amount: float) -> void:
	var car := _driven_car()
	if car != _lit_car:
		if is_instance_valid(_lit_car) and _lit_car.has_method("set_headlights"):
			_lit_car.set_headlights(0.0)
		if car.has_method("add_headlights") and (car.get("_headlights") as Array).is_empty():
			var preset: Dictionary = Settings.presets.get(Settings.current_preset_name, {})
			car.add_headlights(bool(preset.get("headlight_shadows", false)))
		_lit_car = car
	if car.has_method("set_headlights"):
		car.set_headlights(amount)


func _controls_hint() -> String:
	return _hint("Menu: pause, controls (LB / RB tabs)", "Esc: pause, controls (Q / E tabs)")


## True while a menu covers play (pause menu, full map, character creator, report form): the
## HUD (minimap, position line, badges) steps back for it (update-menu-design).
func menu_open() -> bool:
	return _pause_menu.visible or _overview.visible or _creator.visible or _report_form.visible


func _physics_process(delta: float) -> void:
	if map_loaded and _pack != null and _player != null and not get_tree().paused:
		# Every peer, guests too: only the car this player drives.
		_kerb_feel.step(_player.vehicle as VehicleBody3D if _player.is_driving() else null, _pack.kerbs, _vehicle_audio if is_instance_valid(_vehicle_audio) else null, _camera, delta)
	if get_tree().paused or not map_loaded or _traffic == null or _player == null or (Session.is_online() and not Session.is_host()):
		return
	var grid := _occupancy
	if _bench_elapsed > BENCH_WARMUP_S:
		_record_occupancy_cost(grid, _traffic.lane_occupancy)
	grid.begin_frame(delta)
	var body: Node3D = Players.local_controlled_body()
	grid.add_body(body, WorldOccupancy.Kind.PLAYER_CAR if body is VehicleBody3D else WorldOccupancy.Kind.PLAYER_FOOT)
	for i in range(_player_cars.size() - 1, -1, -1):
		var car := _player_cars[i]
		if not is_instance_valid(car):
			_player_cars.remove_at(i)
		elif car != body:
			grid.add_body(car, WorldOccupancy.Kind.PLAYER_CAR)
	if _player_sync != null:
		for id in _player_sync.remotes:
			var remote: RemotePlayer = _player_sync.remotes[id]
			var controlled := remote.controlled_body()
			grid.add_body(controlled, WorldOccupancy.Kind.PLAYER_FOOT if controlled == remote else WorldOccupancy.Kind.PLAYER_CAR)
	if _ambulances != null:
		for ambulance in _ambulances.bodies():
			grid.add_body(ambulance, WorldOccupancy.Kind.EMERGENCY)
	# Snapshot these managers before they advance. Traffic registers its own agents in step.
	if _peds != null:
		_peds.register_occupancy(grid, delta)
	if _police != null:
		_police.register_occupancy(grid)
	if _factions != null:
		_factions.register_occupancy(grid)
	if _missions != null:
		for giver: Node3D in _missions.givers.values():
			grid.add_body(giver, WorldOccupancy.Kind.PLAYER_FOOT)  # walkers stop for a giver as for a player


func _record_occupancy_cost(grid: WorldOccupancy, lanes: LaneOccupancy) -> void:
	_occupancy_samples += 1
	_occupancy_totals[0] += grid.entries_added
	_occupancy_totals[1] += grid.cells_touched + grid.cells_visited
	_occupancy_totals[2] += grid.query_calls
	_occupancy_totals[3] += grid.candidates_tested
	_occupancy_totals[4] += lanes.intervals_stamped
	_occupancy_totals[5] += lanes.route_lanes
	_occupancy_totals[6] += lanes.intervals_read
	_occupancy_totals[7] += lanes.lanes_considered
	_occupancy_totals[8] += lanes.segments_tested
	_occupancy_totals[9] += grid.cost_usec * 0.001
	_occupancy_totals[10] += (lanes.rebuild_usec + lanes.query_usec) * 0.001


func _process(delta: float) -> void:
	_catch_fallen_player()
	if _player != null and (get_tree().paused or _player.is_driving() or not _keyboard or mouse_free) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	($HUD as CanvasLayer).visible = not menu_open() and not hud_hidden
	var indoors := _interior_loader != null and _interior_loader.is_inside()
	_minimap.visible = not indoors
	if _car != null and map_loaded:  # not while the map is still being set up
		var body: Node3D = Players.local_controlled_body()
		if _lap_label != null and _pack != null:
			var was_visible := _lap.visible
			var was_current := _lap.current_s
			_lap.update(body.global_position, _pack.graph, delta)
			if OS.has_environment("CODE430_LAP_DEBUG") and (was_visible != _lap.visible or (was_current >= 0.0) != (_lap.current_s >= 0.0)):
				var hit := _pack.graph.nearest_edge(body.global_position, 20.0)
				print("lap: at %s visible %s current %.2f nearest %s" % [body.global_position.round(), _lap.visible, _lap.current_s, hit["edge"].name if not hit.is_empty() else "-"])
			_lap_label.visible = _lap.visible
			_lap_label.text = _lap.readout()
		var anchors := PackedVector3Array([body.global_position])
		if body is FlyableHelicopter:
			var heli := body as FlyableHelicopter
			var reach := float((Settings.presets.get(Settings.current_preset_name, {}) as Dictionary).get("aircraft_lookahead_m", 300.0))
			anchors.append(ChunkStreamer.look_ahead(heli.global_position, heli.linear_velocity, heli.altitude_m(), heli.tun("lookahead_s"), heli.tun("lookahead_per_height"), reach))
		var bodies := PackedVector3Array([body.global_position])
		if Session.is_host() and _player_sync != null:
			anchors.append_array(_player_sync.remote_positions())
			bodies.append_array(_player_sync.remote_positions())
		bodies = ground_guard_bodies(bodies, _pack)
		anchors.append_array(scenario_anchors)
		if _streamer != null:
			_streamer.anchors = anchors
			_streamer.ground_anchors = bodies
		if _weather != null:
			_weather.mirror = Session.is_online() and not Session.is_host()  # guests follow the host's sky
		if _traffic != null:
			_traffic.anchors = anchors
			if _day_night != null:
				_traffic.hour = _day_night.hour
		if _peds != null:
			_peds.anchors = anchors
			_peds.emergency = _ambulances.calling_bodies() if _ambulances != null else ([] as Array[Node3D])
			_peds.threats.clear()
			if _player != null and _player.is_driving() and is_instance_valid(_player.vehicle):
				_peds.threats.append(_player.vehicle)
			if _knockdown_every > 0.0 and _bench_elapsed > BENCH_WARMUP_S and not anchors.is_empty():
				_knockdown_timer -= delta
				if _knockdown_timer <= 0.0:
					_knockdown_timer = _knockdown_every
					var push := Vector3(randf_range(-1.0, 1.0), 0.15, randf_range(-1.0, 1.0)).normalized() * 900.0
					if _peds.knock_down_nearest(anchors[0], 60.0, push):
						_knockdowns += 1
				_bench_falling.append(_peds.falling_count())
		if _parked != null:
			_parked.anchors = anchors
			if _day_night != null:
				_parked.hour = _day_night.hour
		if _traffic.lanes != null and _graph_view.visible != (_traffic._debug_mesh != null and _traffic._debug_mesh.visible):
			_traffic.set_debug_visible(_graph_view.visible)
	_prompt.visible = not get_tree().paused  # under the pause menu it only showed through the dim
	if _car != null and _player != null:
		_bench_elapsed_hud(delta)
		var body: Node3D = Players.local_controlled_body()
		var net := ""
		if Session.is_online():
			net = "  |  co-op %s %d/%d" % [Session.role, Session.peers.size(), Session.max_players]
		if _day_night != null:
			net = "  |  %s" % _day_night.clock_text() + net
			if _weather != null and _weather.state != "clear":
				net = "  |  %s" % _weather.describe() + net
			var amount := _day_night.night_factor()
			if _weather != null:
				amount = maxf(amount, _weather.headlight_need())  # heavy weather counts as dusk
			if _headlights == Headlights.ON:
				amount = 1.0
			elif _headlights == Headlights.OFF:
				amount = 0.0
			_light_driven_car(amount)
			if _weather != null and _player.is_driving() and _driven_car().has_method("set_grip_factor"):
				_driven_car().set_grip_factor(_weather.grip_factor())
			if _headlights != Headlights.AUTO:
				net += "  |  lights %s" % ("on" if _headlights == Headlights.ON else "off")
		var position_line := ""
		if not indoors:
			position_line = "\nx %.0f  y %.1f  z %.0f     %s" % [
				body.global_position.x, body.global_position.y, body.global_position.z, _controls_hint()]
		if _player.is_driving():
			var alt := "  |  alt %d m" % int(_driven_car().altitude_m()) if _driven_car().has_method("altitude_m") else ""
			_hud.text = "%d km/h%s%s%s" % [int(_driven_car().speed_kph()), alt, net, position_line]
			_land_first_s = maxf(_land_first_s - delta, 0.0)
		else:
			_hud.text = "on foot%s%s" % [net, position_line]
		_update_action_prompt()
	if _autodrive and _car != null:
		_autodrive_step()
	if _telemetry and _car != null and _bench_elapsed >= _telemetry_next:
		_telemetry_next += 1.0
		print("t=%.0f pos=(%.0f, %.1f, %.0f) speed=%.0f steer=%.2f edge=%s s=%.0f up=%.2f road=%s driving=%s driver=%d traffic=%d" % [
			_bench_elapsed, _car.global_position.x, _car.global_position.y, _car.global_position.z,
			_car.speed_kph(), _car.steering, _autodrive_edge.id if _autodrive_edge else "-", _autodrive_distance,
			_car.global_basis.y.y, _road_label, _player.is_driving(), _car.driver_peer_id, _traffic.active_count() if _traffic else 0,
		])
	if _bumps and _car != null and _player != null and _player.is_driving() and delta > 0.0:
		var vy := _car.linear_velocity.y
		var accel := (vy - _last_vy) / delta
		_last_vy = vy
		if absf(accel) > BUMP_THRESHOLD_MPS2 and _bench_elapsed > 1.0:
			var here := _pack.graph.nearest_edge(_car.global_position, 30.0)
			var eid: String = here["edge"].id if not here.is_empty() else "-"
			var ename: String = here["edge"].name if not here.is_empty() else ""
			print("BUMP t=%.1f accel_y=%.0f m/s2 vy=%.1f pos=(%.0f, %.1f, %.0f) speed=%.0f edge=%s %s" % [
				_bench_elapsed, accel, vy, _car.global_position.x, _car.global_position.y, _car.global_position.z, _car.speed_kph(), eid, ename,
			])
	if _fixed_cam != null and not _fixed_cam.current:
		_fixed_cam.current = true  # the player's cameras grab the viewport on enter/exit; the fixed view wins
	# This node runs while paused so menus work; D-pad up and down navigate those menus (pause,
	# map, character creator), so the driving hotkeys on the same buttons only fire in play.
	var in_play := not get_tree().paused
	if in_play and Input.is_action_just_pressed("headlights_cycle") and _player != null and _player.is_driving():
		_headlights = (_headlights + 1) % 3
	var driving := _player != null and _player.is_driving()
	_camera.look_behind = in_play and driving and Input.is_action_pressed("look_behind")
	var on_foot := in_play and _player != null and not driving and not _player.input_locked
	if driving and _player.vehicle != null and _player.vehicle.has_method("can_enter") and not _player.vehicle.can_enter() and _player.vehicle.linear_velocity.length() < 3.0:
		_player.try_exit_vehicle()  # a wreck that will burn: out before it does
	_reset_ring.progress = _driven_car().reset_progress() if driving else _step_foot_reset(on_foot and Input.is_action_pressed("reset_vehicle"), delta)
	if _wanted != null:
		_wanted.target = Players.local_controlled_body()
	if _police != null and _day_night != null:
		_police.night = _day_night.night_factor()
	if _traffic != null and _day_night != null:
		_traffic.night = _day_night.night_factor()
	if _minimap != null:
		var blips: Array = []
		if _ambulances != null:
			for at in _ambulances.positions():
				blips.append({"at": at, "color": Color(0.9, 0.15, 0.2)})
		if _police != null:
			for m: Dictionary in _police.markers():
				blips.append({"at": m["at"], "shape": "helicopter" if m["kind"] == "helicopter" else "dot", "flash": m["kind"] != "officer", "seen": m["sees"], "searching": m["searching"]})
		if _pickups != null and _player != null:
			for pk: Dictionary in _pickups.nearby(_player.global_position):
				blips.append({"at": pk["at"], "shape": "pickup", "kind": pk["kind"], "color": ContentMode.hud_accent(), "useful": pk["useful"]})
		if _missions != null:
			var marks := _missions.map_markers()
			for mk: Dictionary in marks:
				var xz: Vector2 = mk["at"]
				blips.append({"at": Vector3(xz.x, 0.0, xz.y), "shape": mk["shape"]})
			_overview.mission_markers = marks
		_minimap.blips = blips
	if _vitals != null and _player != null:
		_vitals.show_vitals(_player.health, _player.max_health, _player.armour, _player.max_armour)
	if _seen_badge != null and _wanted != null:
		_seen_badge.show_wanted(_wanted.stars, _wanted.helicopter_sees, _wanted.ground_sees, _wanted.hidden_progress())
	if _heat_glyph != null and _factions != null and _player != null:
		_heat_glyph.show_heat(_factions.heat_shown(), _factions.in_turf(_player.global_position), _factions.tags)
		if OS.has_environment("CODE430_HEAT_DEBUG") and Engine.get_process_frames() % 120 == 0:
			print("heat glyph: heat %.2f visible %s at %s size %s" % [_heat_glyph.heat, _heat_glyph.visible, _heat_glyph.global_position, _heat_glyph.size])
	if in_play and driving and Input.is_action_just_pressed("horn") and _peds != null:
		_peds.startle(_driven_car().global_position, HORN_STARTLE_M)
	if in_play and Input.is_action_just_pressed("camera_cycle") and _player != null and _player.is_driving():
		_camera.cycle_mode()
		_camera.look_at(_driven_car().global_position, Vector3.UP)
	if _bench_seconds > 0.0:
		_bench_elapsed += delta
		if _bench_elapsed > BENCH_WARMUP_S:
			if map_loaded and not get_tree().paused:
				_bench_clock.frame(delta)  # in play only: the loading screen's own stalls aren't play
			else:
				_bench_clock.skip()  # loading or paused: not play, and not one long frame on resume
			if _fly_reverse_at > 0.0 and _bench_elapsed >= _fly_reverse_at and _bench_heli != null and not _fly_input.is_empty():
				_fly_reverse_at = -1.0
				_fly_input = {"move": -(_fly_input["move"] as Vector2), "climb": _fly_input["climb"], "yaw": _fly_input["yaw"]}
				_bench_heli.test_input = _fly_input
				var m: Vector2 = _fly_input["move"]
				_bench_clock.reversed(Basis(Vector3.UP, _bench_heli.heading) * Vector3(m.x, 0.0, m.y))
			_bench_frames.append(delta * 1000.0)
			var rid := get_viewport().get_viewport_rid()
			_bench_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
			_bench_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
			# Godot refreshes this monitor once a second with that second's slowest physics frame;
			# read it once a second, or one spike counts for every frame of its second.
			if _bench_elapsed >= _bench_physics_next_s:
				_bench_physics_next_s = _bench_elapsed + 1.0
				_bench_physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		if _bench_elapsed >= _bench_seconds + BENCH_WARMUP_S and not _bench_done:
			_bench_done = true
			_print_benchmark()
			if _music_recorder != null:
				_music_recorder.set_recording_active(false)
				var rec := _music_recorder.get_recording()
				if rec != null:
					rec.save_to_wav(_record_music)
					print("music recording: %s (%.1f s)" % [_record_music, rec.get_length()])
			if _screenshot_path != "":
				await RenderingServer.frame_post_draw
				var err := get_viewport().get_texture().get_image().save_png(_screenshot_path)
				print("screenshot: %s (%s)" % [_screenshot_path, error_string(err)])
			get_tree().quit()


func _print_benchmark() -> void:
	if _radio != null:
		print("benchmark: " + _radio.describe())
	var sorted := _bench_frames.duplicate()
	sorted.sort()
	var sum := 0.0
	for f in sorted:
		sum += f
	var n := sorted.size()
	if n == 0:
		print("benchmark: no frames recorded")
		return
	var travelled := Players.local_controlled_body().global_position.distance_to(_start_position) if _car != null else 0.0
	var cpu_sum := 0.0
	var gpu_sum := 0.0
	for v in _bench_cpu:
		cpu_sum += v
	for v in _bench_gpu:
		gpu_sum += v
	var render_note := "render cpu %.2f ms gpu %.2f ms (measured, pacing-independent)" % [cpu_sum / maxf(_bench_cpu.size(), 1), gpu_sum / maxf(_bench_gpu.size(), 1)]
	print("benchmark: %d frames, avg %.2f ms, p50 %.2f ms, p95 %.2f ms, p99 %.2f ms, max %.2f ms, preset %s, deck detected %s, %s, travelled %.0f m, draw calls %d, %s" % [
		n, sum / n, sorted[n / 2], sorted[int(n * 0.95)], sorted[int(n * 0.99)], sorted[n - 1],
		Settings.current_preset_name, Settings.is_steam_deck, "autodrive" if _autodrive else "static", travelled,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		RenderingServer.get_video_adapter_name(),
	])
	print("benchmark: %s" % render_note)
	for line in _bench_clock.summary():
		print(line)
	if _parked != null:
		print("benchmark: parked cars %d, bodies %s" % [_parked.cars.size(), _parked.body_pool_line()])
	if _traffic != null:
		var phys_sum := 0.0
		var phys_max := 0.0
		for v in _bench_physics:
			phys_sum += v
			phys_max = maxf(phys_max, v)
		var phys_mean := phys_sum / maxi(_bench_physics.size(), 1)
		print("benchmark: traffic agents %d, physics process mean %.2f ms max %.2f ms" % [_traffic.active_count(), phys_mean, phys_max])
	if _traffic != null:
		print("benchmark: traffic cost %s" % _traffic.profile_line())
		var occupancy_means: Array[float] = []
		for total in _occupancy_totals:
			occupancy_means.append(total / maxi(_occupancy_samples, 1))
		print(("benchmark: occupancy entries %.2f cells %.2f queries %.2f candidates %.2f stamped %.2f "
			+ "route lanes %.2f intervals read %.2f lanes considered %.2f segments tested %.2f " +
			"(per frame, mean) cost grid %.2f ms lanes %.2f ms") % occupancy_means)
	if _peds != null:
		print("benchmark: pedestrians %d, cost %s" % [_peds.active_count(), _peds.profile_line()])
		if _knockdown_every > 0.0:
			var falling := 0.0
			for f in _bench_falling:
				falling += f
			print("benchmark: knockdowns %d, ragdolls falling on average %.2f per frame" % [_knockdowns, falling / maxf(_bench_falling.size(), 1.0)])
	if _streamer != null:
		print("benchmark: chunks in scene %d, built %d, downgraded %d, freed %d, failed %d, first playable %d ms" % [_streamer.chunk_count(), _streamer.stats["built"], _streamer.stats["downgraded"], _streamer.stats["freed"], _streamer.stats["failed"], _first_playable_ms])
		if _lap_label != null:
			print("benchmark: lap %s (on loop %s)" % [_lap.readout(), _lap.visible])
		print("benchmark: streamer cost add max %.1f ms (ema %.2f), shapes max %.1f ms (ema %.2f), frames over 8 ms %d" % [_streamer.profile["add_max_ms"], _streamer.profile["add_ema_ms"], _streamer.profile["shape_max_ms"], _streamer.profile["shape_ema_ms"], _streamer.profile["slow_frames"]])
		var facade: Dictionary = _streamer.facade_profile
		print("benchmark: facade cache hits %d misses %d, attach max %.2f ms, worker tiling max %.2f ms, attach frames over budget %d" % [
			facade["hits"], facade["misses"], facade["attach_max_ms"], facade["tiling_max_ms"], facade["attach_over_budget"]])
		print("benchmark: facade slowest part %.2f ms (%s), slowest swap to kit %.2f ms" % [
			facade["part_max_ms"], facade["part_max_name"], facade["show_max_ms"]])


const AUTODRIVE_LOOKAHEAD_M := 14.0
const AUTODRIVE_THROTTLE := 0.6
const AUTODRIVE_STEER_GAIN := 1.4
const AUTODRIVE_GRIP_MPS2 := 4.0  # on a race track: a careful driver's cornering
const AUTODRIVE_BRAKING_MPS2 := 3.0
const AUTODRIVE_SIGHT_M := 240.0  # how far ahead it looks for corners
const AUTODRIVE_CORNER_STEP_M := 12.0
## Autodrive aims for this fraction of the edge's speed limit.
const AUTODRIVE_SPEED_FRACTION := 0.9


## Pure-pursuit along the road graph: steer toward a point ahead on the current
## edge, hop to the straightest outgoing edge at its end.
func _autodrive_step() -> void:
	if _autodrive_edge == null:
		return
	var pl := _autodrive_edge.polyline
	if _autodrive_reverse:
		pl = pl.duplicate()
		pl.reverse()
	var car_pos := _car.global_position
	# Advance the tracked distance to the closest point ahead of the car.
	var total := RoadGeometry.length_xz(pl)
	var probe := _autodrive_distance
	var best_d := INF
	var best_s := _autodrive_distance
	while probe <= total:
		var q := RoadGeometry.point_at(pl, probe)
		var d := Vector2(q.x - car_pos.x, q.z - car_pos.z).length()
		if d < best_d:
			best_d = d
			best_s = probe
		probe += 5.0
	_autodrive_distance = best_s
	var target_s := _autodrive_distance + AUTODRIVE_LOOKAHEAD_M
	if target_s >= total:
		var end_node := _autodrive_edge.to_node if not _autodrive_reverse else _autodrive_edge.from_node
		var next := _next_edge(end_node, _autodrive_edge)
		if next == null:
			_car.override_throttle = 0.0
			return
		_autodrive_reverse = next.to_node == end_node
		_autodrive_edge = next
		_autodrive_distance = 0.0
		target_s = minf(AUTODRIVE_LOOKAHEAD_M, RoadGeometry.length_xz(next.polyline))
		pl = next.polyline
		if _autodrive_reverse:
			pl = pl.duplicate()
			pl.reverse()
	var target := RoadGeometry.point_at(pl, target_s)
	var local := _car.to_local(target)
	var angle := atan2(-local.x, -local.z)  # forward is -z; positive = target is to the left
	_car.override_steer = clampf(angle * AUTODRIVE_STEER_GAIN, -1.0, 1.0)
	var limit_kph := float(_autodrive_edge.speed_kph) * AUTODRIVE_SPEED_FRACTION
	if _autodrive_edge.road_class == "raceway":
		limit_kph = minf(limit_kph, _autodrive_corner_kph(pl))
		_car.override_brake = 0.6 if _car.speed_kph() > limit_kph + 5.0 else 0.0
	_car.override_throttle = AUTODRIVE_THROTTLE if _car.speed_kph() < limit_kph else 0.0


## The fastest the car may go now and still make every corner of the next stretch: each corner's own
## speed at AUTODRIVE_GRIP_MPS2, plus what AUTODRIVE_BRAKING_MPS2 takes off on the way there.
func _autodrive_corner_kph(pl: PackedVector3Array) -> float:
	var ahead := PackedVector3Array()
	var s := _autodrive_distance
	var total := RoadGeometry.length_xz(pl)
	var edge := _autodrive_edge
	var reverse := _autodrive_reverse
	while ahead.size() * AUTODRIVE_CORNER_STEP_M < AUTODRIVE_SIGHT_M:
		if s > total:
			var end_node := edge.from_node if reverse else edge.to_node
			edge = _next_edge(end_node, edge)
			if edge == null:
				break
			reverse = edge.to_node == end_node
			pl = edge.polyline.duplicate()
			if reverse:
				pl.reverse()
			s -= total
			total = RoadGeometry.length_xz(pl)
			continue
		ahead.append(RoadGeometry.point_at(pl, s))
		s += AUTODRIVE_CORNER_STEP_M
	var best := INF
	for i in range(1, ahead.size() - 1):
		var a := Vector2(ahead[i].x - ahead[i - 1].x, ahead[i].z - ahead[i - 1].z)
		var b := Vector2(ahead[i + 1].x - ahead[i].x, ahead[i + 1].z - ahead[i].z)
		var bend := absf(a.angle_to(b)) / AUTODRIVE_CORNER_STEP_M  # 1 / radius
		var corner_v2 := AUTODRIVE_GRIP_MPS2 / maxf(bend, 0.0005)
		best = minf(best, corner_v2 + 2.0 * AUTODRIVE_BRAKING_MPS2 * float(i - 1) * AUTODRIVE_CORNER_STEP_M)
	return sqrt(best) * 3.6


## The outgoing edge at a node that best continues the direction of `from`.
func _next_edge(node_id: String, from: RoadGraph.RoadEdge) -> RoadGraph.RoadEdge:
	var arrive := -_pack.graph.direction_from(from, node_id)
	var best: RoadGraph.RoadEdge = null
	var best_dot := -2.0
	for eid in _pack.graph.incident(node_id):
		if eid == from.id:
			continue
		var e: RoadGraph.RoadEdge = _pack.graph.edges[eid]
		if e.oneway and e.to_node == node_id:
			continue  # would be driving against a one-way
		var dot := arrive.dot(_pack.graph.direction_from(e, node_id))
		if from.road_class == "raceway" and e.osm_way_id == from.osm_way_id:
			dot += 2.0  # stay on the circuit, not its pit lane or a short cut
		if dot > best_dot:
			best_dot = dot
			best = e
	return best


## Points the minimap and the overview map's arrow at the camera's look on foot (what the
## player sees and aims along) and at the car's heading when driving (hud fix, 2026-10-08).
func _set_map_heading(on_foot: bool) -> void:
	var source := Callable()
	if on_foot and _player != null:
		source = func() -> Vector3:
			var cam := _player.camera()
			return -cam.global_basis.z if cam != null else -_player.global_basis.z
	_minimap.heading_source = source
	_overview.heading_source = source


## The map pack's OpenStreetMap credit under the minimap (ODbL); the full map lists every
## attribution line in its corner (MapCredits).
func _setup_map_credits() -> void:
	_overview.set_credits(MapCredits.lines(_pack.manifest))
	var text := MapCredits.short_line(_pack.manifest)
	if text == "" or _minimap.get_node_or_null("../MapCredit") != null:
		return
	var credit := MapCredits.label(text, MapCredits.SHORT_PX)
	credit.name = "MapCredit"
	credit.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	credit.offset_left = _minimap.offset_left
	credit.offset_right = _minimap.offset_right
	credit.offset_top = _minimap.offset_bottom + 2.0
	credit.offset_bottom = _minimap.offset_bottom + 2.0 + MapCredits.SHORT_PX + 6.0
	credit.visibility_layer = _minimap.visibility_layer
	_minimap.get_parent().add_child(credit)
	_minimap.visibility_changed.connect(func() -> void: credit.visible = _minimap.visible)


## The weather forecast strip directly above the minimap, the minimap's width; the overview
## map carries its own copy in its corner. Both read the same controller.
func _setup_weather_strip() -> void:
	if _weather == null or _minimap.get_node_or_null("../WeatherStrip") != null:
		return
	var strip := WeatherStrip.new()
	strip.name = "WeatherStrip"
	strip.weather = _weather
	strip.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	var gap := 8.0
	strip.offset_left = _minimap.offset_left
	strip.offset_right = _minimap.offset_left + WeatherStrip.WIDTH_PX
	strip.offset_top = _minimap.offset_top - gap - WeatherStrip.HEIGHT_PX
	strip.offset_bottom = _minimap.offset_top - gap
	strip.visibility_layer = _minimap.visibility_layer
	_minimap.get_parent().add_child(strip)
	if _overview.strip != null:
		_overview.strip.weather = _weather
