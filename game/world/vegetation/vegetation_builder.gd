class_name VegetationBuilder
extends RefCounted
## Near chunks batch kit plants by model in CELL_M squares. All batches in a square use the
## same bounds for the distance switch to one impostor batch per archetype. Mapped plants keep their
## priority under the per-chunk caps, and near street trees keep their trunk collisions.

const SHADER := preload("res://world/vegetation/canopy.gdshader")
const TRUNK_HALF_M := 0.25
const TRUNK_HEIGHT_M := 3.0
const LOD0_DEFAULT_M := 192.0
const LOD1_END_M := 1400.0
const CELL_M := 64.0  # batch square: keeps every plant within ~45 m of its batch's centre
const STREET_SOURCES := ["tagged", "row"]
const SWAY_AMOUNT := 0.03  # local mesh units, as used by canopy.gdshader
const BROADLEAF_RADIUS_SCALE := 1.11  # bounds the wider broadleaf impostor

static var _materials: Dictionary[int, ShaderMaterial] = {}
static var _material_lock := Mutex.new()


## chunk -> {"trees": Array, "bushes": Array} of rows [x, y, z, archetype, height, crown, seed, source].
static func load_by_chunk(pack_dir: String, chunk_size: float) -> Dictionary:
	var out := {}
	var path := pack_dir.path_join("vegetation.v0.json")
	if not FileAccess.file_exists(path):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return out
	for kind: String in ["trees", "bushes"]:
		for row: Array in data.get(kind, []):
			var c := Vector2i(int(floor(float(row[0]) / chunk_size)), int(floor(float(row[2]) / chunk_size)))
			if not out.has(c):
				out[c] = {"trees": [], "bushes": []}
			(out[c][kind] as Array).append(row)
	return out


## Bound both mesh LODs, the high-preset sway and the mapped trunk collision.
static func placement_radius(row: Array) -> float:
	var archetype: String = row[3]
	var crown := float(row[5])
	var model: String = TreeMeshes.models(archetype)[TreeMeshes.variant_for_seed(archetype, int(row[6]))]
	var trunk := TRUNK_HALF_M * sqrt(2.0) if row[7] in STREET_SOURCES else 0.0
	return maxf(_render_radius(archetype, crown, TreeMeshes.kit_radius(model)), trunk)


static func _render_radius(archetype: String, crown: float, kit_radius: float) -> float:
	var ratio: float = TreeMeshes.RATIO[archetype]
	var sway := crown / minf(ratio, kit_radius) * Vector2(SWAY_AMOUNT, SWAY_AMOUNT * 0.7).length()
	return crown * (BROADLEAF_RADIUS_SCALE if archetype == "broadleaf" else 1.0) + sway


## Exclude whole plants before the caps, render LODs and trunk collision are built.
static func clear_entrances(chunks: Dictionary, entrances: Dictionary) -> void:
	if entrances.is_empty():
		return
	for coord: Vector2i in chunks:
		var entry: Dictionary = chunks[coord]
		var reach := 0.0
		for kind: String in ["trees", "bushes"]:
			for row: Array in entry[kind]:
				reach = maxf(reach, placement_radius(row))
		var chunk_size := Vector2.ONE * RoadGeometry.CHUNK_SIZE_M
		var areas := GarageBuilder.entrance_areas_near(entrances, Rect2(Vector2(coord) * chunk_size, chunk_size).grow(reach))
		if areas.is_empty():
			continue
		for kind: String in ["trees", "bushes"]:
			var kept: Array = []
			for row: Array in entry[kind]:
				var p := Vector2(float(row[0]), float(row[2]))
				var radius := placement_radius(row)
				if not areas.any(func(area: GarageBuilder.EntranceArea) -> bool: return area.overlaps_circle(p, radius)):
					kept.append(row)
			entry[kind] = kept


