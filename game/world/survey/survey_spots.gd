class_name SurveySpots
extends RefCounted
## A map survey's spots in the game (add-map-survey, Tester options): places for the map
## legend's Map problems kinds, with Go to, and coloured posts in the world. The spots come from
## a summary.json that scripts/map-survey.sh wrote: `--survey=<path>`, else
## user://survey/<pack>.json (copied onto a Deck), else the newest run under build/survey/.

const MARKER_H_M := 4.0
const MARKER_R_M := 0.18
const VISIBLE_TO_M := 250.0
## Which legend kind (and colour) each spot type falls under.
const GROUPS := {
	"hole": "survey_stop", "fall": "survey_stop", "stuck": "survey_stop", "flip": "survey_stop",
	"walk stuck": "survey_stop", "walk fall": "survey_stop",
	"damage": "survey_hurt", "obstacle": "survey_hurt", "ledge": "survey_hurt", "wheel trap": "survey_hurt",
	"off road": "survey_hurt",
}


## The summary for `pack_dir_name` ("ottawa-centretown"): `path` if given, else the copy in
## user://survey/, else the newest run in build/survey/ beside the project. [] when none.
static func load_spots(pack_dir_name: String, path: String = "") -> Array:
	var candidates: Array[String] = []
	if path != "":
		candidates.append(path)
	candidates.append("user://survey/%s.json" % pack_dir_name)
	var runs := ProjectSettings.globalize_path("res://").path_join("../build/survey").path_join(pack_dir_name)
	var d := DirAccess.open(runs)
	if d != null:
		var names := Array(d.get_directories())
		names.sort()
		names.reverse()
		for n: String in names:
			candidates.append(runs.path_join(n).path_join("summary.json"))
	for c in candidates:
		if FileAccess.file_exists(c):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(c))
			if parsed is Dictionary and (parsed as Dictionary).get("spots") is Array:
				print("survey: %d spots from %s" % [(parsed["spots"] as Array).size(), c])
				return parsed["spots"]
	return []


static func group(type: String) -> String:
	return GROUPS.get(type, "survey_rough")


## One legend place per spot: kind by group, named by its type and size, at its street.
static func to_places(spots: Array) -> Array[Services.Place]:
	var out: Array[Services.Place] = []
	for i in range(spots.size()):
		var s: Dictionary = spots[i]
		var p := Services.Place.new()
		p.id = "survey:%d" % i
		p.kind = group(str(s.get("type", "")))
		p.name = "#%d %s %.2f%s" % [i + 1, str(s.get("type", "")).capitalize(), float(s.get("value", 0.0)),
			" (%d hits)" % int(s["count"]) if int(s.get("count", 1)) > 1 else ""]
		p.address = "%s · %s" % [str(s.get("name", "")), str(s.get("struck", ""))]
		p.at = Vector3(float(s.get("x", 0.0)), float(s.get("y", 0.0)), float(s.get("z", 0.0)))
		out.append(p)
	return out


## Unshaded posts at every spot, one MultiMesh per group colour.
static func markers(spots: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "survey_markers"
	var by_group := {}
	for s: Dictionary in spots:
		var g := group(str(s.get("type", "")))
		if not by_group.has(g):
			by_group[g] = []
		(by_group[g] as Array).append(s)
	for g: String in by_group:
		var mesh := CylinderMesh.new()
		mesh.top_radius = MARKER_R_M
		mesh.bottom_radius = MARKER_R_M
		mesh.height = MARKER_H_M
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = PlaceIcons.color(g)
		mesh.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		var list: Array = by_group[g]
		mm.instance_count = list.size()
		for i in range(list.size()):
			var s: Dictionary = list[i]
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(float(s["x"]), float(s["y"]) + MARKER_H_M * 0.5, float(s["z"]))))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = g
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = VISIBLE_TO_M
		root.add_child(mmi)
	return root
