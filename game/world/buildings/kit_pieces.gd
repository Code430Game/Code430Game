class_name KitPieces
extends RefCounted
## Downtown City facade meshes and their measured dimensions in metres.
## The manifest is shared. Each imported mesh is loaded on demand and cached, and its
## surfaces use the same material resources as other pieces with those kit materials.

const DIRECTORY := "res://assets/buildings/kit/"
const MANIFEST: JSON = preload("res://assets/buildings/kit/pieces.json")


## Cached mesh and its width, height and depth (X, Y, Z).
class Piece:
	extends RefCounted
	var name: String
	var mesh: Mesh
	var dims: Vector3


static var _pieces: Dictionary[String, Piece] = {}
static var _materials: Dictionary[String, Material] = {}


## Piece names in manifest order, optionally filtered by role and family.
static func names(role: String = "", family: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	var entries: Dictionary = MANIFEST.data
	for piece_name: String in entries:
		var entry: Dictionary = entries[piece_name]
		if (role.is_empty() or entry["role"] == role) and (family.is_empty() or entry["family"] == family):
			out.append(piece_name)
	return out


## The named piece, or null when it is absent or its mesh could not be loaded.
static func get_piece(piece_name: String) -> Piece:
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

	for surface: int in range(mesh.get_surface_count()):
		var material := mesh.surface_get_material(surface)
		if material == null:
			push_warning("KitPieces: missing material on %s surface %d" % [piece_name, surface])
			return null
		var material_name := material.resource_name
		if not _materials.has(material_name):
			_materials[material_name] = material
		mesh.surface_set_material(surface, _materials[material_name])
	var entry: Dictionary = entries[piece_name]
	var piece := Piece.new()
	piece.name = piece_name
	piece.mesh = mesh
	piece.dims = Vector3(entry["width_m"], entry["height_m"], entry["depth_m"])
	_pieces[piece_name] = piece
	return piece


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
