extends SceneTree
## Headless map survey, geometry pass (add-map-survey): writes one JSON line per hit.
## godot --headless --path game -s res://world/build/map_survey.gd -- <pack id> <out.jsonl> [x,z,radius]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <pack id> <out.jsonl> [x,z,radius]")
		quit(2)
		return
	var dir := PackLocator.find_pack(args[0])
	if dir == "":
		push_error("pack not found: %s (searched %s)" % [args[0], PackLocator.search_dirs()])
		quit(1)
		return
	var pack := MapPack.new()
	var t0 := Time.get_ticks_msec()
	if not pack.load(dir):
		quit(1)
		return
	var near := Vector3.ZERO
	if args.size() > 2:
		var f := args[2].split_floats(",")
		near = Vector3(f[0], f[1], f[2])
	var survey := GeometrySurvey.new(pack)
	var hits := survey.run(near)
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
