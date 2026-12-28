extends SceneTree
## Headless map survey, geometry pass (add-map-survey): writes one JSON line per hit.
## godot --headless --path game -s res://world/build/map_survey.gd -- <pack id> <out.jsonl> [x,z,radius]
## The game's classes are loaded by path once the autoloads exist: naming one here compiles it
## before Settings and ContentMode do, and the buildings then fail to build.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var locator: Script = load("res://world/packs/pack_locator.gd")
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <pack id> <out.jsonl> [x,z,radius]")
		quit(2)
		return
	var dir: String = locator.find_pack(args[0])
	if dir == "":
		push_error("pack not found: %s (searched %s)" % [args[0], locator.search_dirs()])
		quit(1)
		return
	var pack: RefCounted = load("res://world/packs/map_pack.gd").new()
	var t0 := Time.get_ticks_msec()
	if not pack.load(dir):
		quit(1)
		return
	var near := Vector3.ZERO
	if args.size() > 2:
		var f := args[2].split_floats(",", false)
		if f.size() != 3 or not (is_finite(f[0]) and is_finite(f[1]) and is_finite(f[2])) or f[2] <= 0.0:
			push_error("--near needs x,z,radius (three numbers, radius above 0), got %s" % args[2])
			quit(2)
			return
		near = Vector3(f[0], f[1], f[2])
	var survey: RefCounted = load("res://world/survey/geometry_survey.gd").new(pack)
	var hits: Array = survey.run(near)
	var out := FileAccess.open(args[1], FileAccess.WRITE)
	if out == null:
		push_error("can't write %s" % args[1])
		quit(1)
		return
	for h in hits:
		h["pass"] = "geometry"
		out.store_line(JSON.stringify(h))
	out.close()
	survey.counts["seconds"] = (Time.get_ticks_msec() - t0) / 1000.0
	print("survey: ", JSON.stringify(survey.counts))
	quit(0)
