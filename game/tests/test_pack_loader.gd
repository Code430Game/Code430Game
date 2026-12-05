extends GdUnitTestSuite
## PackLoader (add-pack-loader): discovery over fixture dirs, manifest and file checks,
## dependency order, namespaces, the enabled set, the registry and the co-op summary.

var _fixtures: String
var _more: String
var _cfg: String
var _test_root: String
var _test_files: Array[String] = []
var _test_folders: Array[String] = []
var _saved_dirs: PackedStringArray
var _saved_path: String
var _saved_map: String
var _saved_mode: String


func before_test() -> void:
	_fixtures = ProjectSettings.globalize_path("res://tests/fixtures/packs")
	_more = ProjectSettings.globalize_path("res://tests/fixtures/packs_more")
	_cfg = "user://tmp/packs_%d.cfg" % Time.get_ticks_usec()
	_test_root = _cfg.get_basename()
	_saved_dirs = PackLoader.search_dirs
	_saved_path = PackLoader.enabled_path
	_saved_map = PackLoader.active_map
	_saved_mode = ContentMode.current
	PackLoader.enabled_path = _cfg
	PackLoader.pinned = PackedStringArray()
	PackLoader._pinned = false


func after_test() -> void:
	ContentMode.set_mode(_saved_mode, false)
	PackLoader.pinned = PackedStringArray()
	PackLoader._pinned = false
	PackLoader.search_dirs = _saved_dirs
	PackLoader.enabled_path = _saved_path
	PackLoader.active_map = _saved_map
	PackLoader.reload()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_cfg))
	for path in _test_files:
		DirAccess.remove_absolute(path)
	for path in _test_folders:
		DirAccess.remove_absolute(path)
	if not _test_folders.is_empty():
		DirAccess.remove_absolute(_test_root)
	_test_files.clear()
	_test_folders.clear()


## Fixtures plus the repo packs, with the Ottawa map active.
func _load_fixtures(extra: PackedStringArray = PackedStringArray()) -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("../packs").simplify_path()
	var dirs := PackedStringArray([_fixtures])
	dirs.append_array(extra)
	dirs.append(repo)
	PackLoader.search_dirs = dirs
	PackLoader.active_map = "code430.ottawa-centretown"
	PackLoader.reload()


func test_discovers_fixture_and_first_party_packs_with_reasons() -> void:
	_load_fixtures()
	var alpha: PackLoader.PackInfo = PackLoader.packs["test.story-alpha"]
	assert_bool(alpha.valid).is_true()
	assert_int(alpha.schema_version).is_equal(1)
	assert_int(alpha.content.size()).is_equal(1)
	var old: PackLoader.PackInfo = PackLoader.packs["test.old-style"]
	assert_bool(old.valid).is_true()
	assert_array(old.content).contains([{"type": "ads", "path": "ads.v0.json"}])  # synthesised v0 index
	var future: PackLoader.PackInfo = PackLoader.packs["test.future"]
	assert_bool(future.valid).is_false()
	assert_str(future.reason).contains("schema_version 9")
	assert_bool(PackLoader.packs.has("code430.characters")).is_true()
	assert_bool(PackLoader.packs.has("code430.ottawa-centretown")).is_true()


func test_loaded_order_puts_the_active_map_first_and_skips_unmet_dependencies() -> void:
	_load_fixtures()
	assert_str(PackLoader.loaded_ids[0]).is_equal("code430.ottawa-centretown")
	assert_bool(PackLoader.loaded_ids.has("test.story-alpha")).is_true()
	assert_bool(PackLoader.loaded_ids.has("test.old-style")).is_true()
	assert_bool(PackLoader.loaded_ids.has("code430.characters")).is_true()
	# Beta needs alpha ^2.0 and alpha is 1.2.0: disabled with both names and the range.
	assert_bool(PackLoader.loaded_ids.has("test.story-beta")).is_false()
	var beta: PackLoader.PackInfo = PackLoader.packs["test.story-beta"]
	assert_str(beta.reason).contains("test.story-alpha")
	assert_str(beta.reason).contains("^2.0")
	assert_str(beta.reason).contains("1.2.0")
	# The other map pack is discovered and available but not loaded.
	assert_bool(PackLoader.loaded_ids.has("code430.proving-ground")).is_false()
	assert_bool(PackLoader.map_pack_ids().has("code430.proving-ground")).is_true()


