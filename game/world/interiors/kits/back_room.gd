class_name BackRoom
extends Node3D
## A closed room made from solid boxes. Furnishings are the near detail and the shell is the far LOD.

const KIT_ID := "back_room"
const CONFIG := preload("res://world/interiors/interiors_config.json")

## Interior bounds and interaction points in room-local metres, with the floor at Y = 0.
var bounds: AABB
var spawn_point: Vector3
var exit_position: Vector3
## The normal of the exit door's visible face, pointing into the room.
var exit_facing: Vector3 = Vector3.FORWARD
var _light: OmniLight3D
var _light_cfg: Dictionary


## Builds a back room ready to add to the world.
static func build(door_height_scale: float = 1.0, kit_visual: FacadeTiler.DoorAssembly = null) -> BackRoom:
	var cfg: Dictionary = CONFIG.data["room"]
	var room := BackRoom.new()
	room.name = "BackRoom"
	var size := _vector(cfg["size_m"])
	var half := size * 0.5
	var thickness := float(cfg["shell_thickness_m"])
	var half_thickness := thickness * 0.5
	room.bounds = AABB(Vector3(-half.x, 0.0, -half.z), size)

	var materials: Dictionary[String, StandardMaterial3D] = {}
	for key: String in cfg["materials"]:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(str(cfg["materials"][key]))
		materials[key] = material
	# The shell collides as solid slabs but is drawn as six faces seen from inside only, so a
	# camera that ends up behind a wall looks through it into the room.
	var slab := Vector3(size.x, thickness, size.z)
	room._box("Floor", Vector3.DOWN * half_thickness, slab, null)
	room._box("Ceiling", Vector3.UP * (size.y + half_thickness), slab, null)
	room._face("FloorFace", Vector3.ZERO, Vector3.UP, Vector2(size.x, size.z), materials["floor"])
	room._face("CeilingFace", Vector3.UP * size.y, Vector3.DOWN, Vector2(size.x, size.z), materials["ceiling"])
	for side: float in [-1.0, 1.0]:
		var side_center := Vector3(side * (half.x + half_thickness), half.y, 0.0)
		var end_center := Vector3(0.0, half.y, side * (half.z + half_thickness))
		room._box("WestWall" if side < 0.0 else "EastWall", side_center,
			Vector3(thickness, size.y, size.z), null)
		room._box("NorthWall" if side < 0.0 else "SouthWall", end_center,
			Vector3(size.x + 2.0 * thickness, size.y, thickness), null)
		room._face("WestFace" if side < 0.0 else "EastFace", Vector3(side * half.x, half.y, 0.0),
			Vector3.LEFT * side, Vector2(size.z, size.y), materials["wall"])
		room._face("NorthFace" if side < 0.0 else "SouthFace", Vector3(0.0, half.y, side * half.z),
			Vector3.FORWARD * side, Vector2(size.x, size.y), materials["wall"])

	var detail_range := float(cfg["detail_range_m"])
	for prop: Dictionary in cfg["furnishings"]:
		room._box(str(prop["name"]), _vector(prop["center_m"]), _vector(prop["size_m"]),
			materials[str(prop["material"])], detail_range)
	var exit_foot := Vector3.BACK * half.z
	var exit_door := kit_visual.place_inside(exit_foot, room.exit_facing, size.y) if kit_visual != null \
		else InteriorDoorMesh.build(exit_foot, room.exit_facing, door_height_scale)
	exit_door.name = "ExitDoor"
	room.add_child(exit_door)
	room.exit_position = exit_door.position
	room.spawn_point = room.exit_position + room.exit_facing * float(cfg["spawn_offset_m"])
	room._add_lighting(cfg["light"], size.y, detail_range)
	room._add_blind(float(cfg["blind_margin_m"]))
	return room


## A black box around the room, seen from inside it: the aim camera can slip through a wall,
## and from there it would look up at the underside of the district.
func _add_blind(margin: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.BLACK
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mesh := BoxMesh.new()
	mesh.size = bounds.size + Vector3.ONE * margin * 2.0
	mesh.flip_faces = true
	mesh.material = material
	var blind := MeshInstance3D.new()
	blind.name = "Blind"
	blind.mesh = mesh
	blind.position = bounds.get_center()
	blind.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(blind)


func _add_lighting(cfg: Dictionary, ceiling_y: float, detail_range: float) -> void:
	var strip := _vector(cfg["strip_size_m"])
	var color := Color(str(cfg["color"]))
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = float(cfg["strip_emission"])
	_box("CeilingStrip", Vector3.UP * (ceiling_y - strip.y * 0.5), strip, material, detail_range)
	var light := OmniLight3D.new()
	light.name = "CeilingLight"
	light.position.y = ceiling_y - strip.y - float(cfg["offset_below_strip_m"])
	light.light_color = color
	add_child(light)
	_light = light
	_light_cfg = cfg
	_on_preset_applied(Settings.current_preset_name, {})
	# A preset picked from the pause menu while inside reaches the light without a rebuild.
	# Connected to this node's method, so the connection goes when the room is freed.
	Settings.preset_applied.connect(_on_preset_applied)


func _on_preset_applied(preset_name: String, _preset: Dictionary) -> void:
	var preset: Dictionary = _light_cfg.get(preset_name, _light_cfg["deck"])
	_light.light_energy = float(preset["energy"])
	_light.omni_range = float(preset["range_m"])
	_light.shadow_enabled = bool(preset["shadows"])


func _box(label: String, center: Vector3, size: Vector3, material: StandardMaterial3D, detail_range: float = 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = label
	body.position = center
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)

	if material != null:
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = material
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.visibility_range_end = detail_range
		body.add_child(instance)
	add_child(body)


## One face of the shell, drawn on the side its normal points to and unseen from behind.
func _face(label: String, center: Vector3, normal: Vector3, size: Vector2, material: StandardMaterial3D) -> void:
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = center
	# A quad faces +Z; turn that to the normal. Floors and ceilings need a different up.
	var up := Vector3.BACK if is_equal_approx(absf(normal.y), 1.0) else Vector3.UP
	instance.basis = Basis.looking_at(-normal, up)
	add_child(instance)


static func _vector(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))
