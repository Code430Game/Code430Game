class_name ShopBrands
extends RefCounted
## Picks a brand for each storefront bay (add-shop-signs): a bay with a chain shows the parody
## that lists the chain; otherwise its seed picks the kind (a parody of its category, a set
## brand or a mad-lib name, by the weights in brands.v0.json), then the brand, sign form, font
## and, for mad-lib signs, a palette scheme whose background no neighbouring sign shares.
##
## A pick never depends on the tone: it is a brand id, or mad-lib word and suffix indexes, so
## switching tone changes the names and slogans but not which store is in which bay. The same
## seed always gives the same sign. `text` turns a pick into the active tone's words.

const BASE_PATH := "res://content/base/brands.v0.json"
const FORMS: PackedStringArray = ["fascia", "awning", "blade"]
const FONTS: PackedStringArray = ["bold", "serif", "script", "condensed", "rounded"]
const MAX_NAME := 24
const NEIGHBOUR_M := 1.5  # bays whose ends are this close sit side by side
## Street-type words dropped from a street name to get a mad-lib place word.
const STREET_WORDS: PackedStringArray = [
	"street", "st", "avenue", "ave", "road", "rd", "drive", "dr", "lane", "boulevard", "blvd",
	"crescent", "place", "way", "court", "parkway", "terrace", "square", "promenade", "mall",
	"east", "west", "north", "south", "est", "ouest", "rue", "chemin", "boul",
]

var tables: Dictionary = {}
var _by_chain: Dictionary = {}  # Wikidata id -> brand
var _parodies: Dictionary = {}  # category -> Array of brands, by id
var _sets: Dictionary = {}  # category -> Array of brands, by id


## `brand_items` are the registry's brands (PackLoader.items("brands")); `base_tables` the
## base file's weights, forms, palette, vacant sign and mad-lib words (default: read it).
func _init(brand_items: Array = [], base_tables: Dictionary = {}) -> void:
	tables = base_tables if not base_tables.is_empty() else load_tables()
	var sorted := brand_items.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	for brand: Dictionary in sorted:
		var group := _parodies if brand.get("kind") == "parody" else _sets
		var category := str(brand.get("category", ""))
		if not group.has(category):
			group[category] = []
		(group[category] as Array).append(brand)
		for chain: Variant in brand.get("chains", []):
			if not _by_chain.has(chain):
				_by_chain[chain] = brand


static func load_tables() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASE_PATH))
	return parsed if parsed is Dictionary else {}


