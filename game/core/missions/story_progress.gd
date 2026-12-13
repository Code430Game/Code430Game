class_name StoryProgress
extends RefCounted
## Which stories and missions are complete (add-story-pack), what is offered next, and the save
## in `user://progress.json`, keyed by pack id. A story is offered once every id its gate
## requires is complete; its missions are offered in order, each after the one before succeeds.
## In co-op the host's progress decides what is offered; guests don't change their own save.

signal story_completed(pack_id: String, story_id: String)

const PATH := "user://progress.json"

var path: String = PATH
var saving: bool = true  # false on a co-op guest
## Asked at every save as well: the testbed answers false while this player is a guest or joining.
var may_save: Callable = func() -> bool: return true
var done: Dictionary = {}  # pack id -> {"missions": {id: true}, "stories": {id: true}}


func load_saved() -> void:
	done = {}
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and parsed.get("packs") is Dictionary:
		for pack: String in parsed["packs"]:
			var entry: Variant = parsed["packs"][pack]
			if not (entry is Dictionary):
				continue
			done[pack] = {"missions": _id_set(entry.get("missions", [])), "stories": _id_set(entry.get("stories", []))}


func save() -> void:
	if not saving or not bool(may_save.call()):
		return
	var packs := {}
	for pack: String in done:
		packs[pack] = {"missions": (done[pack]["missions"] as Dictionary).keys(), "stories": (done[pack]["stories"] as Dictionary).keys()}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("StoryProgress: can't write %s" % path)
		return
	f.store_string(JSON.stringify({"schema_version": 1, "packs": packs}, "  "))


static func _id_set(list: Variant) -> Dictionary:
	var out := {}
	if list is Array:
		for v: Variant in list:
			out[str(v)] = true
	return out


func _entry(pack: String) -> Dictionary:
	if not done.has(pack):
		done[pack] = {"missions": {}, "stories": {}}
	return done[pack]


func mission_done(pack: String, id: String) -> bool:
	return done.has(pack) and (done[pack]["missions"] as Dictionary).has(id)


func story_done(pack: String, id: String) -> bool:
	return done.has(pack) and (done[pack]["stories"] as Dictionary).has(id)


## A gate's id is met when a story or mission by that id is complete in this pack or, for an id
## this pack doesn't define (`local` false), in one of its declared dependencies (`deps`, pack
## ids). A local id is never met by a dependency's story or mission of the same name.
func gate_met(pack: String, id: String, deps: Array = [], local: bool = false) -> bool:
	for p: Variant in ([pack] if local else [pack] + deps):
		if story_done(str(p), id) or mission_done(str(p), id):
			return true
	return false


## The missions to place now: one per open story, {pack_id, story_id, mission_id}. `stories` are
## registry items (each with `pack_id`). `deps_of` gives a pack's declared dependency ids.
func offered(stories: Array, deps_of: Callable = func(_p: String) -> Array: return []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var local := {}  # pack -> {id: true}: the story and mission ids each pack defines
	for st: Variant in stories:
		if st is Dictionary:
			var ids: Dictionary = local.get_or_add(str(st.get("pack_id", "")), {})
			ids[str(st.get("id", ""))] = true
			for mid: Variant in st.get("missions", []):
				ids[str(mid)] = true
	for st: Variant in stories:
		if not (st is Dictionary):
			continue
		var pack := str(st.get("pack_id", ""))
		var sid := str(st.get("id", ""))
		if story_done(pack, sid):
			continue
		var open := true
		for r: Variant in (st.get("gates", {}) as Dictionary).get("requires", []):
			if not gate_met(pack, str(r), deps_of.call(pack), (local[pack] as Dictionary).has(str(r))):
				open = false
		if not open:
			continue
		for mid: Variant in st.get("missions", []):
			if not mission_done(pack, str(mid)):
				out.append({"pack_id": pack, "story_id": sid, "mission_id": str(mid)})
				break
	return out


## Marks a mission complete and saves. Returns the story it completed, or "".
func complete_mission(pack: String, mission_id: String, stories: Array) -> String:
	_entry(pack)["missions"][mission_id] = true
	var completed := ""
	for st: Variant in stories:
		if not (st is Dictionary) or str(st.get("pack_id", "")) != pack:
			continue
		var list: Array = st.get("missions", [])
		if not list.has(mission_id):
			continue
		var all := true
		for mid: Variant in list:
			if not mission_done(pack, str(mid)):
				all = false
		if all and not story_done(pack, str(st.get("id", ""))):
			completed = str(st.get("id", ""))
			_entry(pack)["stories"][completed] = true
	save()
	if completed != "":
		story_completed.emit(pack, completed)
	return completed
