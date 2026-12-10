class_name CarDoor
extends Node3D
## One front door of a drivable car (add-car-doors-and-pull-outs 1.1): sits at the hinge (its
## mesh's origin, from CarDoors) and swings about Y, the rear edge outward, over `open_s`.
## While open it has a solid slab on the car (`shape`, a direct child of the car, since a body's
## shapes must be), so it stops people as the body does; shut, the slab is off and the body's
## own hull covers it. The car steps it (`step`) each physics frame.

const CONFIG := preload("res://actors/vehicles/car_doors.json")

var side: float = -1.0  # -1 the driver's (left, -X), +1 the passenger's
var amount: float = 0.0  # 0 shut .. 1 fully open
var target: float = 0.0
var box: Dictionary = {}  # CarDoors.door_box for this side
var mesh: MeshInstance3D
var shape: CollisionShape3D


func setup(door_mesh: ArrayMesh, door_box: Dictionary, which: float) -> void:
	side = which
	box = door_box
	name = "DoorL" if side < 0.0 else "DoorR"
	position = door_box["hinge"]
	mesh = MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = door_mesh
	add_child(mesh)
	shape = CollisionShape3D.new()
	shape.name = "DoorShapeL" if side < 0.0 else "DoorShapeR"
	var slab := BoxShape3D.new()
	var t := float(CONFIG.data.get("thickness_m", 0.08))
	slab.size = Vector3(t, float(box["y1"]) - float(box["y0"]), maxf(float(box["z1"]), float(box["z_top"])) - float(box["z0"]))
	shape.shape = slab
	shape.disabled = true


func open() -> void:
	target = 1.0


func close() -> void:
	target = 0.0


func is_open() -> bool:
	return amount > 0.05


## Fully open or fully shut: nothing left to swing.
func settled() -> bool:
	return is_equal_approx(amount, target)


## Swings toward the target; the slab follows the door while it is open.
func step(delta: float) -> void:
	var rate := 1.0 / maxf(float(CONFIG.data.get("open_s", 0.35)), 0.01)
	amount = move_toward(amount, target, rate * delta)
	rotation.y = side * deg_to_rad(float(CONFIG.data.get("max_deg", 65.0))) * ease(amount, -1.6)
	if shape != null:
		shape.disabled = not is_open()
		if is_open():
			# The slab sits just inside the door's skin, along its length, swung with it.
			var t := (shape.shape as BoxShape3D).size
			var local := Vector3(-side * t.x * 0.5, (float(box["y0"]) + float(box["y1"])) * 0.5, t.z * 0.5)
			shape.transform = Transform3D(Basis(Vector3.UP, rotation.y), position + Basis(Vector3.UP, rotation.y) * local)
