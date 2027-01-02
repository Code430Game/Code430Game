class_name Player
extends CharacterBody3D
## On-foot player: camera-relative walk/run/jump, orbit camera on a spring arm,
## and entering/leaving vehicles. Registered in the Players autoload by peer id.
## Forward is -Z. The car keeps rolling when left with nobody in it.

signal entered_vehicle(vehicle: VehicleBody3D)
signal exited_vehicle(vehicle: VehicleBody3D)
## Interact next to a traffic car with no player vehicle nearer: the scene turns it into a vehicle.
## Also a guest's copy of the host's parked helicopter (`take_by_request`): the host decides.
signal take_vehicle_requested(traffic_body: Node3D)
## Interact was pressed on foot with no vehicle in reach.
signal interact_requested
## Get out was pressed but the vehicle won't let them out yet; `reason` "land_first" for an
## aircraft in the air (add-flyable-helicopter).
signal exit_refused(reason: String)
## The lethal on-foot injury state entered or exited.
signal low_health_changed(entered: bool, fraction: float)
## A placement, rig change, vehicle handoff or tone change cleared the hit presentation.
signal hit_feedback_cleared
## The restraint ended naturally or with a struggle press.
signal police_net_released(held_s: float, taps: int, escaped: bool)

const NET_STRUGGLE_ACTION: StringName = &"jump"

@export var config: PlayerConfig
@export var peer_id: int = 1
## The look this body is built from (CharacterProfile); set before adding to the tree, or
## call apply_profile. Empty: the default profile.
var profile: Dictionary = {}

@onready var _pivot: Node3D = $CameraPivot
@onready var _arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var _camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var _body_mesh: Node3D = $Mesh
var _rig: CharacterRig = null
@onready var _shape: CollisionShape3D = $Shape

var vehicle: VehicleBody3D = null
const BODY_HEIGHT_M := 1.8  # standing, at profile height 1.0
## The crouch (add-character-animations 3.2): library clips, standing still and moving. The clip
## lowers the hips itself, so the feet stay on the ground.
const CROUCH_IDLE_CLIP := "Crouch_Idle_Loop"
const CROUCH_WALK_CLIP := "Crouch_Fwd_Loop"
const CROUCH_FADE_S := 0.2
const CROUCH_WALK_MIN_MPS := 0.3
## A cat's trip (add-story-pack): stumble back, catch yourself low, stand up.
const TUMBLE_STUMBLE_CLIP := "Hit_Knockback"
const TUMBLE_STUMBLE_S := 0.7  # then crouched until the tumble ends
const ROLLED_SIDE_MIN := 0.5  # the car's left this level or more: out on that side
const DOOR_EXIT_MIN_UP := 0.7  # roughly 45 degrees over or less: out through the door
var crouching: bool = false  # add-hit-locations-and-cover 2.3
var _stand_height: float = 0.0
var car_move: CarMove = null  # getting in or out through the door (add-car-doors-and-pull-outs 2.2)
var _move_car: VehicleBody3D = null
var _move_exit_at: Vector3 = Vector3.INF
## The camera's yaw relative to the player body.
var _yaw: float = 0.0
## True while look behind is held: the camera faces back over the shoulder.
var look_behind: bool = false
## While true (aim held with a weapon) the camera pulls in over the right shoulder and the
## character faces where it looks.
var aiming: bool = false
## The camera holds still while the weapon wheel is open (add-weapon-selector).
var look_locked: bool = false
## A scene transition is holding movement and interaction.
var input_locked: bool = false
## Seconds left held in place (a police net in clean): no moving, no weapons.
var stuck_s: float = 0.0
var tumble_s: float = 0.0  # down after a cat's trip (add-story-pack): no moving or jumping; not a net
var _tumble_total_s: float = 0.0  # the trip's length, for where the stumble is
var _net_wrap: PoliceNetVisual
var _net_duration_s: float = 0.0
var _net_tap_cut_s: float = 0.0
var _net_immunity_s: float = 0.0
var _net_immunity_left_s: float = 0.0
var _net_held_s: float = 0.0
var _net_taps: int = 0
## Health in modes with lethal weapons (add-police); the scene handles reaching zero.
var health: float = 100.0
var max_health: float = 100.0
## A second bar that takes damage before health (add-pickups); emptied when caught.
var armour: float = 0.0
var max_armour: float = 100.0
var _low_health: bool = false
var _kick_axis: Vector3 = Vector3.RIGHT
var _kick_time_left: float = 0.0
var _hit_pose: Dictionary = {}
var _hit_pose_duration: float = 0.0
var _hit_pose_left: float = 0.0
const AIM_DISTANCE_SHARE := 0.45
const AIM_SHOULDER_M := 0.6
var _pitch: float = 0.0
var _mouse_look: Vector2 = Vector2.ZERO  # accumulated mouse motion this frame, radians
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON  # drawn smoothly between physics steps; the rest of the world isn't (fix/startup-freezes)
	if config == null:
		config = load("res://actors/player/player_config.tres")
	floor_max_angle = deg_to_rad(config.floor_max_angle_deg)
	_arm.spring_length = config.camera_distance_m
	_pivot.position.y = config.camera_height_m
	_pitch = deg_to_rad(config.camera_default_pitch_deg)
	reset_facing()
	apply_profile(profile)
	Players.register(peer_id, self)
	ContentMode.mode_changed.connect(_on_hit_tone_changed)


