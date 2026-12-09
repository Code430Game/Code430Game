class_name FactionBody
extends AnimatableBody3D
## The capsule that lets weapons reach a gang member (add-hostile-gang), the officer body's
## twin: it rides on the member, sits on its own `factions` physics layer with an empty mask
## (nothing is pushed by it; players and cars pass through), and points back at the member so
## `Shooter.hit()` and an officer's shot can hand the hit to the FactionManager.

const LAYER := 16  # physics layer 5, "factions"

var sensor: VehicleSensor
var member: GangMember


func _init(radius: float = 0.32, height: float = 1.8) -> void:
	name = "FactionBody"
	sync_to_physics = false
	collision_layer = LAYER
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(height, radius * 2.0)
	shape.shape = capsule
	shape.position = Vector3.UP * capsule.height * 0.5
	add_child(shape)
	# Cars strike people on foot (add-car-strikes-on-foot): the manager connects `struck`.
	sensor = VehicleSensor.new(radius, height)
	add_child(sensor)


## Takes the body out of the way (a downed or tagged-out member can't be hit again). A guest's
## replica keeps its car sensor (`keep_sensor`), so a guest's own car strike reaches the host.
func disable(keep_sensor: bool = false) -> void:
	collision_layer = 0
	if sensor != null:
		sensor.watch(keep_sensor)


func enable() -> void:
	collision_layer = LAYER
	if sensor != null:
		sensor.watch(true)
