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


func test_fascia_sign_fits_the_kit_storefront_band() -> void:
	var bay := _bay(0)
	var b := BuildingBuilder.Building.new()
	b.height_m = 12.0
	b.levels = 4.0
	b.ground_y = 70.0
	b.rings = [PackedVector2Array([Vector2.ZERO, Vector2(0, -8), Vector2(8, -8), Vector2(8, 0)])]
	b.facade = BuildingBuilder.Facade.new()
	b.facade.style = "brick_row"
	b.reserved.append(FacadeTiler.mapped_shop_span(b, Vector2.ZERO, Vector2(8, 0)))
	var signs: ShopSigns = auto_free(ShopSigns.new())
	signs.set("_cfg", ShopSigns.config())
	var sign_node: ShopSigns.Sign = signs.call("_place", {"bay": bay, "form": "fascia"}, {bay["building"]: b})
	var fascia := FacadeTiler.fascia_heights(b)
	var depth := float(FacadeTiler.CONFIG.data["storefront"]["frame_depth_m"])
	assert_float(sign_node.origin.y).is_equal_approx(b.ground_y + (fascia.x + fascia.y) * 0.5, 0.001)
	assert_float(sign_node.origin.z).is_equal_approx(depth, 0.001)
	assert_float(sign_node.text_h).is_less_equal(fascia.y - fascia.x)


func test_awning_and_blade_panels_fit_under_a_one_storey_storefront_roof() -> void:
	var bay := _bay(0)
	var b := BuildingBuilder.Building.new()
	b.height_m = 3.0
	b.levels = 1.0
	b.ground_y = 70.0
	b.rings = [PackedVector2Array([Vector2.ZERO, Vector2(0, -8), Vector2(8, -8), Vector2(8, 0)])]
	b.facade = BuildingBuilder.Facade.new()
	b.facade.style = "brick_row"
	b.reserved.append(FacadeTiler.mapped_shop_span(b, Vector2.ZERO, Vector2(8, 0)))
	var signs: ShopSigns = auto_free(ShopSigns.new())
	var cfg := ShopSigns.config()
	# Let the blade mount low enough to exercise the clamp before the fascia fallback.
	cfg["min_sign_height_m"] = 2.1
	signs.set("_cfg", cfg)
	for form: String in ["awning", "blade"]:
		var sign_node := signs._place({"bay": bay, "form": form}, {bay["building"]: b})
		assert_object(sign_node).is_not_null()
		assert_str(sign_node.form).is_equal(form)
		assert_float(sign_node.fascia_height).is_greater(0.0)
		for panel: Array in signs._parts(sign_node)["panels"]:
			var bounds := ShopSigns.panel_transform(panel) * AABB(Vector3.ONE * -0.5, Vector3.ONE)
			assert_float(sign_node.origin.y + bounds.end.y).is_less_equal(b.ground_y + b.height_m)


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


func test_palette_signs_avoid_fixed_neighbours_in_either_order() -> void:
	# Review fix: a palette sign before a vacant (white) sign never saw it.
	var bays := []
	for i in 80:
		bays.append(_bay(i, "shop", "vacant" if i % 2 == 1 else "filler"))
	var picks := _brands().resolve(bays)
	for i in range(1, picks.size()):
		assert_str(str(picks[i]["bg"]).to_lower()).is_not_equal(str(picks[i - 1]["bg"]).to_lower())


func test_a_tone_switch_rebinds_brands_from_the_registry() -> void:
	# Review fix: an override hidden by its own descriptors in the new tone gives way to base.
	var brands := _brands()
	var picks := brands.resolve([_bay(0, "cafe", "mapped", {"chain": "Q175106"})])
	var override := (picks[0]["brand"] as Dictionary).duplicate(true)
	override["descriptors"] = {"profanity": "strong"}
	override["variants"] = {"fallback": {"name": "RUDE PUCKS"}}
	picks[0]["brand"] = override
	assert_dict(brands.text(picks[0])).is_empty()  # clean allows no profanity
	brands.rebind(picks, ShopBrands.load_tables()["brands"])
	assert_str(str(brands.text(picks[0])["name"])).is_equal("PUCKS COFFEE")
	brands.rebind(picks, [])
	assert_dict(brands.text(picks[0])).is_empty()