func test_same_id_in_two_dirs_takes_the_most_specific_and_logs_the_other() -> void:
	_load_fixtures(PackedStringArray([_more]))
	var alpha: PackLoader.PackInfo = PackLoader.packs["test.story-alpha"]
	assert_str(alpha.version).is_equal("1.2.0")
	assert_int(alpha.shadowed.size()).is_equal(1)
	assert_str(alpha.shadowed[0]).contains("story-alpha-copy")


func test_resolve_stays_inside_the_pack() -> void:
	_load_fixtures()
	var ok := PackLoader.resolve("test.story-alpha:ads/promo.json")
	assert_str(ok).ends_with("story-alpha/ads/promo.json")
	assert_str(PackLoader.resolve("test.story-alpha:../old-style/ads.v0.json")).is_empty()
	assert_str(PackLoader.resolve("test.story-alpha:/etc/passwd")).is_empty()
	assert_str(PackLoader.resolve("test.story-beta:ads.v0.json")).is_empty()  # not loaded
	assert_str(PackLoader.resolve("test.story-alpha:nope.json")).is_empty()
	assert_str(PackLoader.resolve("no-colon")).is_empty()


func test_registry_merges_ads_across_packs_and_filters_by_mode() -> void:
	_load_fixtures()
	ContentMode.set_mode("gritty", false)
	var ids := _ad_ids()
	assert_bool(ids.has("alpha.mild")).is_true()
	assert_bool(ids.has("alpha.heist")).is_true()
	assert_bool(ids.has("old.one")).is_true()
	assert_bool(ids.has("beta.only")).is_false()
	var ottawa_count := 0
	for item in PackLoader.items("ads"):
		if item["pack_id"] == "code430.ottawa-centretown":
			ottawa_count += 1
		assert_bool(item.has("source")).is_true()
	assert_int(ottawa_count).is_greater(0)
	ContentMode.set_mode("clean", false)
	var clean_ids := _ad_ids()
	assert_bool(clean_ids.has("alpha.mild")).is_true()
	assert_bool(clean_ids.has("alpha.heist")).is_false()  # crime strong is above clean


func test_base_ads_load_when_the_active_map_has_no_ads() -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("../packs").simplify_path()
	assert_str(PackLocator.search_dirs()[-1]).is_equal(PackLocator.BUILTIN_DIR)
	PackLoader.search_dirs = PackedStringArray([repo, PackLocator.BUILTIN_DIR])
	PackLoader.active_map = "code430.proving-ground"
	PackLoader.pin(PackedStringArray())
	assert_bool(PackLoader.loaded_ids.has(PackLoader.active_map)).is_true()
	assert_bool(PackLoader.loaded_ids.has(PackLoader.BASE_ID)).is_true()
	assert_bool(PackLoader.set_enabled(PackLoader.BASE_ID, false)).is_false()
	assert_str(PackLoader.state_text(PackLoader.packs[PackLoader.BASE_ID])).is_equal("built-in")
	assert_str(PackLoader.resolve("code430.base:ads.v0.json")).is_equal("res://content/base/ads.v0.json")
	for mode in ["clean", "gritty", "dystopia"]:
		ContentMode.set_mode(mode, false)
		var ads := PackLoader.items("ads")
		assert_bool(ads.size() > 0).is_true()
		for ad in ads:
			assert_str(ad["pack_id"]).is_equal(PackLoader.BASE_ID)
			assert_dict(ContentMode.pick_variant(ad)).is_equal(ad["variants"][mode])


func test_installed_base_shadows_the_bundled_base_and_stays_enabled() -> void:
	_write_ad_pack(PackLoader.BASE_ID, [_ad("installed.base", "Installed")])
	_load_ad_packs()
	var base: PackLoader.PackInfo = PackLoader.packs[PackLoader.BASE_ID]
	assert_array(Array(base.shadowed)).contains_exactly(["res://content/base"])
	assert_array(_ad_ids()).contains_exactly(["installed.base"])
	assert_bool(PackLoader.set_enabled(PackLoader.BASE_ID, false)).is_false()


