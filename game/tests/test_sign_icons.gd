extends GdUnitTestSuite
## add-shop-signs 2.2: the shop sign icon atlas covers every brand and category and is current.


func test_atlas_is_built_from_the_current_sources() -> void:
	var index := SignIconAtlas.load_index()
	assert_str(str(index.get("sources_hash", ""))).is_equal(SignIconAtlas.sources_hash())
	assert_int((index["icons"] as Dictionary).size()).is_equal(SignIconAtlas.source_names().size())


func test_every_base_brand_and_category_has_an_icon() -> void:
	var icons: Dictionary = SignIconAtlas.load_index()["icons"]
	var brands: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/base/brands.v0.json"))
	for brand: Dictionary in brands["brands"]:
		assert_bool(icons.has(brand["icon"])).override_failure_message("no icon for " + brand["id"]).is_true()
	for category: String in brands["madlib"]["words"]:
		assert_bool(icons.has(category)).override_failure_message("no icon for " + category).is_true()


func test_atlas_loads_small_and_with_mipmaps() -> void:
	var tex: Texture2D = load(SignIconAtlas.ATLAS_PATH)
	assert_object(tex).is_not_null()
	var index := SignIconAtlas.load_index()
	assert_int(tex.get_width()).is_equal(int(index["size"][0]))
	assert_bool(tex.get_image().has_mipmaps()).is_true()
	assert_int(FileAccess.get_file_as_bytes(SignIconAtlas.ATLAS_PATH).size()).is_less(4 * 1024 * 1024)


func test_uv_rect_finds_an_icon_or_falls_back_to_the_category() -> void:
	var index := SignIconAtlas.load_index()
	var pucks := SignIconAtlas.uv_rect(index, "pucks")
	assert_bool(pucks.has_area()).is_true()
	assert_bool(Rect2(0, 0, 1, 1).encloses(pucks)).is_true()
	assert_that(SignIconAtlas.uv_rect(index, "no_such_icon", "cafe")).is_equal(SignIconAtlas.uv_rect(index, "cafe"))
	assert_bool(SignIconAtlas.uv_rect(index, "no_such_icon").has_area()).is_false()
