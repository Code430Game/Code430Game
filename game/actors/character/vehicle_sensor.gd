class_name VehicleSensor
extends Area3D
## A vehicle closing on someone on foot (add-car-strikes-on-foot): the pedestrians' strike
## sensor, for officers and gang members. A capsule a little larger than the body, watching the
## world layer, that reports a vehicle whose closing speed is above `min_speed`; the manager
## decides what the strike does (thrown, tagged out, or a stagger for a slow nudge).

signal struck(vehicle: Node3D, velocity: Vector3)

const MARGIN_M := 0.15

var min_speed: float = 1.0  # m/s closing speed that counts at all; slower is a touch
var ignore: Callable = Callable()  # (vehicle) -> bool: vehicles that never strike this person


func _init(radius: float = 0.32, height: float = 1.8) -> void:
	name = "VehicleSensor"
	collision_layer = 0
	collision_mask = 1  # the world layer, where vehicles are
	monitorable = false
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius + MARGIN_M
	capsule.height = maxf(height, radius * 2.0) + MARGIN_M * 2.0
	shape.shape = capsule
	shape.position = Vector3.UP * maxf(height, radius * 2.0) * 0.5
	add_child(shape)
	body_entered.connect(_on_body_entered)


func _on_body_entered(other: Node3D) -> void:
	if not monitoring:
		return
	if ignore.is_valid() and bool(ignore.call(other)):
		return
	var v := PedestrianBody.vehicle_velocity(other)
	if v == Vector3.INF:
		return
	if closing_speed(global_position, other.global_position, v) > min_speed:
		struck.emit(other, v)


## How fast a vehicle at `from` moving at `v` closes on someone at `at` (m/s, along the line
## between them; its full speed when they overlap).
static func closing_speed(at: Vector3, from: Vector3, v: Vector3) -> float:
	var to_me := at - from
	to_me.y = 0.0
	return v.dot(to_me.normalized()) if to_me.length() > 0.01 else v.length()


## Watching or not, without fighting the physics step.
func watch(on: bool) -> void:
	set_deferred("monitoring", on)
