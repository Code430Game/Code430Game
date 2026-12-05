extends GdUnitTestSuite
## add-shop-signs 3.1-3.2: brand picks from bay seeds, sign forms, neighbours, tone switching.

var _mode_before := ""


func before_test() -> void:
	_mode_before = ContentMode.current
	ContentMode.set_mode("clean", false)


func after_test() -> void:
	ContentMode.set_mode(_mode_before, false)


static func _bay(i: int, category: String = "cafe", kind: String = "filler", extra: Dictionary = {}) -> Dictionary:
	var bay := {"id": "w%03d/0/%d" % [i, 0], "building": "w%03d" % i, "a": [i * 8.0, 0.0], "b": [i * 8.0 + 8.0, 0.0],
		"category": category, "kind": kind, "seed": 1000003 * (i + 1) % 4294967291, "street": "Bank Street"}
	bay.merge(extra, true)
	return bay


static func _row(n: int, category: String = "cafe") -> Array:
	var out := []
	for i in n:
		out.append(_bay(i, category))
	return out


static func _brands() -> ShopBrands:
	var items: Array = (ShopBrands.load_tables()["brands"] as Array)
	return ShopBrands.new(items)


static func _identity(pick: Dictionary) -> Array:
	return [pick["kind"], str((pick["brand"] as Dictionary).get("id", "")), pick["place"], pick["word"], pick["suffix"], pick["scheme"], pick["form"], pick["icon"]]


func test_the_same_seed_gives_the_same_sign() -> void:
	var first := _brands().resolve(_row(40))
	var again := _brands().resolve(_row(40))
	for i in first.size():
		assert_array(_identity(again[i])).is_equal(_identity(first[i]))


func test_a_tone_switch_renames_stores_but_keeps_which_store_is_where() -> void:
	var brands := _brands()
	var picks := brands.resolve(_row(60))
	var clean := picks.map(func(p: Dictionary) -> Dictionary: return brands.text(p))
	ContentMode.set_mode("gritty", false)
	var again := brands.resolve(_row(60))
	var gritty := again.map(func(p: Dictionary) -> Dictionary: return brands.text(p))
	var renamed := 0
	for i in picks.size():
		assert_array(_identity(again[i])).is_equal(_identity(picks[i]))
		if clean[i]["name"] != gritty[i]["name"] or clean[i]["slogan"] != gritty[i]["slogan"]:
			renamed += 1
	assert_int(renamed).is_greater(30)


func test_a_chain_bay_shows_its_parody() -> void:
	var picks := _brands().resolve([_bay(0, "cafe", "mapped", {"chain": "Q175106"})])
	assert_str(picks[0]["kind"]).is_equal("parody")
	assert_str(picks[0]["brand"]["id"]).is_equal("base.pucks")


func test_kinds_follow_the_weights_roughly() -> void:
	var counts := {"parody": 0, "set": 0, "madlib": 0}
	for p in _brands().resolve(_row(400, "cafe")):
		counts[p["kind"]] += 1
	assert_int(counts["parody"]).is_between(40, 130)
	assert_int(counts["set"]).is_between(140, 260)
	assert_int(counts["madlib"]).is_between(70, 190)


func test_neighbouring_palette_signs_never_share_a_background() -> void:
	# "shop" has no set brands or parodies, so every sign is a palette (mad-lib) sign.
	var picks := _brands().resolve(_row(80, "shop"))
	for i in range(1, picks.size()):
		assert_str(picks[i]["kind"]).is_equal("madlib")
		assert_str(str(picks[i]["bg"])).is_not_equal(str(picks[i - 1]["bg"]))


func test_mad_lib_names_use_the_street_and_fit_the_sign() -> void:
	var brands := _brands()
	for p in brands.resolve(_row(50, "shop")):
		var name := str(brands.text(p)["name"])
		assert_int(name.length()).is_less_equal(ShopBrands.MAX_NAME)
		assert_bool(name.begins_with("BANK ") or not name.contains(" ")).is_true()
	assert_str(ShopBrands.place_word("Rue Principale Est", "Hull")).is_equal("Principale")
	assert_str(ShopBrands.place_word("", "Glebe")).is_equal("Glebe")
	assert_str(ShopBrands.madlib_name("Somerset Street West Village", "Caffeine Dispensary", "Holdings")).is_equal("CAFFEINE DISPENSARY")


