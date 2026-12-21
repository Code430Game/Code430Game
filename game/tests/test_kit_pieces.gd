extends GdUnitTestSuite
## The facade kit's imported geometry, lookup, and material cache agree with its manifest.

const WIDTH_EXCEPTIONS := {
	"Brick_90Angle_L": 0.706,
	"Brick_90Angle_R": 0.706,
	"Brick_TopTrim_90Angle_L": 0.706,
	"Brick_TopTrim_90Angle_R": 0.706,
	"Brick_Column_Small": 0.25,
	"Brick_CornerColumn_Center": 1.14,
	"Door_1": 1.0,
	"Door_2": 1.0,
	"Metal_Column_Center": 0.498,
	"Roof_Slate_Corner": 2.023,
	"Trim_Column_Center": 0.672,
	"Trim_Corner": 2.048,
}
const TOLERANCE_M := 0.01


func test_every_piece_loads_with_its_measured_dimensions_and_materials() -> void:
	var entries: Dictionary = KitPieces.MANIFEST.data
	var source_count := 0
	var materials: Dictionary[String, Material] = {}
	for piece_name: String in entries:
		var entry: Dictionary = entries[piece_name]
		var opening := entry.has("mount_width_m")
		if not opening:
			source_count += 1
		var piece := KitPieces.get_piece(piece_name)
		assert_object(piece).override_failure_message(piece_name).is_not_null()
		if piece == null:
			continue
		var mesh := piece.mesh
		assert_object(mesh).is_same(KitPieces.get_piece(piece_name).mesh)
		assert_int(mesh.get_surface_count()).override_failure_message(piece_name).is_greater(0)
		var bounds := mesh.get_aabb()
		assert_vector(bounds.size).override_failure_message(piece_name).is_equal_approx(
			Vector3(entry["width_m"], entry["height_m"], entry["depth_m"]), Vector3.ONE * TOLERANCE_M)
		if opening:
			assert_float(piece.dims.x).is_equal_approx(float(entry["mount_width_m"]), TOLERANCE_M)
			assert_float(piece.dims.y).is_equal_approx(float(entry["mount_height_m"]), TOLERANCE_M)
			assert_bool(piece.glass_faces.is_empty()).is_false()
		else:
			assert_float(bounds.position.x).is_equal_approx(0.0, TOLERANCE_M)
			assert_float(bounds.position.y).is_equal_approx(0.0, TOLERANCE_M)
		var width: float = WIDTH_EXCEPTIONS.get(piece_name, 2.0 if piece.dims.x < 3.0 else 4.0)
		assert_float(piece.dims.x).override_failure_message(piece_name).is_equal_approx(width, TOLERANCE_M)

		var piece_materials := PackedStringArray()
		var triangle_count: int = 0
		for surface: int in range(mesh.get_surface_count()):
			var mat := mesh.surface_get_material(surface)
			assert_object(mat).is_same(KitPieces.get_piece(piece_name).mesh.surface_get_material(surface))
			var material_name := mat.resource_name
			if materials.has(material_name):
				assert_object(mat).override_failure_message(material_name).is_same(materials[material_name])
			materials[material_name] = mat
			if not piece_materials.has(material_name):
				piece_materials.append(material_name)
			var arrays: Array = mesh.surface_get_arrays(surface)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			@warning_ignore("integer_division")
			triangle_count += indices.size() / 3
		var runtime_materials := PackedStringArray()
		for source: String in entry["materials"]:
			var material_name := source
			if source in KitPieces.GLASS_SOURCES:
				material_name = KitPieces.glass_material().resource_name
			elif source == KitPieces.TRIM_SOURCE:
				material_name = KitPieces.TRIM_MATERIAL
			elif source == KitPieces.DOOR_SOURCE and entry["role"] == "door":
				material_name = KitPieces.DOOR_MATERIAL
			if not runtime_materials.has(material_name):
				runtime_materials.append(material_name)
		piece_materials.sort()
		runtime_materials.sort()
		assert_array(Array(piece_materials)).override_failure_message(piece_name).is_equal(Array(runtime_materials))
		assert_int(triangle_count).override_failure_message(piece_name).is_equal(int(entry["triangles"]))
	assert_int(KitPieces.names().size()).is_equal(source_count).is_greater(0)


func test_family_and_role_lookups_return_the_named_parts() -> void:
	var names := KitPieces.names("window_wide", "brick_pale")
	assert_array(Array(names)).is_equal(["Brick_Inset_Window", "Brick_Window_CurvedDouble"])
	var variants := KitPieces.variants("window_wide", "brick_pale")
	assert_int(variants.size()).is_equal(names.size())
	for i: int in range(variants.size()):
		assert_object(variants[i]).is_same(KitPieces.get_piece(names[i]))
	assert_object(KitPieces.get_piece("Unknown")).is_null()
	assert_array(KitPieces.variants("window", "Unknown")).is_empty()


func test_brick_street_face_points_out_and_uses_the_shared_texture_maps() -> void:
	var mesh := KitPieces.get_piece("Brick_Plain_3_noWear").mesh
	for surface: int in range(mesh.get_surface_count()):
		var mat := mesh.surface_get_material(surface) as StandardMaterial3D
		if mat.resource_name != "MI_RedBrick":
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for normal: Vector3 in normals:
			assert_vector(normal).is_equal_approx(Vector3.BACK, Vector3.ONE * TOLERANCE_M)
		for vertex: Vector3 in vertices:
			assert_float(vertex.z).is_equal_approx(0.0, TOLERANCE_M)
		assert_int(mat.albedo_texture.get_width()).is_equal(1024)
		assert_int(mat.normal_texture.get_width()).is_equal(1024)
		assert_int(mat.ao_texture.get_width()).is_equal(1024)
		assert_object(mat.ao_texture).is_same(mat.roughness_texture)
		assert_object(mat.ao_texture).is_same(mat.metallic_texture)
		return
	fail("The brick wall is missing its street-facing material")
