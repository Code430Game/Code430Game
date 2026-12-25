class_name PlayerConfig
extends Resource
## Tunables for the on-foot player. Edit player_config.tres, not code.

@export_group("Movement")
@export var walk_speed_mps: float = 2.5
@export var run_speed_mps: float = 6.0
## Pushing the left stick past this share of its travel runs without holding sprint (update-stick-run).
@export_range(0.5, 1.0) var run_stick_tilt: float = 0.9
## Crouching (add-hit-locations-and-cover 2.3): the body's height and the camera's, as shares of
## standing; how far the hips drop; the speed, as a share of walking.
@export var crouch_height_share: float = 0.62
@export var crouch_camera_share: float = 0.7
@export var crouch_speed_share: float = 0.6
@export var acceleration_mps2: float = 24.0
@export var deceleration_mps2: float = 30.0
@export var jump_height_m: float = 1.2
@export var turn_speed_rad_s: float = 10.0
@export var floor_max_angle_deg: float = 50.0
@export var wade_speed_factor: float = 0.45
## Tallest curb or stair the player walks straight up without jumping.
@export var step_height_m: float = 0.35

@export_group("Camera")
@export var camera_distance_m: float = 3.5
@export var camera_height_m: float = 1.5
@export var camera_orbit_speed_rad_s: float = 2.8
@export var camera_pitch_min_deg: float = -35.0
@export var camera_pitch_max_deg: float = 60.0
@export var camera_default_pitch_deg: float = 12.0
@export var mouse_look_rad_per_px: float = 0.0025

@export_group("Aim Pose")
## Pitch limits leave room for convergence between the shoulder and the camera ray.
@export var aim_pose_pitch_min_deg: float = -70.0
@export var aim_pose_pitch_max_deg: float = 70.0
@export_range(0.0, 90.0, 1.0) var aim_pose_yaw_deg: float = 55.0
@export_range(0.0, 1.0, 0.01) var aim_head_turn_share: float = 0.25

@export_group("Hit Feedback")
## Maximum rendered camera deflection. Zero disables the kick.
@export_range(0.0, 15.0, 0.1) var hit_kick_deg: float = 2.0
@export_range(0.0, 1.0, 0.01) var hit_kick_recover_s: float = 0.18
@export_range(0.0, 1.0, 0.01) var low_health_fraction: float = 0.3
@export_range(0.0, 1.0, 0.01) var low_health_speed_factor: float = 0.85

@export_group("Vehicles")
@export var enter_range_m: float = 2.5
@export var exit_max_speed_mps: float = 5.0
@export var exit_side_offset_m: float = 1.6
@export var exit_probe_up_m: float = 1.0
@export var exit_probe_down_m: float = 4.0
## The line from the seat out to an exit spot runs this far over the car's origin: a wall on it
## means that side is shut (#360).
@export var exit_clear_height_m: float = 0.5
## The standing body is tried at an exit spot lifted this far off the ground.
@export var exit_room_lift_m: float = 0.1


## Upward velocity that reaches jump_height_m under the given gravity.
func jump_velocity(gravity: float) -> float:
	return sqrt(2.0 * gravity * jump_height_m)
