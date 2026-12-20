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
static var _trim_colours: Dictionary[Color, StandardMaterial3D] = {}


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
	var entries: Dictionary = MANIFEST.data
	if not entries.has(piece_name):
		return null
	_pieces[piece_name] = null
	var mesh := _load_mesh(piece_name)
	if mesh == null:
		push_warning("KitPieces: missing mesh for %s" % piece_name)
		return null

	var entry: Dictionary = entries[piece_name]
	var piece := Piece.new()
	piece.name = piece_name
	piece.dims = Vector3(entry.get("mount_width_m", entry["width_m"]),
		entry.get("mount_height_m", entry["height_m"]), entry["depth_m"])
	piece.mesh = _prepare_mesh(mesh, piece)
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
	if not _trim_colours.has(colour):
		var material := piece.mesh.surface_get_material(piece.trim_surface).duplicate() as StandardMaterial3D
		material.vertex_color_use_as_albedo = false
		material.albedo_color = colour
		_trim_colours[colour] = material
	var result := _trim_colours[colour]
	_lock.unlock()
	return result


static func _glass_material() -> ShaderMaterial:
	if _glass == null:
		_glass = ShaderMaterial.new()
		_glass.resource_name = "KitWindow"
		_glass.shader = WINDOW_SHADER
		FacadeWindows.configure(_glass)
	return _glass


static func _prepare_mesh(source: Mesh, piece: Piece) -> ArrayMesh:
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
		if name in GLASS_SOURCES:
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
		if not _materials.has(name):
			if name == TRIM_SOURCE:
				var trim := material.duplicate() as StandardMaterial3D
				trim.resource_name = TRIM_MATERIAL
				trim.albedo_color = Color.WHITE
				trim.vertex_color_use_as_albedo = true
				trim.vertex_color_is_srgb = true
				material = trim
			_materials[name] = material
		var index := result.get_surface_count()
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface),
			source.surface_get_arrays(surface), [], {}, source.surface_get_format(surface))
		result.surface_set_material(index, _materials[name])
		if name == TRIM_SOURCE:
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
		if MANIFEST.data[piece.name].has("mount_width_m"):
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
