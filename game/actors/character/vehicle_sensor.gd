class_name VehicleSensor
extends Area3D
## A vehicle closing on someone on foot (add-car-strikes-on-foot): the pedestrians' strike
## sensor, for officers and gang members. A capsule a little larger than the body, watching the
## world layer, that reports a vehicle whose closing speed is above `min_speed`; the manager
## decides what the strike does (thrown, tagged out, or a stagger for a slow nudge). A vehicle
## that touches it too slowly is watched while it stays inside, so one that then speeds up
## still strikes; each contact strikes once.

signal struck(vehicle: Node3D, velocity: Vector3, closing: float)

const MARGIN_M := 0.15

var min_speed: float = 1.0  # m/s closing speed that counts at all; slower is a touch
var ignore: Callable = Callable()  # (vehicle) -> bool: vehicles that never strike this person
var _inside: Array[Node3D] = []  # vehicles touching it that have not struck yet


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
	body_exited.connect(func(other: Node3D) -> void: _inside.erase(other))


func _on_body_entered(other: Node3D) -> void:
	if not monitoring:
		return
	if ignore.is_valid() and bool(ignore.call(other)):
		return
	if PedestrianBody.vehicle_velocity(other) == Vector3.INF:
		return
	if not _try_strike(other) and not _inside.has(other):
		_inside.append(other)


func _physics_process(_delta: float) -> void:
	if _inside.is_empty():
		return
	for other in _inside.duplicate():
		if not is_instance_valid(other) or not monitoring:
			_inside.erase(other)
		elif _try_strike(other):
			_inside.erase(other)


## Strikes when `other` closes fast enough; true when it did.
func _try_strike(other: Node3D) -> bool:
	var v := PedestrianBody.vehicle_velocity(other)
	if v == Vector3.INF:
		return false
	var closing := closing_speed(global_position, other.global_position, v)
	if closing <= min_speed:
		return false
	struck.emit(other, v, closing)
	return true


## How fast a vehicle at `from` moving at `v` closes on someone at `at` (m/s, along the line
## between them; its full speed when they overlap).
static func closing_speed(at: Vector3, from: Vector3, v: Vector3) -> float:
	var to_me := at - from
	to_me.y = 0.0
	return v.dot(to_me.normalized()) if to_me.length() > 0.01 else v.length()


## Where a slow car's nudge pushes someone from, so they step out of its path to whichever side
## of it they are on (a stagger moves them away from this point). Pushing them along the car's
## heading kept them in front of it: on the Deck a car pushed two people down a whole street.
static func aside_from(at: Vector3, vehicle: Node3D, velocity: Vector3) -> Vector3:
	var heading := Vector3(velocity.x, 0.0, velocity.z)
	var car_at := vehicle.global_position if vehicle != null and is_instance_valid(vehicle) and vehicle.is_inside_tree() else at - heading
	var rel := Vector3(at.x - car_at.x, 0.0, at.z - car_at.z)
	if heading.length() < 0.01:
		return at - (rel.normalized() if rel.length() > 0.01 else Vector3.FORWARD)
	heading = heading.normalized()
	var side := Vector3(-heading.z, 0.0, heading.x)
	if rel.dot(side) < 0.0:
		side = -side
	return at - side


## Watching or not, without fighting the physics step.
func watch(on: bool) -> void:
	set_deferred("monitoring", on)
	if not on:
		_inside.clear()
