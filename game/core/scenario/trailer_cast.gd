class_name TrailerCast
extends RefCounted
## The trailer's two player characters per game version (add-trailer-scenarios). Every cast
## shows both sexes: one male (body A) and one female (body B). A version without a cast is
## picked at random, seeded from the version so a re-render gets the same pair, and redrawn
## while a character would share their outfit or hair colour with the same-sex character of
## either of the last two versions, or their skin tone with the last version's. The cast list
## (trailer/cast.json) is the record of who was used.

const SCHEMA_VERSION := 1
const MAX_DRAWS := 2000
const ROLES: PackedStringArray = ["player1", "player2"]


## "0.10.2" sorts after "0.9.0".
static func version_less(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in range(maxi(pa.size(), pb.size())):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x < y
	return false


## The casts before `version`, newest first.
static func earlier(casts: Dictionary, version: String) -> Array:
	var keys: Array = casts.keys().filter(func(v: Variant) -> bool: return version_less(str(v), version))
	keys.sort_custom(func(x: Variant, y: Variant) -> bool: return version_less(str(y), str(x)))
	return keys.map(func(v: Variant) -> Dictionary: return casts[v])


## What is wrong with one version's cast; empty when it has one male and one female.
static func errors(cast: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var bodies := []
	for role in ROLES:
		if not cast.get(role) is Dictionary:
			out.append("%s is missing" % role)
			continue
		bodies.append(int((cast[role] as Dictionary).get("body", -1)))
	if out.is_empty() and not (bodies.has(0) and bodies.has(1)):
		out.append("a cast needs one male (body A) and one female (body B)")
	return out


## The character of one body in a cast, or {}.
static func of_body(cast: Dictionary, body: int) -> Dictionary:
	for role in ROLES:
		var p: Variant = cast.get(role)
		if p is Dictionary and int((p as Dictionary).get("body", -1)) == body:
			return p
	return {}


## Whether `p` repeats what viewers would remember from the earlier casts (newest first).
static func repeats(p: Dictionary, before: Array) -> bool:
	var body := int(p["body"])
	for k in range(mini(before.size(), 2)):
		var o := of_body(before[k], body)
		if o.is_empty():
			continue
		if int(o.get("outfit", -1)) == int(p.get("outfit", -2)) or int(o.get("hair_colour", -1)) == int(p.get("hair_colour", -2)):
			return true
		if k == 0 and int(o.get("skin", -1)) == int(p.get("skin", -2)):
			return true
	return false


## A new cast for `version`, given the casts already made (version -> cast).
static func pick(version: String, casts: Dictionary) -> Dictionary:
	var before := earlier(casts, version)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("trailer-cast-" + version)
	var people := {}
	for body in [0, 1]:
		var fallback := {}
		for draw in range(MAX_DRAWS):
			var p := CharacterProfile.random(rng)
			if int(p["body"]) != body:
				continue
			if fallback.is_empty():
				fallback = p
			if not repeats(p, before):
				people[body] = p
				break
		if not people.has(body):
			people[body] = fallback  # no fresh look left: the first draw of that body
	# Who plays which part is a coin toss too.
	var male_first := rng.randf() < 0.5
	return {"player1": people[0] if male_first else people[1], "player2": people[1] if male_first else people[0]}


## The cast list file: {"schema_version": 1, "casts": {version: cast}}.
static func load_list(file: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not parsed is Dictionary:
		return {}
	# JSON numbers come back as floats: each character goes through the profile's own clean-up.
	var casts: Dictionary = (parsed as Dictionary).get("casts", {})
	for v: String in casts:
		for role in ROLES:
			if (casts[v] as Dictionary).get(role) is Dictionary:
				casts[v][role] = CharacterProfile.normalise(casts[v][role])
	return casts


static func save_list(file: String, casts: Dictionary) -> Error:
	var keys: Array = casts.keys()
	keys.sort_custom(func(x: Variant, y: Variant) -> bool: return version_less(str(x), str(y)))
	var ordered := {}
	for k: Variant in keys:
		ordered[k] = casts[k]
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "casts": ordered}, "  ") + "\n")
	f.close()
	return OK


## The cast for `version` from the list at `file`, picked and written there when missing.
## {} (with an error pushed) when the list's cast for it breaks the rule.
static func for_version(file: String, version: String) -> Dictionary:
	# A list that exists but does not read (a bad hand edit) is never overwritten: picking from
	# an empty history and saving would throw every earlier cast away.
	if FileAccess.file_exists(file) and not JSON.parse_string(FileAccess.get_file_as_string(file)) is Dictionary:
		push_error("trailer cast list %s does not read as JSON; fix it (git restore) before casting %s" % [file, version])
		return {}
	var casts := load_list(file)
	if not casts.has(version):
		casts[version] = pick(version, casts)
		var saved := save_list(file, casts)
		if saved != OK:
			push_error("trailer cast list %s not written (%s): %s not recorded" % [file, error_string(saved), version])
			return {}
	var cast: Dictionary = casts[version]
	var e := errors(cast)
	if not e.is_empty():
		push_error("trailer cast %s: %s" % [version, "; ".join(e)])
		return {}
	return cast