## Rebuilds the body from a CharacterProfile dictionary.
func apply_profile(p: Dictionary) -> void:
	profile = CharacterProfile.normalise(p)
	if _body_mesh == null:
		return
	clear_hit_feedback()
	if _rig == null:
		_rig = CharacterRig.new()
		_rig.profile = profile
		_body_mesh.add_child(_rig)
	else:
		_rig.apply_profile(profile)
	if _net_wrap != null:
		_fit_net_wrap()


func _exit_tree() -> void:
	if Players.local() == self:
		Players.unregister(peer_id)


## The body the player is controlling right now: the vehicle when driving, else self.
func controlled_body() -> Node3D:
	return vehicle if vehicle != null else self


func is_driving() -> bool:
	return vehicle != null


## The body's rig (a held weapon poses its arm), or null before the body is built.
func rig() -> CharacterRig:
	return _rig


## The rendered on-foot camera.
func camera() -> Camera3D:
	return _camera


## The logical camera pose used by weapons, before incoming-hit deflection.
func aim_transform() -> Transform3D:
	return Transform3D(_arm.global_basis, _camera.global_position)


## Starts a bounded rendered kick and blends a brief directional pose over the body's gait.
func react_to_hit(toward: Vector3, pose: Dictionary, duration: float, heavy: bool) -> void:
	var camera_side: Vector3 = aim_transform().basis.transposed() * toward
	_kick_axis = Vector3(camera_side.z, camera_side.x, 0.0).normalized()
	if _kick_axis.is_zero_approx():
		_kick_axis = Vector3.RIGHT
	_kick_time_left = config.hit_kick_recover_s
	_update_hit_camera()
	var local: Vector3 = _body_mesh.global_basis.transposed() * toward
	if toward.is_zero_approx():
		local = Vector3.FORWARD
	_hit_pose = CharacterRig.impact_pose(local, pose, heavy)
	_hit_pose_duration = duration
	_hit_pose_left = duration
	_update_hit_pose()


## Resets the transient hit pose, kick, indicator and contact effects.
func clear_hit_feedback() -> void:
	_kick_time_left = 0.0
	_hit_pose_left = 0.0
	_hit_pose.clear()
	_update_hit_camera()
	_update_hit_pose()
	hit_feedback_cleared.emit()


## Takes `damage` off the armour first (add-pickups) and returns what is left for health.
func absorb_with_armour(damage: float) -> float:
	var absorbed := clampf(armour, 0.0, maxf(damage, 0.0))
	armour -= absorbed
	return damage - absorbed


## True below the injury threshold while alive, on foot and in a lethal tone.
func is_low_health() -> bool:
	return _low_health


## Updates the injury state after damage, healing, placement or a vehicle transition.
func refresh_low_health() -> void:
	var fraction: float = health / max_health if max_health > 0.0 else 0.0
	var active: bool = not is_driving() and ContentMode.flag("lethal_weapons") \
		and fraction > 0.0 and fraction < config.low_health_fraction
	if active != _low_health:
		_low_health = active
		low_health_changed.emit(active, clampf(fraction, 0.0, 1.0))


func _on_hit_tone_changed(_id: String) -> void:
	clear_hit_feedback()
	clear_police_net()
	refresh_low_health()


## Whether a new police net can hold this player.
func can_be_netted() -> bool:
	return not is_driving() and stuck_s <= 0.0 and _net_immunity_left_s <= 0.0


