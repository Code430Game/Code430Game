class_name FacadeCache
extends RefCounted
## A local geometry cache. Each file is one object-free Variant containing the packed
## multimesh buffers and permanent chunk wall surfaces. Publish a completed file by rename.

const LAYOUT_VERSION := 6
const ROOT := "user://facade_cache"
const STYLE_PATH := "res://assets/buildings/kit/window_styles.json"
const MAX_CHUNK_BYTES := 64 * 1024 * 1024
## The whole map's building extrusions (Ottawa: about 216 MB unpacked, 25 MB on disk).
const BUILDINGS_FILE := "buildings.bin"
const MAX_BUILDINGS_BYTES := 1024 * 1024 * 1024

static var _disk_mutex := Mutex.new()

var key: String
var directory: String


## Open a namespace for the selected pack; a joined map uses its primary pack id.
func _init(pack_id: String, cache_key: String, root: String = ROOT) -> void:
	key = cache_key
	if pack_id.is_empty() or pack_id in [".", ".."] or not pack_id.is_valid_filename() or not _is_key(key):
		return
	var parent := root.path_join(pack_id)
	if not _is_link(parent) and not _is_link(parent.path_join(key)):
		directory = parent.path_join(key)


## Hash the ordered district geometry and ownership inputs together with the layout format and data.
static func key_for(inputs: PackedStringArray, version: int = LAYOUT_VERSION,
		facade_hash: String = "", style_hash: String = "") -> String:
	var geometry := inputs.duplicate()
	geometry.append(str(GlbChunks.GENERATOR_VERSION))
	geometry.append(str(version))
	geometry.append(FileAccess.get_sha256(FacadeTiler.CONFIG.resource_path) if facade_hash.is_empty() else facade_hash)
	geometry.append(FileAccess.get_sha256(STYLE_PATH) if style_hash.is_empty() else style_hash)
	geometry.append(FileAccess.get_sha256(KitPieces.MANIFEST.resource_path))
	geometry.append(FileAccess.get_sha256(HouseBuilder.CONFIG.resource_path))
	# The preset controls culling and upload timing only; both presets use the same layout.
	return "\n".join(geometry).sha256_text()


## Whether a layout file exists for the chunk (not validated: a bad file is a miss when read).
func has(coord: Vector2i) -> bool:
	return not directory.is_empty() and FileAccess.file_exists(_chunk_path(coord))


## Read a packed layout. Missing, oversized or malformed files are treated as cache misses.
func read(coord: Vector2i) -> Dictionary:
	if directory.is_empty():
		return {}
	return _read_file(_chunk_path(coord))


static func _read_file(path: String, expected_size: int = -1, buildings: bool = false) -> Dictionary:
	if _is_link(path):
		return {}
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null or f.get_length() > (MAX_BUILDINGS_BYTES if buildings else MAX_CHUNK_BYTES):
		return {}
	if expected_size >= 0 and f.get_length() != expected_size:
		return {}
	var data: Variant = f.get_var(false)
	if f.get_error() != OK or f.get_position() != f.get_length():
		return {}
	return data if (_valid_buildings(data) if buildings else _valid(data)) else {}


## Read the cached load-time building extrusions, or {} on a miss.
func read_buildings() -> Dictionary:
	if directory.is_empty():
		return {}
	return _read_file(directory.path_join(BUILDINGS_FILE), -1, true)


## Write the load-time building extrusions under this cache key.
func write_buildings(data: Dictionary) -> bool:
	if directory.is_empty():
		return false
	_disk_mutex.lock()
	var ok := _write_file(directory.path_join(BUILDINGS_FILE), data, true)
	if ok:
		_prune()
	_disk_mutex.unlock()
	return ok