func test_enabled_pack_overrides_one_base_ad() -> void:
	_write_ad_pack("test.advertiser", [_ad("base.puddlemint", "New wash")])
	_load_ad_packs()
	var ads := PackLoader.items("ads")
	assert_int(_ad_ids().count("base.puddlemint")).is_equal(1)
	assert_str(ads[0]["pack_id"]).is_equal("test.advertiser")
	assert_bool(_ad_ids().has("base.sleetstack")).is_true()


func test_base_brands_load_and_a_pack_overrides_one_brand() -> void:
	# add-shop-signs 2.3: brands come through the registry like ads, so a pack can rename one.
	_load_ad_packs()
	var base_count := PackLoader.items("brands").size()
	assert_int(base_count).is_greater(40)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/base/pack.json"))
	manifest["id"] = "test.local-chains"
	manifest["story"] = {"map": "test.district-west"}
	manifest["content"] = [{"type": "brands", "path": "brands.v0.json"}]
	var local := {"id": "base.pucks", "kind": "parody", "category": "cafe", "chains": ["Q175106"], "icon": "pucks",
		"style": {"bg": "#000000", "fg": "#ffffff", "form": "fascia", "font": "bold"},
		"variants": {"fallback": {"name": "LOCAL PUCKS"}}}
	var folder := _test_root.path_join("test.local-chains")
	DirAccess.make_dir_recursive_absolute(folder)
	_test_folders.append(folder)
	for filename: String in ["pack.json", "brands.v0.json"]:
		var path := folder.path_join(filename)
		_write(path, JSON.stringify(manifest if filename == "pack.json" else {"brands": [local]}))
		_test_files.append(path)
	_load_ad_packs()
	var brands := PackLoader.items("brands")
	assert_int(brands.size()).is_equal(base_count)
	var pucks := brands.filter(func(b: Dictionary) -> bool: return b["id"] == "base.pucks")
	assert_int(pucks.size()).is_equal(1)
	assert_str(pucks[0]["pack_id"]).is_equal("test.local-chains")
	assert_str(ContentMode.pick_variant(pucks[0])["name"]).is_equal("LOCAL PUCKS")


func test_override_with_nothing_to_show_in_this_mode_leaves_the_base_ad() -> void:
	var hidden_in_clean := {"id": "base.puddlemint", "descriptors": {},
		"variants": {"fallback": {"text": "Scan wash", "descriptors": {"dystopia_tech": "strong"}}}}
	_write_ad_pack("test.district-west", [hidden_in_clean])
	_load_ad_packs("test.district-west")
	ContentMode.set_mode("clean", false)
	var ads := PackLoader.items("ads")
	var hits := ads.filter(func(ad: Dictionary) -> bool: return ad["id"] == "base.puddlemint")
	assert_int(hits.size()).is_equal(1)
	assert_str(hits[0]["pack_id"]).is_equal(PackLoader.BASE_ID)
	assert_dict(ContentMode.pick_variant(hits[0])).is_not_empty()
	ContentMode.set_mode("dystopia", false)
	hits = PackLoader.items("ads").filter(func(ad: Dictionary) -> bool: return ad["id"] == "base.puddlemint")
	assert_str(hits[0]["pack_id"]).is_equal("test.district-west")


func test_map_can_replace_base_ads_without_hiding_other_packs() -> void:
	_write_ad_pack("test.advertiser", [_ad("other.one", "Other ad")])
	_write_ad_pack("test.district-west", [_ad("map.one", "Map ad")], true)
	_load_ad_packs("test.district-west")
	assert_array(_ad_ids()).contains_exactly(["map.one", "other.one"])
	PackLoader.set_active_map("")
	assert_bool(_ad_ids().has("base.puddlemint")).is_true()