func test_vacant_bays_read_for_lease() -> void:
	var brands := _brands()
	var p := brands.resolve([_bay(0, "shop", "vacant")])[0]
	assert_str(p["kind"]).is_equal("vacant")
	assert_str(str(brands.text(p)["name"])).is_equal("FOR LEASE")
	ContentMode.set_mode("dystopia", false)
	assert_str(str(brands.text(p)["name"])).is_equal("UNIT AVAILABLE")


func _signs(bays: Array) -> ShopSigns:
	var by_id := {}
	for bay: Dictionary in bays:
		var b := BuildingBuilder.Building.new()
		b.id = bay["building"]
		b.ground_y = 70.0
		b.height_m = 12.0
		by_id[b.id] = b
	var signs: ShopSigns = auto_free(ShopSigns.new())
	add_child(signs)
	signs.setup(bays, by_id, ShopBrands.load_tables()["brands"], "Centretown")
	return signs


func test_signs_build_one_panel_set_per_bay_and_label_the_nearest() -> void:
	var bays := _row(60, "cafe")
	var signs := _signs(bays)
	assert_int(signs.count()).is_equal(60)
	var forms := {}
	for s in signs.signs:
		forms[s.form] = true
		assert_float(s.origin.y).is_equal_approx(73.4, 0.01)
		assert_vector(s.basis.z).is_equal_approx(Vector3(0, 0, 1), Vector3(0.001, 0.001, 0.001))  # out to the street
	assert_int(forms.size()).is_greater(1)
	var near := signs.nearest(Vector3(0, 72, 5), 60.0, 40)
	assert_int(near.size()).is_greater(0)
	assert_int(near.size()).is_less_equal(40)
	assert_int(near[0]).is_equal(0)
	signs.update_labels(Vector3(0, 72, 5))
	var shown := signs.get_children().filter(func(n: Node) -> bool: return n is Label3D and n.visible)
	assert_int(shown.size()).is_greater(0)
	assert_int(shown.size()).is_less_equal(40 + 16)


func test_a_tone_switch_renames_the_labels_in_place() -> void:
	var signs := _signs([_bay(0, "cafe", "mapped", {"chain": "Q175106"})])
	signs.update_labels(Vector3(4, 72, 5))
	assert_str(str(signs.signs[0].shown["slogan"])).is_equal("Double-double, eh?")
	ContentMode.set_mode("dystopia", false)
	assert_str(str(signs.signs[0].shown["name"])).is_equal("PUCKS NUTRI-COFFEE")
	signs.update_labels(Vector3(4, 72, 5))
	var texts := signs.get_children().filter(func(n: Node) -> bool: return n is Label3D and n.visible).map(func(l: Label3D) -> String: return l.text)
	assert_array(texts).contains(["PUCKS NUTRI-COFFEE"])


func test_ottawa_storefronts_all_resolve() -> void:
	var dir := ProjectSettings.globalize_path("res://").path_join("../packs/ottawa-centretown").simplify_path()
	var bays := MapPack.load_storefronts(dir)
	if bays.is_empty():
		return  # packs not fetched
	var brands := _brands()
	var started := Time.get_ticks_msec()
	var picks := brands.resolve(bays, "Centretown")
	var ms := Time.get_ticks_msec() - started
	var blank := 0
	for p in picks:
		if brands.text(p).is_empty() or str(brands.text(p)["name"]) == "":
			blank += 1
	print("shop signs: %d Centretown bays resolved in %d ms" % [picks.size(), ms])
	assert_int(blank).is_equal(0)
	assert_int(picks.size()).is_equal(bays.size())


func test_blade_names_stack_to_fit_the_narrow_panel() -> void:
	assert_str(ShopSigns.stack_words("WELLINGTON DIVE LTD.")).is_equal("WELLINGTON\nDIVE\nLTD.")
	assert_str(ShopSigns.stack_words("THE SNOWBANK")).is_equal("THE\nSNOWBANK")
	assert_str(ShopSigns.stack_words("BANK STREET CAFE & SONS")).is_equal("BANK STREET\nCAFE &\nSONS")