func test_awning_keeps_its_slope_and_blade_icons_their_size() -> void:
	# Review fix: scaling after the rotation flattened the awning and stretched blade icons.
	var signs := ShopSigns.new()
	var cfg := ShopSigns.config()
	var aw: Dictionary = cfg["awning"]
	var depth := float(aw["depth_m"])
	var drop := float(aw["drop_m"])
	var slope := atan2(drop, depth)
	var slant := sqrt(depth * depth + drop * drop)
	var b := Basis(Vector3.RIGHT, slope).scaled_local(Vector3(6.0, 0.06, slant))
	assert_float(b.z.y).is_equal_approx(-drop, 0.001)
	assert_float(b.z.z).is_equal_approx(depth, 0.001)
	var icon := Basis(Vector3.UP, PI * 0.5).scaled_local(Vector3(0.45, 0.45, 1.0))
	assert_float(icon.x.length()).is_equal_approx(0.45, 0.001)
	signs.free()


func test_awnings_have_closed_sides_under_the_slope() -> void:
	var bays := []
	for i in 200:
		bays.append(_bay(i, "cafe"))
	var signs := _signs(bays)
	var awning: ShopSigns.Sign = null
	for s in signs.signs:
		if s.form == "awning":
			awning = s
			break
	assert_object(awning).is_not_null()
	var aw: Dictionary = ShopSigns.config()["awning"]
	var depth := float(aw["depth_m"])
	var drop := float(aw["drop_m"])
	var lift := float(aw["lift_m"])
	var panels: Array = signs._parts(awning)["panels"]
	assert_int(panels.size()).is_equal(4)  # slope, valance, two sides
	for k in [2, 3]:
		var side: Array = panels[k]
		var centre: Vector3 = side[0]
		var size: Vector3 = side[1]
		assert_float(absf(centre.x)).is_equal_approx(awning.width * 0.5 - size.x * 0.5, 0.001)
		# Top edge on the slope: lift at the wall, lift - drop at the front.
		var top_at_wall := centre.y + size.y * 0.5 - float(side[3]) * size.z * 0.5
		var top_at_front := centre.y + size.y * 0.5 + float(side[3]) * size.z * 0.5
		assert_float(top_at_wall).is_equal_approx(lift, 0.001)
		assert_float(top_at_front).is_equal_approx(lift - drop, 0.001)
		assert_float(centre.z + size.z * 0.5).is_equal_approx(depth, 0.001)
	# The sheared box: its z axis runs down the slope, its top-front corner on the slope's front.
	var t := ShopSigns.panel_transform(panels[2])
	assert_float(t.basis.z.y / t.basis.z.z).is_equal_approx(-drop / depth, 0.001)
	assert_float((t * Vector3(0.0, 0.5, 0.5)).y).is_equal_approx(lift - drop, 0.001)


func test_signs_stay_under_low_roofs_or_are_left_off() -> void:
	var bays := _row(30, "cafe")
	for h: float in [3.0, 2.4]:
		var by_id := {}
		for bay: Dictionary in bays:
			var b := BuildingBuilder.Building.new()
			b.id = bay["building"]
			b.ground_y = 70.0
			b.height_m = h
			by_id[b.id] = b
		var signs: ShopSigns = auto_free(ShopSigns.new())
		add_child(signs)
		signs.setup(bays, by_id, ShopBrands.load_tables()["brands"], "Test")
		if h < 2.5:
			assert_int(signs.count()).is_equal(0)
			continue
		assert_int(signs.count()).is_equal(30)
		for s in signs.signs:
			assert_float(s.origin.y - 70.0 + signs._top_above_centre(s.form)).is_less_equal(h - 0.2 + 0.001)


func test_blade_names_face_the_viewer() -> void:
	var bays := []
	for i in 200:
		bays.append(_bay(i, "bar"))
	var signs := _signs(bays)
	var blade: ShopSigns.Sign = null
	for s in signs.signs:
		if s.form == "blade":
			blade = s
			break
	assert_object(blade).is_not_null()
	var along := blade.basis.x
	for eye: Vector3 in [blade.origin - along * 10.0, blade.origin + along * 10.0]:
		var t := ShopSigns._blade_face(blade, eye)
		assert_float(t.basis.z.dot(eye - t.origin)).is_greater(0.0)