func test_registry_prefers_map_then_districts_then_other_packs_in_each_mode() -> void:
	_write_ad_pack("test.district-west", [_ad("shared.all", "Map", {"crime": "strong"})])
	_write_ad_pack("test.district-east", [_ad("shared.all", "District"), _ad("shared.district", "District")])
	_write_ad_pack("test.advertiser", [_ad("shared.all", "Other"), _ad("shared.district", "Other"), _ad("other.one", "Other")])
	_load_ad_packs("test.district-west")
	assert_array(Array(PackLoader.active_districts)).contains_exactly(["test.district-east"])
	for mode in ["gritty", "clean"]:
		ContentMode.set_mode(mode, false)
		var ads := PackLoader.items("ads")
		assert_array(_ad_ids().slice(0, 3)).contains_exactly(["shared.all", "shared.district", "other.one"])
		var first_pack: String = "test.district-west" if mode == "gritty" else "test.district-east"
		assert_str(ads[0]["pack_id"]).is_equal(first_pack)
		assert_str(ads[1]["pack_id"]).is_equal("test.district-east")
		assert_str(ads[2]["pack_id"]).is_equal("test.advertiser")
		var ids := _ad_ids()
		PackLoader.reload()
		assert_array(_ad_ids()).contains_exactly(ids)


func test_registry_keeps_items_without_an_id() -> void:
	_write_ad_pack("test.advertiser", [{"variants": {"fallback": {"text": "One"}}}, {"variants": {"fallback": {"text": "Two"}}}])
	_load_ad_packs()
	var ads := PackLoader.items("ads")
	assert_str(ContentMode.pick_variant(ads[0])["text"]).is_equal("One")
	assert_str(ContentMode.pick_variant(ads[1])["text"]).is_equal("Two")


func _load_ad_packs(map_id: String = "") -> void:
	PackLoader.search_dirs = PackedStringArray([_test_root, PackLocator.BUILTIN_DIR])
	PackLoader.active_map = map_id
	PackLoader.reload()


func _write_ad_pack(id: String, ads: Array, replace: bool = false) -> void:
	var manifest: Dictionary
	if id.begins_with("test.district-"):
		var side := id.trim_prefix("test.district-")
		manifest = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/districts/%s/pack.json" % side))
	else:
		manifest = JSON.parse_string(FileAccess.get_file_as_string("res://content/base/pack.json"))
		manifest["id"] = id
		if id != PackLoader.BASE_ID:
			manifest["story"] = {"map": "test.district-west"}
	manifest["schema_version"] = 1
	manifest["supported_modes"] = ["clean", "gritty", "dystopia"]
	manifest["max_descriptors"] = {}
	var entry := {"type": "ads", "path": "ads.v0.json"}
	if replace:
		entry["base"] = "replace"
	manifest["content"] = [entry]
	var folder := _test_root.path_join(id)
	DirAccess.make_dir_recursive_absolute(folder)
	_test_folders.append(folder)
	for filename: String in ["pack.json", "ads.v0.json"]:
		var path := folder.path_join(filename)
		_write(path, JSON.stringify(manifest if filename == "pack.json" else {"ads": ads}))
		_test_files.append(path)


static func _ad(id: String, copy: String, descriptors: Dictionary = {}) -> Dictionary:
	return {"id": id, "descriptors": descriptors, "variants": {"fallback": {"text": copy}}}


func test_disabling_a_pack_removes_its_items_after_reload_and_is_saved() -> void:
	_load_fixtures()
	assert_bool(PackLoader.set_enabled("test.old-style", false)).is_true()
	PackLoader.reload()
	assert_bool(PackLoader.loaded_ids.has("test.old-style")).is_false()
	assert_bool(_ad_ids().has("old.one")).is_false()
	var cfg := ConfigFile.new()
	assert_int(cfg.load(_cfg)).is_equal(OK)
	var enabled: PackedStringArray = cfg.get_value(PackLoader.SECTION, PackLoader.KEY_ENABLED)
	assert_bool(enabled.has("test.old-style")).is_false()
	assert_bool(enabled.has("test.story-alpha")).is_true()
	# Map packs cannot be toggled here.
	assert_bool(PackLoader.set_enabled("code430.ottawa-centretown", false)).is_false()