## Starts a new restraint and shows the wrap if this hit is eligible.
func apply_police_net(seconds: float, tap_cut_s: float, immunity_s: float) -> bool:
	if seconds <= 0.0 or not can_be_netted():
		return false
	stuck_s = seconds
	_net_duration_s = seconds
	_net_tap_cut_s = tap_cut_s
	_net_immunity_s = immunity_s
	_net_held_s = 0.0
	_net_taps = 0
	if _net_wrap == null:
		_net_wrap = PoliceNetVisual.new()
		_net_wrap.name = "PoliceNetWrap"
		_body_mesh.add_child(_net_wrap)
	_fit_net_wrap()
	_net_wrap.show()
	return true


## A cat tripped the player (add-story-pack): down for `seconds` (no net, no damage; the hit
## feedback shows the fall). A net already holding them is left alone.
func tumble(seconds: float) -> void:
	if not is_driving():
		tumble_s = maxf(tumble_s, seconds)
		_tumble_total_s = tumble_s
		if _rig != null:
			_rig.play_clip(TUMBLE_STUMBLE_CLIP, "full", 0.08, false, true)


## The fraction of the original net timer remaining, for the local HUD.
func net_time_fraction() -> float:
	return stuck_s / _net_duration_s if _net_duration_s > 0.0 else 0.0


## Clears restraint on placement or a vehicle handoff and starts post-net immunity.
func clear_police_net() -> void:
	if _net_duration_s > 0.0:
		_net_immunity_left_s = _net_immunity_s
		_net_duration_s = 0.0
	stuck_s = 0.0
	if _net_wrap != null:
		_net_wrap.hide()


func _fit_net_wrap() -> void:
	var build: float = profile["build"]
	_net_wrap.scale = Vector3(build, float(profile["height"]), build)


func _step_police_net(delta: float, struggle: bool) -> void:
	if stuck_s <= 0.0:
		_net_immunity_left_s = maxf(0.0, _net_immunity_left_s - delta)
		return
	_net_held_s += minf(stuck_s, delta)
	stuck_s = maxf(0.0, stuck_s - delta)
	var escaped := false
	if struggle and not is_zero_approx(stuck_s):
		_net_taps += 1
		stuck_s = maxf(0.0, stuck_s - _net_tap_cut_s)
		escaped = stuck_s < delta or is_zero_approx(stuck_s)
	if escaped or is_zero_approx(stuck_s):
		var was_netted := _net_duration_s > 0.0
		clear_police_net()
		if was_netted:
			police_net_released.emit(_net_held_s, _net_taps, escaped)


func _update_hit_camera() -> void:
	if _camera == null:
		return
	var recovery: float = config.hit_kick_recover_s
	var weight: float = clampf(_kick_time_left / recovery, 0.0, 1.0) if recovery > 0.0 else 0.0
	_camera.quaternion = Quaternion(_kick_axis, deg_to_rad(config.hit_kick_deg) * weight * weight)


func _update_hit_pose() -> void:
	if _rig == null:
		return
	var weight: float = _hit_pose_left / _hit_pose_duration if _hit_pose_duration > 0.0 else 0.0
	_rig.hit_pose = _hit_pose
	_rig.hit_weight = weight
	_rig.repose()


## Makes this player's camera the active one.
func activate_camera() -> void:
	_camera.current = true


func _physics_process(delta: float) -> void:
	refresh_low_health()
	if input_locked:
		_step_police_net(delta, false)
		return
	if car_move != null:
		_step_car_move(delta)
		return
	if is_driving():
		_step_police_net(delta, false)
		global_position = vehicle.global_position  # keep the body with the car for minimap and distance checks
		if Input.is_action_just_pressed("interact") and peer_id == Players.LOCAL_PEER_ID:
			try_exit_vehicle(true)
		return
	if _kick_time_left > 0.0:
		_kick_time_left = maxf(0.0, _kick_time_left - delta)
		_update_hit_camera()
	if _hit_pose_left > 0.0:
		_hit_pose_left = maxf(0.0, _hit_pose_left - delta)
		_rig.hit_weight = _hit_pose_left / _hit_pose_duration
	var was_netted := stuck_s > 0.0
	var was_tumbling := tumble_s > 0.0
	_orbit(delta)
	_move(delta)
	if _rig != null:
		var ground_speed := Vector3(velocity.x, 0.0, velocity.z).length()
		if tumble_s > 0.0:
			if _tumble_total_s - tumble_s >= TUMBLE_STUMBLE_S:
				_rig.play_clip(CROUCH_IDLE_CLIP, "full", CROUCH_FADE_S)  # caught themselves, low
		elif was_tumbling and not crouching:
			_rig.stop_clip("full", CROUCH_FADE_S * 1.5)  # back on their feet
		if crouching and tumble_s <= 0.0:
			_rig.play_clip(CROUCH_WALK_CLIP if ground_speed > CROUCH_WALK_MIN_MPS else CROUCH_IDLE_CLIP, "full", CROUCH_FADE_S)
		_rig.advance(delta, ground_speed)
	if not was_netted and stuck_s <= 0.0 and Input.is_action_just_pressed("interact") and peer_id == Players.LOCAL_PEER_ID:
		var target := car_to_enter(nearest_vehicle(), nearest_traffic_car())
		if target == null:
			interact_requested.emit()
		elif target is VehicleBody3D and target.get("take_by_request") != true:
			begin_enter(target as VehicleBody3D)
		else:
			take_vehicle_requested.emit(target)


