class_name SharedPacks
extends RefCounted
## One loaded copy of each map pack for the whole gdUnit run. Centretown takes about 7 s to
## load and dozens of tests read it, so loading it once saves minutes per run.
##
## Only for tests that read the pack. Nothing in the game writes to a loaded MapPack, but a
## test that changes one (its fields, graph, lots or chunk tables) must load its own copy
## with MapPack.new(), or it would leak into every later test.

static var _packs: Dictionary = {}  # pack id -> MapPack


## The loaded pack, or null when it cannot be found or loaded (the caller asserts on it).
static func get_pack(id: String) -> MapPack:
	if not _packs.has(id):
		var dir := PackLocator.find_pack(id)
		if dir.is_empty():
			return null
		var pack := MapPack.new()
		if not pack.load(dir):
			return null
		_packs[id] = pack
	return _packs[id]
