class_name KitPieces
extends RefCounted
## Downtown City facade meshes and their measured dimensions in metres.
## The manifest is shared. Each imported mesh is loaded on demand and cached, and its
## surfaces use the same material resources as other pieces with those kit materials.

const DIRECTORY := "res://assets/buildings/kit/"
const MANIFEST: JSON = preload("res://assets/buildings/kit/pieces.json")
const WINDOW_SHADER: Shader = preload("res://world/buildings/kit_window.gdshader")
const GLASS_SOURCES: Array[String] = ["MI_Glass", "MI_FakeInterior"]
const TRIM_SOURCE := "MI_Trim_Green"
const TRIM_MATERIAL := "KitTrim"
const DOOR_SOURCE := "MI_Trim_MetalConcrete"
const DOOR_MATERIAL := "KitDoorPaint"
const HOUSE_SUFFIX := "_House"
const HOUSE_DOOR_MATERIAL := "KitHouseDoorPaint"
const HOUSE_WINDOW_MATERIAL := "KitHouseWindowTrim"
const HOUSE_POST := "HousePost"
const HOUSE_RAIL := "HouseRail"
const HOUSE_SHUTTER := "HouseShutter"
const HOUSE_CHIMNEY := "HouseChimney"
const HOUSE_BOXES := [HOUSE_POST, HOUSE_RAIL, HOUSE_SHUTTER, HOUSE_CHIMNEY]


## Cached mesh and its width, height and depth (X, Y, Z).
class Piece:
	extends RefCounted
	var name: String
	var mesh: Mesh
	var dims: Vector3
	var bounds: AABB
	var glass_faces: Array
	var has_glass: bool
	var trim_surface: int = -1


static var _pieces: Dictionary[String, Piece] = {}
static var _materials: Dictionary[String, Material] = {}
static var _lock := Mutex.new()
static var _glass: ShaderMaterial
static var _trim_colours: Dictionary[Material, Dictionary] = {}


## Source kit catalog names in manifest order, optionally filtered by role and family.
static func names(role: String = "", family: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	var entries: Dictionary = MANIFEST.data
	for piece_name: String in entries:
		var entry: Dictionary = entries[piece_name]
		# The catalog showcases the source panels; the tiler addresses derived openings by name.
		if entry.has("mount_width_m"):
			continue
		if (role.is_empty() or entry["role"] == role) and (family.is_empty() or entry["family"] == family):
			out.append(piece_name)
	return out


## The named piece, or null when it is absent or its mesh could not be loaded.
static func get_piece(piece_name: String) -> Piece:
	_lock.lock()
	var piece := _get_piece(piece_name)
	_lock.unlock()
	return piece


static func _get_piece(piece_name: String) -> Piece:
	if _pieces.has(piece_name):
		return _pieces[piece_name]
	if piece_name in HOUSE_BOXES:
		var generated := _house_box(piece_name)
		_pieces[piece_name] = generated
		return generated
	var entries: Dictionary = MANIFEST.data
	var source_name := piece_name.trim_suffix(HOUSE_SUFFIX)
	if not entries.has(source_name) or (source_name != piece_name and role_of(piece_name).is_empty()):
		return null
	_pieces[piece_name] = null
	var mesh := _load_mesh(source_name)
	if mesh == null:
		push_warning("KitPieces: missing mesh for %s" % piece_name)
		return null

	var entry: Dictionary = entries[source_name]
	var piece := Piece.new()
	piece.name = piece_name
	piece.dims = Vector3(entry.get("mount_width_m", entry["width_m"]),
		entry.get("mount_height_m", entry["height_m"]), entry["depth_m"])
	piece.mesh = _prepare_mesh(mesh, piece, entry, source_name != piece_name)
	if piece.mesh == null:
		return null
	piece.bounds = piece.mesh.get_aabb()

	_pieces[piece_name] = piece
	return piece


## The one opaque glass material shared by every piece in the kit.
static func glass_material() -> ShaderMaterial:
	_lock.lock()
	var material := _glass_material()
	_lock.unlock()
	return material


## Cached trim colour for standalone pieces that do not use MultiMesh colours.
static func trim_material(piece: Piece, colour: Color) -> StandardMaterial3D:
	_lock.lock()
	var original := piece.mesh.surface_get_material(piece.trim_surface)
	var colours: Dictionary = _trim_colours.get_or_add(original, {})
	if not colours.has(colour):
		var material := original.duplicate() as StandardMaterial3D
		material.vertex_color_use_as_albedo = false
		material.albedo_color = colour
		colours[colour] = material
	var result: StandardMaterial3D = colours[colour]
	_lock.unlock()
	return result


static func _glass_material() -> ShaderMaterial:
	if _glass == null:
		_glass = ShaderMaterial.new()
		_glass.resource_name = "KitWindow"
		_glass.shader = WINDOW_SHADER
		FacadeWindows.configure(_glass)
	return _glass


static func _prepare_mesh(source: Mesh, piece: Piece, entry: Dictionary, house_variant: bool) -> ArrayMesh:
	var house_door: bool = house_variant and entry["role"] == "door"
	var result := ArrayMesh.new()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for surface: int in range(source.get_surface_count()):
		var material := source.surface_get_material(surface)
		if material == null:
			push_warning("KitPieces: missing material on %s surface %d" % [piece.name, surface])
			return null
		var name := material.resource_name
		if not house_door and name in GLASS_SOURCES:
			piece.has_glass = true
			var arrays := source.surface_get_arrays(surface)
			var first := vertices.size()
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			vertices.append_array(points)
			normals.append_array(arrays[Mesh.ARRAY_NORMAL])
			if faces.is_empty():
				for i: int in range(points.size()):
					indices.append(first + i)
			else:
				for i: int in faces:
					indices.append(first + i)
			continue
		var door: bool = name == DOOR_SOURCE and entry["role"] == "door"
		var house_frame: bool = house_variant and entry["role"] == "window" and (
			name == "MI_Trim_Dark" or (entry["family"] == "brick" and name == "MI_Trim"))
		var plain := house_door or house_frame
		var tinted: bool = name == TRIM_SOURCE or door or plain
		var material_key := HOUSE_DOOR_MATERIAL if house_door else (
			HOUSE_WINDOW_MATERIAL if house_frame else (DOOR_MATERIAL if door else name))
		if not _materials.has(material_key):
			if tinted:
				# A neutral base lets the residential door and frame paint set the whole colour.
				var trim := StandardMaterial3D.new() if plain else material.duplicate() as StandardMaterial3D
				trim.resource_name = material_key if plain or door else TRIM_MATERIAL
				trim.albedo_color = Color.WHITE
				trim.vertex_color_use_as_albedo = true
				trim.vertex_color_is_srgb = true
				material = trim
			_materials[material_key] = material
		var index := result.get_surface_count()
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface),
			source.surface_get_arrays(surface), [], {}, source.surface_get_format(surface))
		result.surface_set_material(index, _materials[material_key])
		if tinted:
			piece.trim_surface = index
	if piece.has_glass:
		# The kit's glass UVs point into texture atlases. Use pane-local coordinates for
		# procedural blinds and curtains and draw the glass and its backing in one surface.
		var low := Vector2(INF, INF)
		var high := -low
		for vertex: Vector3 in vertices:
			var p := Vector2(vertex.x, vertex.y)
			low = low.min(p)
			high = high.max(p)
		var size := high - low
		var uvs := PackedVector2Array()
		uvs.resize(vertices.size())
		for i: int in range(vertices.size()):
			var v := vertices[i]
			uvs[i] = Vector2(inverse_lerp(low.x, high.x, v.x) if size.x > 0.0 else 0.5,
				inverse_lerp(low.y, high.y, v.y) if size.y > 0.0 else 0.5)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = indices
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		var index := result.get_surface_count()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(index, _glass_material())
		if entry.has("mount_width_m"):
			piece.glass_faces = arrays
	return result


