class_name HoldoutRange
extends Node3D
## A firing range built in code for a scripted police firefight (`--holdout`): a raised dock
## at the closed end of a walled corridor. Officers can only come up the corridor, cannot
## climb the dock (it is higher than the step they jump) and cannot reach the player on it to
## arrest them, but have a clear shot. The player stands back from the edge and returns fire
## at the nearest officer on a timer, so a benchmark measures a firefight with nobody playing.

const DOCK_HEIGHT_M := 1.3  # above officer_jump_step_max_m (1.0)
const DOCK_HALF_WIDTH_M := 3.0
const DOCK_HALF_DEPTH_M := 4.0
const STAND_BACK_M := 3.0  # from the dock's front edge: out of arrest reach
const CORRIDOR_M := 24.0
const WALL_HEIGHT_M := 4.0
const WALL_THICK_M := 0.4
const FIRE_EVERY_S := 0.6
## Aim this far above an officer's feet. Chest height (1.1) is hidden by the dock's edge when
## the officer stands against the dock; this clears it.
const AIM_HEIGHT_M := 1.5
const EYE_HEIGHT_M := 1.6

var player: Player
var shooter: Shooter
var police: PoliceManager
var shots_fired: int = 0
var _next_shot_s: float = 0.0


## Builds the range with the dock's centre at ground point `at`, the corridor opening toward
## `yaw` (the way the player will face). Returns where the player stands.
func build(at: Vector3, yaw: float) -> Vector3:
	global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.62, 0.62, 0.6)
	_box("Dock", Vector3(0.0, DOCK_HEIGHT_M * 0.5, 0.0), Vector3(DOCK_HALF_WIDTH_M * 2.0, DOCK_HEIGHT_M, DOCK_HALF_DEPTH_M * 2.0), concrete)
	var length := DOCK_HALF_DEPTH_M * 2.0 + CORRIDOR_M
	var mid_z := DOCK_HALF_DEPTH_M - length * 0.5
	for side: float in [-1.0, 1.0]:
		var x := side * (DOCK_HALF_WIDTH_M + WALL_THICK_M * 0.5)
		_box("Wall%s" % ("W" if side < 0.0 else "E"), Vector3(x, WALL_HEIGHT_M * 0.5, mid_z), Vector3(WALL_THICK_M, WALL_HEIGHT_M, length), concrete)
	_box("WallBack", Vector3(0.0, WALL_HEIGHT_M * 0.5, DOCK_HALF_DEPTH_M + WALL_THICK_M * 0.5), Vector3(DOCK_HALF_WIDTH_M * 2.0 + WALL_THICK_M * 2.0, WALL_HEIGHT_M, WALL_THICK_M), concrete)
	return to_global(Vector3(0.0, DOCK_HEIGHT_M, -DOCK_HALF_DEPTH_M + STAND_BACK_M))


func _box(label: String, centre: Vector3, size: Vector3, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = centre
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mesh.mesh = m
	mesh.material_override = material
	body.add_child(mesh)
	add_child(body)


## The officer in the fight nearest to `from`, or null.
func nearest_officer(from: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	if police == null:
		return null
	for o in police.officers:
		if not is_instance_valid(o) or not police.in_fight(o):
			continue
		var d := o.global_position.distance_to(from)
		if d < best_d:
			best_d = d
			best = o
	return best


## The yaw and pitch that point an aim at `from` toward `to` (bodies and cameras face -Z).
static func aim_angles(from: Vector3, to: Vector3) -> Vector2:
	var d := to - from
	return Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))


func _physics_process(delta: float) -> void:
	if player == null or shooter == null or player.is_driving() or player.stuck_s > 0.0:
		return  # a netted player cannot shoot
	_next_shot_s -= delta
	var target := nearest_officer(player.global_position)
	if target == null:
		return
	var aim := aim_angles(player.aim_transform().origin, target.global_position + Vector3.UP * AIM_HEIGHT_M)
	player.aiming = true
	shooter.hold_aim = true
	player.aim_at(aim.x, aim.y)
	if _next_shot_s <= 0.0 and shooter.pull_trigger():
		_next_shot_s = FIRE_EVERY_S
		shots_fired += 1