## Green areas for the maps: [{"kind", "vertices": PackedVector2Array, "triangles": PackedInt32Array}].
static func load_areas(pack_dir: String) -> Array:
	var out: Array = []
	var path := pack_dir.path_join("vegetation.v0.json")
	if not FileAccess.file_exists(path):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		return out
	for a: Dictionary in data.get("areas", []):
		var verts := PackedVector2Array()
		for v: Array in a["vertices"]:
			verts.append(Vector2(float(v[0]), float(v[1])))
		out.append({"kind": str(a["kind"]), "vertices": verts, "triangles": PackedInt32Array(a["triangles"])})
	return out


## Cache independent materials for each palette and sway setting.
static func material(sway: bool, linear_colours: bool = false) -> ShaderMaterial:
	var key := int(sway) * 2 + int(linear_colours)
	_material_lock.lock()
	if not _materials.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("sway_amount", SWAY_AMOUNT)
		mat.set_shader_parameter("sway", sway)
		mat.set_shader_parameter("linear_colours", linear_colours)
		_materials[key] = mat
	var result := _materials[key]
	_material_lock.unlock()
	return result


## The active preset's vegetation settings, read on the main thread (chunks build on worker
## threads, which may not touch the scene tree to find Settings).
static var _preset: Dictionary = {}


## Snapshot the active preset before building chunks.
static func read_preset() -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return  # a map loading on another thread keeps what the main thread read
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	_preset = {}
	if settings != null:
		_preset = (settings.get("presets") as Dictionary).get(str(settings.get("current_preset_name")), {}).duplicate()


## Read a value from the active vegetation preset.
static func preset_value(key: String, fallback: Variant) -> Variant:
	return _preset.get(key, fallback)


## The rows this chunk draws: the first `cap` of each kind (they are in priority order).
static func capped(entry: Dictionary) -> Dictionary:
	var trees: Array = entry.get("trees", [])
	var bushes: Array = entry.get("bushes", [])
	var tcap := int(preset_value("vegetation_trees_per_chunk", 400))
	var bcap := int(preset_value("vegetation_bushes_per_chunk", 600))
	return {"trees": trees.slice(0, mini(tcap, trees.size())), "bushes": bushes.slice(0, mini(bcap, bushes.size()))}


static func _instance(row: Array, radius: float) -> Transform3D:
	var h := float(row[4])
	var crown := float(row[5])
	var turn := float(int(row[6]) % 628) / 100.0
	var b := Basis(Vector3.UP, turn).scaled(Vector3(crown / radius, h, crown / radius))
	return Transform3D(b, Vector3(float(row[0]), float(row[1]) - 0.05, float(row[2])))


static func _tint(row: Array) -> Color:
	var s := int(row[6])
	var k := 0.86 + float(s % 29) / 100.0
	var warm := float((s / 29) % 11) / 100.0
	return Color(k + warm, k, k - warm * 0.5)


## Adds the chunk's vegetation nodes; returns a collision mesh of street-tree trunks (or null).
## Plants are batched per CELL_M square, not per chunk: Godot measures a batch's visibility
## range from the centre of its bounds, so a chunk-wide batch kept trees beside the player as
## impostors while the chunk's centre was still past the switch distance.
static func add_to_chunk(chunk: Node3D, entry: Dictionary, near: bool) -> ArrayMesh:
	var rows: Dictionary = capped(entry)
	var root := TreeMeshes.PlantBatches.new()
	root.name = "vegetation"
	chunk.add_child(root)
	var cells := {}
	for kind: String in ["trees", "bushes"]:
		for row: Array in rows[kind]:
			var c := Vector2i(int(floor(float(row[0]) / CELL_M)), int(floor(float(row[2]) / CELL_M)))
			if not cells.has(c):
				cells[c] = {"trees": [], "bushes": []}
			(cells[c][kind] as Array).append(row)
	for c: Vector2i in cells:
		_add_cell(root, cells[c], near, "c%d_%d" % [c.x, c.y])
	if not near:
		return null
	var trunks := RoadMeshBuilder.ChunkTriangles.new()
	for row: Array in rows["trees"]:
		if STREET_SOURCES.has(str(row[7])):
			var top := Vector3(float(row[0]), float(row[1]) + TRUNK_HEIGHT_M, float(row[2]))
			BridgeBuilder._box(trunks, top, Vector3.RIGHT, Vector3.BACK, TRUNK_HALF_M, TRUNK_HALF_M, TRUNK_HEIGHT_M, Color.WHITE)
	return null if trunks.is_empty() else trunks.to_mesh()