## One pick per bay, in the order given (sort by id first so neighbours resolve the same way
## every time). A pick: {"bay", "kind" ("parody", "set", "madlib", "vacant"), "brand" (the brand
## item, or {}), "place", "word", "suffix" (mad-lib indexes, -1 for none), "scheme" (palette
## index, -1 for a brand's own style), "bg", "form", "font", "icon"}.
func resolve(bays: Array, district: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ends: Dictionary = {}  # cell -> Array of [Vector2 end, String bg]
	for bay: Dictionary in bays:
		out.append(pick_for(bay, district))
	# Brand styles and the vacant sign never change colour, so they are all known before any
	# palette sign picks; palette signs then go in order, each seeing every fixed neighbour
	# and every palette neighbour already placed.
	for pick in out:
		if int(pick["scheme"]) < 0:
			_mark(ends, pick)
	for pick in out:
		if int(pick["scheme"]) >= 0:
			_avoid_neighbours(pick, pick["bay"], ends)
			_mark(ends, pick)
	return out


static func _mark(ends: Dictionary, pick: Dictionary) -> void:
	for end in _ends(pick["bay"]):
		var c := _cell(end)
		if not ends.has(c):
			ends[c] = []
		(ends[c] as Array).append([end, str(pick["bg"])])


## Swaps each pick's brand for the registry's current item with the same id (after a tone
## switch the registry may serve a lower-precedence brand for that id), keeping which brand
## the bay shows. A brand the registry no longer serves at all leaves the pick blank.
func rebind(picks: Array, brand_items: Array) -> void:
	var by_id := {}
	for item: Dictionary in brand_items:
		by_id[str(item.get("id", ""))] = item
	for pick: Dictionary in picks:
		if pick["kind"] == "parody" or pick["kind"] == "set":
			pick["brand"] = by_id.get(str((pick["brand"] as Dictionary).get("id", "")), {"id": (pick["brand"] as Dictionary).get("id", ""), "hidden": true})


## The pick for one bay, before neighbours are looked at.
func pick_for(bay: Dictionary, district: String = "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(bay.get("seed", 0))
	var category := str(bay.get("category", "shop"))
	var pick := {"bay": bay, "kind": "", "brand": {}, "place": "", "word": -1, "suffix": -1, "scheme": -1,
		"bg": "", "form": "fascia", "font": "bold", "icon": category}
	var r_kind := rng.randf()
	var r_brand := rng.randf()
	var r_form := rng.randf()
	var r_word := rng.randi()
	var r_suffix := rng.randf()
	var r_suffix_i := rng.randi()
	var r_scheme := rng.randi()
	var r_font := rng.randi()
	if str(bay.get("kind", "")) == "vacant":
		var vacant: Dictionary = tables.get("vacant", {})
		var style: Dictionary = vacant.get("style", {"bg": "#ffffff", "fg": "#b71c1c", "form": "fascia", "font": "bold"})
		pick.merge({"kind": "vacant", "brand": vacant, "bg": style["bg"], "form": style["form"], "font": style["font"], "icon": "shop"}, true)
		return pick
	var brand: Dictionary = _by_chain.get(bay.get("chain", ""), {})
	if brand.is_empty():
		var kind := _weighted_kind(category, r_kind)
		if kind != "madlib":
			var pool: Array = (_parodies if kind == "parody" else _sets)[category]
			brand = pool[mini(int(r_brand * pool.size()), pool.size() - 1)]
	if not brand.is_empty():
		var style: Dictionary = brand["style"]
		pick.merge({"kind": str(brand.get("kind", "set")), "brand": brand, "bg": style["bg"], "form": style["form"],
			"font": style["font"], "icon": str(brand.get("icon", category))}, true)
		return pick
	var palette: Array = tables.get("palette", [["#1b1b1b", "#ffffff"]])
	var scheme := r_scheme % palette.size()
	pick.merge({"kind": "madlib", "place": place_word(str(bay.get("street", "")), district), "word": r_word,
		"suffix": r_suffix_i if r_suffix < float(tables.get("madlib", {}).get("suffix_chance", 0.0)) else -1,
		"scheme": scheme, "bg": str(palette[scheme][0]), "form": _weighted_form(category, r_form),
		"font": FONTS[r_font % FONTS.size()]}, true)
	return pick


## The active tone's words and colours for a pick: {"name", "slogan", "bg", "fg"}, or {} when
## the tone allows nothing for it (the sign stays blank).
func text(pick: Dictionary) -> Dictionary:
	var brand: Dictionary = pick["brand"]
	if brand.get("hidden", false) or not ContentMode.allows_descriptors(brand.get("descriptors", {})):
		return {}
	if not brand.is_empty():
		var v := ContentMode.allowed_variant(brand)
		if v.is_empty():
			return {}
		var style: Dictionary = brand.get("style", {})
		return {"name": str(v.get("name", "")), "slogan": str(v.get("slogan", "")),
			"bg": str(v.get("bg", style.get("bg", "#ffffff"))), "fg": str(v.get("fg", style.get("fg", "#000000")))}
	var category := str(pick["bay"].get("category", "shop"))
	var madlib: Dictionary = tables.get("madlib", {})
	var word := _tone_word(madlib.get("words", {}).get(category, {}), int(pick["word"]))
	var suffix := _tone_word(madlib.get("suffixes", {}), int(pick["suffix"])) if int(pick["suffix"]) >= 0 else ""
	var palette: Array = tables.get("palette", [["#1b1b1b", "#ffffff"]])
	var scheme: Array = palette[int(pick["scheme"]) % palette.size()]
	return {"name": madlib_name(str(pick["place"]), word, suffix), "slogan": "", "bg": str(scheme[0]), "fg": str(scheme[1])}


## "PLACE WORD SUFFIX" in capitals, dropping the suffix and then the place to fit MAX_NAME.
static func madlib_name(place: String, word: String, suffix: String) -> String:
	for parts: Array in [[place, word, suffix], [place, word], [word]]:
		var name := " ".join(PackedStringArray(parts.filter(func(p: String) -> bool: return p != ""))).to_upper()
		if name.length() <= MAX_NAME:
			return name
	return word.to_upper().left(MAX_NAME)


## The place word of a street name ("Bank Street" -> "Bank", "Rue Principale" -> "Principale"),
## or the district when the bay names no street or nothing is left.
static func place_word(street: String, district: String) -> String:
	var kept := PackedStringArray()
	for w in street.replace(".", "").split(" ", false):
		if not STREET_WORDS.has(w.to_lower()):
			kept.append(w)
	var out := " ".join(kept)
	return out if out != "" else district


func _tone_word(by_tone: Dictionary, index: int) -> String:
	if by_tone.is_empty() or index < 0:
		return ""
	var key := str(ContentMode.mode().get("variant_key", ContentMode.current))
	var words: Array = by_tone.get(key, by_tone.get("fallback", []))
	return str(words[index % words.size()]) if not words.is_empty() else ""


func _weighted_kind(category: String, r: float) -> String:
	var w: Dictionary = tables.get("weights", {"parody": 0, "set": 0, "madlib": 1})
	var options := {"madlib": float(w.get("madlib", 1))}
	if _parodies.has(category):
		options["parody"] = float(w.get("parody", 0))
	if _sets.has(category):
		options["set"] = float(w.get("set", 0))
	return _weighted(options, ["parody", "set", "madlib"], r, "madlib")


func _weighted_form(category: String, r: float) -> String:
	var forms: Dictionary = tables.get("forms", {})
	return _weighted(forms.get(category, forms.get("default", {"fascia": 1})), Array(FORMS), r, "fascia")


static func _weighted(options: Dictionary, order: Array, r: float, fallback: String) -> String:
	var total := 0.0
	for k: String in order:
		total += maxf(0.0, float(options.get(k, 0.0)))
	if total <= 0.0:
		return fallback
	var at := r * total
	for k: String in order:
		at -= maxf(0.0, float(options.get(k, 0.0)))
		if at < 0.0:
			return k
	return fallback


## Moves a palette pick on until its background differs from every sign beside it.
func _avoid_neighbours(pick: Dictionary, bay: Dictionary, ends: Dictionary) -> void:
	var taken := {}
	for end in _ends(bay):
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				for item: Array in ends.get(_cell(end) + Vector2i(dx, dz), []):
					if (item[0] as Vector2).distance_to(end) <= NEIGHBOUR_M:
						taken[str(item[1]).to_lower()] = true
	var palette: Array = tables.get("palette", [])
	for step in palette.size():
		var k := (int(pick["scheme"]) + step) % palette.size()
		if not taken.has(str(palette[k][0]).to_lower()):
			pick["scheme"] = k
			pick["bg"] = str(palette[k][0])
			return


static func _ends(bay: Dictionary) -> Array[Vector2]:
	var a: Array = bay.get("a", [0, 0])
	var b: Array = bay.get("b", [0, 0])
	return [Vector2(float(a[0]), float(a[1])), Vector2(float(b[0]), float(b[1]))]


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / NEIGHBOUR_M), floori(p.y / NEIGHBOUR_M))