func test_new_pack_is_enabled_and_announced_once() -> void:
	_load_fixtures()
	assert_bool((PackLoader.packs["test.story-alpha"] as PackLoader.PackInfo).announced).is_true()
	PackLoader.reload()
	assert_bool((PackLoader.packs["test.story-alpha"] as PackLoader.PackInfo).announced).is_false()


func test_pinned_set_wins_without_touching_the_saved_set() -> void:
	_load_fixtures()
	PackLoader.pin(PackedStringArray(["test.old-style"]))
	assert_bool(PackLoader.loaded_ids.has("test.old-style")).is_true()
	assert_bool(PackLoader.loaded_ids.has("test.story-alpha")).is_false()
	assert_bool(PackLoader.loaded_ids.has("code430.ottawa-centretown")).is_true()
	var cfg := ConfigFile.new()
	cfg.load(_cfg)
	var enabled: PackedStringArray = cfg.get_value(PackLoader.SECTION, PackLoader.KEY_ENABLED, PackedStringArray())
	assert_bool(enabled.has("test.story-alpha")).is_true()


func test_manifest_summary_is_sorted_and_hashes_once() -> void:
	_load_fixtures()
	var summary := PackLoader.manifest_summary()
	var ids: Array = []
	for row: Dictionary in summary:
		ids.append(row["id"])
		assert_str(row["hash"]).has_length(64)
	var sorted_ids := ids.duplicate()
	sorted_ids.sort()
	assert_array(ids).is_equal(sorted_ids)
	assert_bool(ids.has("code430.ottawa-centretown")).is_true()
	assert_bool(ids.has("test.story-alpha")).is_true()
	var again := PackLoader.manifest_summary()
	assert_array(again).is_equal(summary)
	var ottawa := PackLoader.map_pack_dir("code430.ottawa-centretown")
	assert_str(PackLoader.cached_hash("code430.ottawa-centretown")).is_equal(MapPack.content_hash(ottawa))


func test_semver_ranges() -> void:
	assert_bool(PackLoader.semver_satisfies("1.2.3", "1.2.3")).is_true()
	assert_bool(PackLoader.semver_satisfies("1.2.4", "1.2.3")).is_false()
	assert_bool(PackLoader.semver_satisfies("1.9.0", "^1.2")).is_true()
	assert_bool(PackLoader.semver_satisfies("2.0.0", "^1.2")).is_false()
	assert_bool(PackLoader.semver_satisfies("0.3.5", "^0.3")).is_true()
	assert_bool(PackLoader.semver_satisfies("0.4.0", "^0.3")).is_false()
	assert_bool(PackLoader.semver_satisfies("1.2.9", "~1.2.3")).is_true()
	assert_bool(PackLoader.semver_satisfies("1.3.0", "~1.2.3")).is_false()
	assert_bool(PackLoader.semver_satisfies("1.5.0", ">=1.0 <2.0")).is_true()
	assert_bool(PackLoader.semver_satisfies("2.0.0", ">=1.0 <2.0")).is_false()
	assert_bool(PackLoader.semver_satisfies("3.1.0", "*")).is_true()
	assert_bool(PackLoader.semver_satisfies("nope", "*")).is_false()


func test_script_inside_a_story_pack_refuses_the_pack() -> void:
	var dir := ProjectSettings.globalize_path("user://tmp/badpacks_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir.path_join("evil/sub"))
	_write(dir.path_join("evil/pack.json"), JSON.stringify({
		"schema_version": 0, "id": "test.evil", "name": "Evil", "version": "1.0.0", "type": "story",
		"engine_api": 0, "license": "MIT", "attribution": ["x"],
	}))
	_write(dir.path_join("evil/sub/payload.gd"), "extends Node")
	PackLoader.search_dirs = PackedStringArray([dir])
	PackLoader.active_map = ""
	PackLoader.reload()
	var evil: PackLoader.PackInfo = PackLoader.packs["test.evil"]
	assert_bool(evil.valid).is_false()
	assert_str(evil.reason).contains("sub/payload.gd")
	assert_bool(PackLoader.loaded_ids.has("test.evil")).is_false()


func _ad_ids() -> Array:
	var out: Array = []
	for item in PackLoader.items("ads"):
		out.append(item["id"])
	return out


static func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