## Adds one cell's impostor batches and, when near, its kit batches, all sharing the cell's bounds.
static func _add_cell(root: Node3D, rows: Dictionary, near: bool, cell: String) -> void:
	var by_arche := {}
	var low := Vector3(INF, INF, INF)
	var high := -low
	var widest := 0.0
	for kind: String in ["trees", "bushes"]:
		for row: Array in rows[kind]:
			var a: String = row[3]
			if not by_arche.has(a):
				by_arche[a] = []
			(by_arche[a] as Array).append(row)
			var base := Vector3(float(row[0]), float(row[1]) - 0.05, float(row[2]))
			low = low.min(base)
			high = high.max(base + Vector3.UP * float(row[4]) * 1.01)
			widest = maxf(widest, float(row[5]))
	var bounds := AABB()
	if not by_arche.is_empty():
		# The broadleaf impostor is widest and the columnar impostor has the most sway
		# for a given crown. Pad once to give every batch the same switch point.
		var reach := _render_radius("broadleaf", widest, TreeMeshes.RATIO["columnar"])
		var pad := Vector3(reach, 0.0, reach)
		bounds = AABB(low - pad, high - low + 2.0 * pad)
	var lod0_m := float(preset_value("vegetation_lod0_m", LOD0_DEFAULT_M))
	var sway := bool(preset_value("vegetation_sway", false))
	var impostor_mat := material(sway)
	var by_model: Dictionary[String, Array] = {}
	for a: String in by_arche:
		var impostor := _batch(by_arche[a], TreeMeshes.mesh(a, 1),
			TreeMeshes.mesh(a, 1, true), TreeMeshes.RATIO[a], bounds)
		impostor.name = "veg_%s_%s_lod1" % [a, cell]
		impostor.material_override = impostor_mat
		impostor.visibility_range_begin = lod0_m if near else 0.0
		impostor.visibility_range_end = LOD1_END_M
		impostor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(impostor)
		if not near:
			continue
		var models := TreeMeshes.models(a)
		for row: Array in by_arche[a]:
			var model: String = models[TreeMeshes.variant_for_seed(a, int(row[6]))]
			if not by_model.has(model):
				by_model[model] = []
			by_model[model].append(row)
	if near:
		var kit_mat := material(sway, true)
		var bias := float(preset_value("vegetation_lod_bias", 0.45))
		for model: String in by_model:
			var kit := _batch(by_model[model], TreeMeshes.kit_mesh(model),
				TreeMeshes.kit_mesh(model, true), TreeMeshes.kit_radius(model), bounds)
			kit.name = "veg_%s_%s_lod0" % [model, cell]
			kit.material_override = kit_mat
			kit.visibility_range_end = lod0_m
			kit.lod_bias = bias
			if TreeMeshes.is_bush(by_model[model][0][3]):
				kit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(kit)


static func _batch(rows: Array, dry: ArrayMesh, winter: ArrayMesh, radius: float, bounds: AABB) -> TreeMeshes.SeasonalBatch:
	var batch := TreeMeshes.SeasonalBatch.new()
	batch.dry = dry
	batch.winter = winter
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = batch.dry
	mm.custom_aabb = bounds  # all variants and impostors switch at the same distance
	mm.instance_count = rows.size()
	for i in range(rows.size()):
		mm.set_instance_transform(i, _instance(rows[i], radius))
		mm.set_instance_color(i, _tint(rows[i]))
	batch.multimesh = mm
	return batch