static func _valid_buildings(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	for key: String in ["lod0", "lod1", "house_boxes", "house_steps"]:
		if not data.get(key) is Dictionary:
			return false
	for key: String in ["lod0", "lod1"]:
		for coord: Variant in data[key]:
			var mesh: Variant = data[key][coord]
			if not coord is Vector2i or not mesh is Array or mesh.size() != 4:
				return false
			if not mesh[0] is PackedVector3Array or not mesh[1] is PackedColorArray or not mesh[2] is PackedVector2Array or not mesh[3] is PackedVector2Array:
				return false
			if mesh[0].size() % 3 != 0 or mesh[1].size() != mesh[0].size():
				return false
			if not mesh[2].is_empty() and mesh[2].size() != mesh[0].size():
				return false
			if not mesh[3].is_empty() and mesh[3].size() != mesh[0].size():
				return false
	for coord: Variant in data["house_boxes"]:
		if not coord is Vector2i or not data["house_boxes"][coord] is Array:
			return false
	for id: Variant in data["house_steps"]:
		if not id is String or not data["house_steps"][id] is Vector2:
			return false
	return true


## Write a completed layout and prune previous keys for the same pack after the write succeeds.
func write(coord: Vector2i, data: Dictionary) -> bool:
	if directory.is_empty():
		return false
	_disk_mutex.lock()
	var ok := _write_file(_chunk_path(coord), data)
	if ok:
		_prune()
	_disk_mutex.unlock()
	return ok


func _chunk_path(coord: Vector2i) -> String:
	return directory.path_join("%d_%d.bin" % [coord.x, coord.y])


func _write_file(path: String, data: Dictionary, buildings: bool = false) -> bool:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	var stage := "%s.%d.%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	# zstd: the wall vertex arrays are repetitive, and decompressing is cheap next to tiling.
	var f := FileAccess.open_compressed(stage, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	var saved := f.store_var(data, false)
	var size := f.get_position()
	f.close()
	if saved:
		return _publish_stage(stage, path, size, buildings)
	DirAccess.remove_absolute(stage)
	return false


static func _publish_stage(stage: String, path: String, size: int, buildings: bool = false) -> bool:
	# Compression writes to disk on close. Decode once before replacing a usable cache.
	if size <= (MAX_BUILDINGS_BYTES if buildings else MAX_CHUNK_BYTES) and not _read_file(stage, size, buildings).is_empty() and DirAccess.rename_absolute(stage, path) == OK:
		return true
	DirAccess.remove_absolute(stage)
	return false


func _prune() -> void:
	# Only remove old cache-key folders belonging to this pack.
	var parent := DirAccess.open(directory.get_base_dir())
	if parent == null:
		return
	for name: String in parent.get_directories():
		if name == key or not _is_key(name) or parent.is_link(name):
			continue
		var stale := DirAccess.open(parent.get_current_dir().path_join(name))
		if stale == null:
			continue
		for file: String in stale.get_files():
			stale.remove(file)
		parent.remove(name)


static func _is_link(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	return parent != null and parent.is_link(path.get_file())


static func _is_key(name: String) -> bool:
	return name.length() == 64 and not name.begins_with("+") and not name.begins_with("-") and name.is_valid_hex_number(false)


static func _valid(data: Variant) -> bool:
	if not data is Dictionary or not data.get("cells") is Dictionary or not _valid_walls(data.get("base")) or not _valid_walls(data.get("far")):
		return false
	for coord: Variant in data["cells"]:
		var cell: Variant = data["cells"][coord]
		if not coord is Vector2i or not cell is Dictionary or not cell.get("bounds") is AABB:
			return false
		if not cell.get("batches") is Dictionary:
			return false
		for name: Variant in cell["batches"]:
			var batch: Variant = cell["batches"][name]
			if not name is String or not KitPieces.has_piece(name) or not batch is Array or batch.size() != 2:
				return false
			if not batch[0] is int or batch[0] < 0 or batch[0] > 3 or not batch[1] is PackedFloat32Array:
				return false
			if batch[1].is_empty() or batch[1].size() % FacadeTiler.batch_stride(batch[0]) != 0:
				return false
	return true


static func _valid_walls(walls: Variant) -> bool:
	if not walls is Array or walls.size() > 1:
		return false
	for surface: Variant in walls:
		if not surface is Array or surface.size() != Mesh.ARRAY_MAX:
			return false
		for index: int in range(surface.size()):
			if index not in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2] and surface[index] != null:
				return false
		if not surface[Mesh.ARRAY_VERTEX] is PackedVector3Array or not surface[Mesh.ARRAY_NORMAL] is PackedVector3Array:
			return false
		if not surface[Mesh.ARRAY_COLOR] is PackedColorArray:
			return false
		var vertices: int = surface[Mesh.ARRAY_VERTEX].size()
		if vertices == 0 or vertices % 3 != 0 or surface[Mesh.ARRAY_NORMAL].size() != vertices or surface[Mesh.ARRAY_COLOR].size() != vertices:
			return false
		for attribute: int in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			if not surface[attribute] is PackedVector2Array or surface[attribute].size() != vertices:
				return false
	return true