## Running: sprint held, or the left stick pushed past `run_tilt` (update-stick-run). Keyboard
## movement keys always read as full tilt, so the stick rule reads the stick, not the movement.
static func runs(sprint_held: bool, stick_tilt: float, run_tilt: float) -> bool:
	return sprint_held or stick_tilt >= run_tilt


## How far the left stick is pushed, 0..1, on any connected pad.
static func left_stick_tilt() -> float:
	var most := 0.0
	for pad in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
		most = maxf(most, minf(v.length(), 1.0))
	return most


func _orbit(delta: float) -> void:
	look_behind = Input.is_action_pressed("look_behind") and not get_tree().paused
	var look := Vector2.ZERO if look_locked else Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if look_locked:
		_mouse_look = Vector2.ZERO
	_yaw = wrapf(_yaw - look.x * config.camera_orbit_speed_rad_s * delta - _mouse_look.x, -PI, PI)
	_pitch = clampf(_pitch + look.y * config.camera_orbit_speed_rad_s * delta + _mouse_look.y, deg_to_rad(config.camera_pitch_min_deg), deg_to_rad(config.camera_pitch_max_deg))
	_mouse_look = Vector2.ZERO
	var k := clampf(10.0 * delta, 0.0, 1.0)
	_arm.spring_length = lerpf(_arm.spring_length, config.camera_distance_m * (AIM_DISTANCE_SHARE if aiming else 1.0), k)
	_arm.position.x = lerpf(_arm.position.x, AIM_SHOULDER_M if aiming else 0.0, k)
	_apply_camera_angles()
	if aiming:
		_body_mesh.rotation.y = lerp_angle(_body_mesh.rotation.y, _pivot.rotation.y, k)


## Mouse look while the mouse is captured (the scene captures it on the desktop when on foot).
func _unhandled_input(event: InputEvent) -> void:
	if not input_locked and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and peer_id == Players.LOCAL_PEER_ID:
		var m := event as InputEventMouseMotion
		_mouse_look += m.relative * config.mouse_look_rad_per_px


func _apply_camera_angles() -> void:
	_pivot.rotation = Vector3(-_pitch, _yaw + (PI if look_behind else 0.0), 0.0)


## Puts the player at `at`, at rest: a respawn, a "go to", a door. Use this, not global_position,
## for any jump across the map.
func place_at(at: Vector3) -> void:
	global_position = at
	velocity = Vector3.ZERO
	_let_go_of_floor()


## The engine carries a character along with the body it last stood on, at that body's speed where
## the character now is: 3 km from a car that rocks a little, that is 120 m/s (#500). Standing on
## nothing for one move makes it forget the body.
func _let_go_of_floor() -> void:
	if platform_floor_layers == 0:
		return  # already letting go
	_platform_layers = platform_floor_layers
	platform_floor_layers = 0


var _platform_layers: int = 0  # platform_floor_layers to put back after the next move; 0 for none


## Points the body and the camera along `yaw` at `elevation` radians above level (scripted
## runs and tests; a player aims with the stick).
func aim_at(yaw: float, elevation: float) -> void:
	_yaw = wrapf(yaw, -PI, PI)
	_pitch = -elevation
	_body_mesh.rotation.y = _yaw
	_apply_camera_angles()


## Aligns the rig with the camera's orbit after placement, optionally setting a new local yaw.
func reset_facing(local_yaw: float = NAN) -> void:
	# Upright whatever came before (every exit, respawn and position reset passes here): a player
	# once left leaning with a car stayed leaning through a bust and a respawn.
	if is_inside_tree():
		global_basis = Basis(Vector3.UP, global_rotation.y)
	_yaw = wrapf(_yaw if is_nan(local_yaw) else local_yaw, -PI, PI)
	_body_mesh.rotation.y = _yaw
	_apply_camera_angles()
	clear_hit_feedback()