## All available variants for a role and family, in manifest order.
static func variants(role: String, family: String) -> Array[Piece]:
	var out: Array[Piece] = []
	for piece_name: String in names(role, family):
		var piece := get_piece(piece_name)
		if piece != null:
			out.append(piece)
	return out


static func _load_mesh(piece_name: String) -> Mesh:
	var path := DIRECTORY + piece_name + ".glb"
	var scene := load(path) as PackedScene if ResourceLoader.exists(path) else null
	if scene == null:
		return null
	var root := scene.instantiate()
	var instance := root as MeshInstance3D
	if instance == null and root.get_child_count() == 1:
		instance = root.get_child(0) as MeshInstance3D
	var mesh := instance.mesh if instance != null else null
	root.free()
	return mesh


## Whether a cached batch name refers to an imported or generated piece.
static func has_piece(piece_name: String) -> bool:
	return not role_of(piece_name).is_empty() or piece_name in HOUSE_BOXES


## Source role of an imported part or its painted residential variant.
static func role_of(piece_name: String) -> String:
	var name := piece_name.trim_suffix(HOUSE_SUFFIX)
	var entry: Dictionary = MANIFEST.data.get(name, {})
	var role: String = entry.get("role", "")
	return role if name == piece_name or role == "door" or (role == "window" and entry.has("mount_width_m")) else ""


## Whether a generated detail is only uploaded on High.
static func high_only(piece_name: String) -> bool:
	return piece_name in [HOUSE_RAIL, HOUSE_SHUTTER]


static func _house_box(piece_name: String) -> Piece:
	var piece := Piece.new()
	piece.name = piece_name
	piece.dims = Vector3.ONE
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	if piece_name == HOUSE_CHIMNEY:
		var brick := ORMMaterial3D.new()
		brick.albedo_texture = load(DIRECTORY + "textures/T_RedBrick_BaseColor.png")
		brick.orm_texture = load(DIRECTORY + "textures/T_RedBrick_ORM.png")
		brick.normal_enabled = true
		brick.normal_texture = load(DIRECTORY + "textures/T_RedBrick_Normal.png")
		# The unit box repeats the atlas over each face, matching the surrounding brick scale.
		brick.uv1_scale = Vector3(3.0, 2.0, 1.0)
		mesh.material = brick
	else:
		var wood := StandardMaterial3D.new()
		wood.vertex_color_use_as_albedo = true
		wood.vertex_color_is_srgb = true
		mesh.material = wood
		piece.trim_surface = 0
	piece.mesh = mesh
	piece.bounds = AABB(-Vector3.ONE * 0.5, Vector3.ONE)
	return piece
