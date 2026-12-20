extends GdUnitTestSuite
## Shared light selection and the kit's opaque, reusable materials.


func test_look_weights_and_seed_repeatability() -> void:
	for style: String in FacadeWindows.STYLES.data:
		var weights: Array = FacadeWindows.STYLES.data[style]["looks"]
		var total := 0.0
		for weight: float in weights:
			total += weight
		var counts := PackedInt32Array([0, 0, 0, 0, 0, 0])
		for seed: int in range(10000):
			var look := FacadeWindows.look_for(style, seed, 3, 17)
			counts[look] += 1
		for i: int in range(weights.size()):
			assert_float(float(counts[i]) / 10000.0).override_failure_message("%s look %d" % [style, i]) \
				.is_equal_approx(float(weights[i]) / total, 0.05)
		assert_int(FacadeWindows.look_for(style, 1234, 3, 17)).is_equal(
			FacadeWindows.look_for(style, 1234, 3, 17))


func test_the_kit_materials_are_opaque_and_share_glass_and_trim() -> void:
	var allowed_trim: Dictionary[Color, bool] = {}
	for style: String in FacadeWindows.STYLES.data:
		for colour: String in FacadeWindows.STYLES.data[style]["trim"]:
			allowed_trim[Color.html(colour)] = true
	var trim_materials: Dictionary[Material, bool] = {}
	var door_materials: Dictionary[Material, bool] = {}
	var door_paints: Array = HouseBuilder.CONFIG.data["door_paint"]
	var glass_count := 0
	for name: String in KitPieces.names():
		var piece := KitPieces.get_piece(name)
		for index: int in range(piece.mesh.get_surface_count()):
			var material := piece.mesh.surface_get_material(index)
			assert_bool(material.resource_name in KitPieces.GLASS_SOURCES).is_false()
			if material is BaseMaterial3D:
				assert_int((material as BaseMaterial3D).transparency).is_equal(BaseMaterial3D.TRANSPARENCY_DISABLED)
			else:
				assert_object(material).is_same(KitPieces.glass_material())
				glass_count += 1
		if piece.trim_surface >= 0:
			if name in FacadeTiler.CONFIG.data["doors"]:
				for html: String in door_paints:
					var paint := Color.html(html)
					var material := KitPieces.trim_material(piece, paint)
					assert_that(material.albedo_color).is_equal(paint)
					door_materials[material] = true
			else:
				for colour: Color in allowed_trim:
					trim_materials[KitPieces.trim_material(piece, colour)] = true
	assert_int(glass_count).is_greater(0)
	assert_bool(trim_materials.size() <= allowed_trim.size()).is_true()
	assert_int(door_materials.size()).is_equal(door_paints.size())
	var code := KitPieces.WINDOW_SHADER.code
	assert_bool(code.contains("ALPHA")).is_false()


func test_both_facade_shaders_include_the_shared_window_choice() -> void:
	for shader: Shader in [BuildingBuilder.FACADE_SHADER, KitPieces.WINDOW_SHADER]:
		assert_bool(shader.code.contains('#include "res://world/buildings/facade_window_looks.gdshaderinc"')).is_true()
		assert_bool(shader.code.contains("window_emission(")).is_true()
	var day_night := auto_free(DayNight.new()) as DayNight
	day_night.load_config()
	day_night.fix_hour(0.0)
	var glass := KitPieces.glass_material()
	var generated := BuildingBuilder.material()
	day_night.register_shader(glass, true)
	day_night.register_shader(generated, true)
	assert_float(float(glass.get_shader_parameter("night"))).is_equal(1.0)
	assert_float(float(generated.get_shader_parameter("night"))).is_equal(1.0)