## Set by a scenario (add-trailer-scenarios): the world direction to move in instead of the
## stick (ZERO stands still), running or walking; INF hands control back to the stick.
var scripted_wish: Vector3 = Vector3.INF
var scripted_run: bool = true
var scripted_speed_mps: float = NAN  # a scenario's own speed; NAN uses the run or walk speed


## The way the character faces, world yaw: on foot the body mesh turns, not this node, so a
## camera that follows the player from behind needs this (the scenario camera's follow).
func facing_yaw() -> float:
	return _body_mesh.global_rotation.y if _body_mesh != null else global_rotation.y


func _move(delta: float) -> void:
	var was_netted := stuck_s > 0.0
	var jump_pressed := Input.is_action_just_pressed(NET_STRUGGLE_ACTION)
	if peer_id == Players.LOCAL_PEER_ID and Input.is_action_just_pressed("crouch") and stuck_s <= 0.0:
		set_crouching(not crouching)
	if crouching and jump_pressed and stuck_s <= 0.0:
		set_crouching(false)  # jump stands you up first
		jump_pressed = false
	_step_police_net(delta, jump_pressed)
	var wading := is_wading()
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif jump_pressed and not was_netted and not wading and tumble_s <= 0.0:
		velocity.y = config.jump_velocity(_gravity)
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	tumble_s = maxf(0.0, tumble_s - delta)
	if stuck_s > 0.0 or tumble_s > 0.0:
		input = Vector2.ZERO
		velocity.x = 0.0
		velocity.z = 0.0
	var cam_forward := -_pivot.global_basis.z
	if look_behind:
		cam_forward = -cam_forward  # glancing back does not turn the stick round
	cam_forward.y = 0.0
	cam_forward = cam_forward.normalized()
	var cam_right := Vector3(-cam_forward.z, 0.0, cam_forward.x)
	var wish := (cam_right * input.x + cam_forward * -input.y)
	var speed := config.run_speed_mps if runs(Input.is_action_pressed("sprint"), left_stick_tilt(), config.run_stick_tilt) else config.walk_speed_mps
	if scripted_wish != Vector3.INF:  # a scenario moves the player (add-trailer-scenarios)
		wish = scripted_wish if stuck_s <= 0.0 and tumble_s <= 0.0 else Vector3.ZERO
		speed = scripted_speed_mps if not is_nan(scripted_speed_mps) else (config.run_speed_mps if scripted_run else config.walk_speed_mps)
	if crouching:
		speed = config.walk_speed_mps * config.crouch_speed_share
	if is_low_health():
		speed *= config.low_health_speed_factor
	if wading:
		speed *= config.wade_speed_factor
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	if wish.length_squared() > 0.0:
		wish = wish.normalized()
		horizontal = horizontal.move_toward(wish * speed, config.acceleration_mps2 * delta)
		if not aiming:
			var local_wish: Vector3 = global_basis.inverse() * wish
			var target_yaw: float = atan2(-local_wish.x, -local_wish.z)
			_body_mesh.rotation.y = lerp_angle(_body_mesh.rotation.y, target_yaw, clampf(config.turn_speed_rad_s * delta, 0.0, 1.0))
	else:
		horizontal = horizontal.move_toward(Vector3.ZERO, config.deceleration_mps2 * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var was_on_floor := is_on_floor()
	move_and_slide()
	if _platform_layers != 0:
		platform_floor_layers = _platform_layers
		_platform_layers = 0
	if was_on_floor and is_on_wall() and wish.length_squared() > 0.0:
		step_up(wish * maxf(speed * delta, STEP_REACH_M))


const STEP_REACH_M := 0.15  # how far forward a step-up looks for the top of the step


## Climbs a step no taller than config.step_height_m (a curb, a stair) in the way of `motion`:
## lifts, moves over, and drops onto the top if there is room overhead and the top is a floor.
## Returns whether it stepped.
func step_up(motion: Vector3) -> bool:
	var h := config.step_height_m
	if h <= 0.0 or motion.length_squared() < 1e-6:
		return false
	var at := global_transform
	if test_move(at, Vector3.UP * h):
		return false  # no headroom
	var raised := at.translated(Vector3.UP * h)
	if test_move(raised, motion):
		return false  # taller than a step: a wall
	var ahead := raised.translated(motion)
	var hit := KinematicCollision3D.new()
	if not test_move(ahead, Vector3.DOWN * h, hit):
		return false  # nothing to stand on up there
	if hit.get_normal().angle_to(Vector3.UP) > floor_max_angle:
		return false
	global_position = ahead.origin + hit.get_travel()
	velocity.y = 0.0
	return true


## True while standing on a wading floor (chest deep in water): slower, no jumping.
func is_wading() -> bool:
	if not is_on_floor():
		return false
	for i in range(get_slide_collision_count()):
		var collider := get_slide_collision(i).get_collider()
		if collider is Node and (collider as Node).is_in_group("water"):
			return true
	return false


## Closest vehicle with a seat within enter range, or null.
func nearest_vehicle() -> VehicleBody3D:
	var best: VehicleBody3D = null
	var best_d := config.enter_range_m
	for node in get_tree().get_nodes_in_group("vehicles"):
		if not (node is VehicleBody3D):
			continue
		if node.has_method("can_enter") and not node.can_enter():
			continue  # a burning wreck
		var seat := node.get_node_or_null("Seat") as Node3D
		var seat_pos := seat.global_position if seat != null else (node as Node3D).global_position
		var d := seat_pos.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = node
	return best


## Which car the interact button gets in: of a drivable car (`drivable`) and a parked or traffic
## car (`world_car`), each already within its own reach, the one whose centre is nearer. Asking
## for a drivable car first got the player back into the car they had just left whenever it was
## still in reach, though they stood at another one, in another colour (#424).
func car_to_enter(drivable: VehicleBody3D, world_car: Node3D) -> Node3D:
	if drivable == null:
		return world_car
	if world_car == null:
		return drivable
	var d_drivable := Vector2(drivable.global_position.x - global_position.x, drivable.global_position.z - global_position.z).length()
	var d_world := Vector2(world_car.global_position.x - global_position.x, world_car.global_position.z - global_position.z).length()
	return world_car if d_world < d_drivable else drivable


## Closest traffic car body (group "traffic", with a live agent) within enter range, or null.
func nearest_traffic_car() -> Node3D:
	var best: Node3D = null
	var best_d := config.enter_range_m + 1.0  # the body centre sits further in than a seat
	for node in get_tree().get_nodes_in_group("traffic"):
		if not (node is Node3D) or node.get("agent") == null:
			continue
		if Session.is_client() and node.agent.retired and not node.has_meta("parked_key"):
			continue  # a crashed traffic car: the host won't let a guest take it (release_near), so a car they can enter wins
		var d := (node as Node3D).global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = node
	return best


## Crouching (add-hit-locations-and-cover 2.3): the body, its collision and the camera lowered, the
## legs bent, moving at a crouched walk. Behind a car or a low wall most of the body is then
## covered (ShotCover); what rises above it can still be hit.
## `fade_s` 0 stands up at once: a car move or the driver's seat does not step the rig's clips,
## so it also cuts short a stand-up still fading out.
func set_crouching(on: bool, fade_s: float = CROUCH_FADE_S) -> void:
	if crouching == on:
		if not on and fade_s == 0.0 and _rig != null and _rig_has_crouch():
			_rig.stop_clip("full", 0.0)
			_rig.repose()
		return
	crouching = on
	var capsule := _shape.shape as CapsuleShape3D
	if capsule != null:
		if _stand_height == 0.0:
			_shape.shape = capsule.duplicate()  # the scene's shape is shared
			capsule = _shape.shape as CapsuleShape3D
			_stand_height = capsule.height
		capsule.height = _stand_height * (config.crouch_height_share if on else 1.0)
		_shape.position.y = capsule.height * 0.5
	_pivot.position.y = config.camera_height_m * (config.crouch_camera_share if on else 1.0)
	if _rig != null:
		if on:
			_rig.play_clip(CROUCH_IDLE_CLIP, "full", fade_s)
		else:
			_rig.stop_clip("full", fade_s)
		_rig.repose()


## A crouch clip is still on the body (playing, or fading out after standing up).
func _rig_has_crouch() -> bool:
	for slot in ["lower", "upper"]:
		if _rig.clip_playing(slot) in [CROUCH_IDLE_CLIP, CROUCH_WALK_CLIP]:
			return true
	return false


## The level direction out of a car: its left (the driver's side), or, when the car lies on a side
## (its left nearly straight up or down), the way its roof faces.
static func exit_direction(car_basis: Basis) -> Vector3:
	var out := -car_basis.x
	out.y = 0.0
	if out.length() < ROLLED_SIDE_MIN:
		out = car_basis.y
		out.y = 0.0
	return out.normalized() if out.length() > 0.001 else Vector3.LEFT


## A car this far over is not climbed out of through its door: the door move is for an upright car.
static func upright_for_door(car_basis: Basis) -> bool:
	return car_basis.y.y >= DOOR_EXIT_MIN_UP


## Where a shot at `place` (HitLocation: head, torso, legs) lands on this player right now: on
## the body standing or crouched, or in the driver's seat (ShotCover decides what stops it).
func hit_point(place: String) -> Vector3:
	if is_driving() and vehicle != null:
		var seat: Variant = vehicle.get("driver_seat")
		if seat is Vector3 and seat != Vector3.INF:
			var up := {HitLocation.HEAD: 0.72, HitLocation.TORSO: 0.38, HitLocation.LEGS: 0.08}
			var ahead := -0.35 if place == HitLocation.LEGS else 0.0  # the legs reach to the pedals
			return vehicle.to_global((seat as Vector3) + Vector3(0.0, float(up.get(place, 0.38)), ahead))
		return vehicle.global_position + Vector3.UP * 1.0
	var tall := BODY_HEIGHT_M * float(profile.get("height", 1.0)) * (config.crouch_height_share if crouching else 1.0)
	var share := {HitLocation.HEAD: 0.9, HitLocation.TORSO: 0.62, HitLocation.LEGS: 0.28}
	return global_position + Vector3.UP * tall * float(share.get(place, 0.62))


## Gets in: the body is hidden and frozen, the car takes this peer's input.
func enter_vehicle(car: VehicleBody3D) -> void:
	if car.get("driver_peer_id") != null and car.driver_peer_id != 0 and car.driver_peer_id != peer_id:
		return
	set_crouching(false, 0.0)
	vehicle = car
	car.driver_peer_id = peer_id
	_body_mesh.visible = false
	_shape.disabled = true
	velocity = Vector3.ZERO
	clear_hit_feedback()
	clear_police_net()
	refresh_low_health()
	entered_vehicle.emit(car)


## Gets out beside the driver's door if the car is slow enough and there is ground. Returns success.
## `through_door` plays the move out through the door (the interact button); otherwise the player
## is beside the car at once (respawns, scripted switches, tests).
func try_exit_vehicle(through_door: bool = false) -> bool:
	if vehicle == null:
		return false
	if vehicle.has_method("can_exit"):
		if not vehicle.can_exit():
			exit_refused.emit("land_first")  # an aircraft lets them out only landed or hovering low
			return false
	elif vehicle.linear_velocity.length() > config.exit_max_speed_mps:
		return false
	var exit := exit_spot(vehicle)
	if exit.is_empty():
		return false  # a wall or a car hard against both sides: nowhere to stand
	var spot: Vector3 = exit["at"]
	var car := vehicle
	# Out through the door on the side they get out: the passenger's when the driver's is blocked
	# (slid across the seats), so the move plays either way (the Deck, 2026-12-28).
	var door := _car_door(car, -1.0 if bool(exit["driver_side"]) else 1.0) if through_door and upright_for_door(car.global_basis) else null
	if door == null:
		global_position = spot
		_let_go_of_floor()  # last stood on something where this drive began
		exit_vehicle()
		reset_physics_interpolation()  # beside the car at once, not slid out of the seat
		return true
	# Out through the door: released at once (nobody drives it now), then the move plays from the
	# seat to beside the door; the car is held while its door is open.
	exit_vehicle()
	_start_move(CarMoves.GET_OUT, car, door)
	_move_exit_at = spot
	return true


## Gets in through the driver's door (add-car-doors-and-pull-outs 2.2): the door opens, the body
## steps in and sits, the door shuts, and then the player is driving. A car without doors (the bus)
## is entered at once. False when someone else is at the wheel.
func begin_enter(car: VehicleBody3D) -> bool:
	if car.get("driver_peer_id") != null and car.driver_peer_id != 0 and car.driver_peer_id != peer_id:
		return false
	var door := _car_door(car, -1.0)
	if door == null:
		enter_vehicle(car)
		return true
	_start_move(CarMoves.GET_IN, car, door)
	return true


## Getting in or out right now.
func in_car_move() -> bool:
	return car_move != null


## The door on `side` of `car` (-1 the driver's, +1 the passenger's), or null when the car has
## none or this body can't play the move.
func _car_door(car: VehicleBody3D, side: float) -> CarDoor:
	if _rig == null or _rig.skeleton == null or not car.has_method("door"):
		return null
	var seat: Variant = car.get("driver_seat")
	if not (seat is Vector3) or seat == Vector3.INF:
		return null
	return car.call("door", side) as CarDoor


func _start_move(kind: String, car: VehicleBody3D, door: CarDoor) -> void:
	set_crouching(false, 0.0)
	_move_car = car
	_shape.disabled = true  # scripted through the doorway: the body never fights the door or the car
	velocity = Vector3.ZERO
	var hips := _rig.skeleton.get_bone_rest(CharacterMesh.bone_index("hips")).origin.y
	car_move = CarMove.new(kind, self, _rig, car, door.box, car.get("driver_seat"), hips, _body_mesh)
	car_move.event.connect(func(name: String) -> void:
		if name == "open_door":
			door.open()
		elif name == "close_door":
			door.close())
	car_move.step(0.0)


func _step_car_move(delta: float) -> void:
	if not is_instance_valid(_move_car):
		_end_car_move()
		return
	if car_move.step(delta):
		return
	var kind := car_move.kind
	var car := _move_car
	_end_car_move()
	if kind == CarMoves.GET_IN:
		enter_vehicle(car)
	else:
		if _move_exit_at != Vector3.INF:
			global_position = _move_exit_at
			_let_go_of_floor()
		_move_exit_at = Vector3.INF
		_shape.disabled = false
		reset_facing(_body_mesh.rotation.y)  # walk off the way the move left the body facing


## Calls off a move in or out of a car at once (a respawn, an arrest, a teleport): the body is
## on foot where it stands, solid again, and the door shuts. Nothing when no move is playing.
func abort_car_move() -> void:
	if car_move == null:
		return
	var car := _move_car
	_end_car_move()
	_move_exit_at = Vector3.INF
	_shape.disabled = false
	_body_mesh.visible = true
	if is_instance_valid(car) and car.has_method("door"):
		for side: float in [-1.0, 1.0]:
			var door := car.call("door", side) as CarDoor
			if door != null:
				door.close()


func _end_car_move() -> void:
	car_move = null
	_move_car = null
	if _rig != null:
		_rig.override_weight = 0.0
		_rig.repose()
	if _body_mesh != null:
		_body_mesh.rotation = Vector3(0.0, _body_mesh.rotation.y, 0.0)


## Releases the vehicle and restores on-foot controls at the player's current position.
## The caller must place the player at a safe exit or respawn point first.
func exit_vehicle() -> void:
	if vehicle == null:
		return
	var car := vehicle
	vehicle = null
	car.driver_peer_id = 0
	_body_mesh.visible = true
	_shape.disabled = false
	velocity = Vector3.ZERO
	reset_facing(car.global_rotation.y - global_rotation.y)
	refresh_low_health()
	exited_vehicle.emit(car)


## Ground position to get out at beside `car`, or INF when there is none (exit_spot).
func exit_position(car: Node3D) -> Vector3:
	return exit_spot(car).get("at", Vector3.INF)


## Where to get out of `car`: {"at": ground position, "driver_side": bool}, or empty when both
## sides are shut. The driver's side (left, -X in the car's frame) first, the passenger's after.
## The side is taken level: on a car lying on its side the car's left points up or down, which put
## the spot under the car and dropped the player through it, so then the roof's side is used.
## A side counts only with no wall between the seat and the spot and room to stand there: parked
## hard against a building, the spot beside the door was inside it, and the player got out
## through the wall (#360).
func exit_spot(car: Node3D) -> Dictionary:
	var out := exit_direction(car.global_basis)
	for dir: Vector3 in [out, -out]:
		var at := _exit_at(car, dir)
		if at != Vector3.INF:
			return {"at": at, "driver_side": dir == out}
	return {}


## The ground `exit_side_offset_m` out from `car` along level `dir`, or INF when a wall stands
## between, there is no ground, or the body doesn't fit there.
func _exit_at(car: Node3D, dir: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = [car.get_rid(), get_rid()]
	var lift := Vector3.UP * config.exit_clear_height_m
	var side := car.global_position + dir * config.exit_side_offset_m
	var across := PhysicsRayQueryParameters3D.create(car.global_position + lift, side + lift, collision_mask)
	across.exclude = exclude
	if not space.intersect_ray(across).is_empty():
		return Vector3.INF
	var query := PhysicsRayQueryParameters3D.create(side + Vector3.UP * config.exit_probe_up_m, side - Vector3.UP * config.exit_probe_down_m)
	query.exclude = exclude
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return Vector3.INF
	var at: Vector3 = hit["position"] + Vector3.UP * 0.05
	if _shape != null and _shape.shape != null:
		var room := PhysicsShapeQueryParameters3D.new()
		room.shape = _shape.shape
		room.transform = Transform3D(Basis(), at + Vector3.UP * config.exit_room_lift_m + _shape.position)
		room.collision_mask = collision_mask
		room.exclude = exclude
		if not space.intersect_shape(room, 1).is_empty():
			return Vector3.INF
	return at
