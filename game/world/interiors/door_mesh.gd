class_name InteriorDoorMesh
extends RefCounted
## Visual door shared by the street and room. The walls provide collision.

const CONFIG := preload("res://world/interiors/interiors_config.json")


## Returns the height scale needed to keep the frame clear of the fascia.
static func height_scale_below(fascia_bottom_m: float) -> float:
	var cfg: Dictionary = CONFIG.data["door"]
	var framed_height := float(cfg["leaf_size_m"][1]) + float(cfg["frame_width_m"])
	return minf(1.0, (fascia_bottom_m - float(cfg["sign_gap_m"])) / framed_height)


## Builds a framed door with its foot just off the wall and local Z facing the viewer.
static func build(wall_foot: Vector3, outward: Vector3, height_scale: float) -> Node3D:
	var cfg: Dictionary = CONFIG.data["door"]
	var leaf := _vector(cfg["leaf_size_m"])
	var handle := _vector(cfg["handle_size_m"])
	var trim := float(cfg["frame_width_m"])
	var frame_depth := float(cfg["frame_depth_m"])
	var distance := float(cfg["visibility_range_m"])
	var door := Node3D.new()
	door.transform = Transform3D(Basis(Vector3.UP.cross(outward), Vector3.UP * height_scale, outward),
		wall_foot + outward * float(cfg["wall_gap_m"]))
	_add_box(door, "Leaf", Vector3(0.0, leaf.y * 0.5, leaf.z * 0.5), leaf,
		_material(cfg["leaf_color"]), distance)

	var frame_material := _material(cfg["frame_color"])
	var jamb_x := (leaf.x + trim) * 0.5
	var jamb := Vector3(trim, leaf.y, frame_depth)
	_add_box(door, "LeftJamb", Vector3(-jamb_x, leaf.y * 0.5, frame_depth * 0.5),
		jamb, frame_material, distance)
	_add_box(door, "RightJamb", Vector3(jamb_x, leaf.y * 0.5, frame_depth * 0.5),
		jamb, frame_material, distance)
	_add_box(door, "Lintel", Vector3(0.0, leaf.y + trim * 0.5, frame_depth * 0.5),
		Vector3(leaf.x + 2.0 * trim, trim, frame_depth), frame_material, distance)
	_add_box(door, "Handle", Vector3(leaf.x * 0.5 - float(cfg["handle_inset_m"]),
		float(cfg["handle_height_m"]), leaf.z + handle.z * 0.5), handle,
		_material(cfg["handle_color"]), distance)
	return door


static func _add_box(door: Node3D, label: String, center: Vector3, size: Vector3,
		material: StandardMaterial3D, distance: float) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = center
	instance.visibility_range_end = distance
	door.add_child(instance)


static func _material(hex: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(hex)
	return material


static func _vector(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))
