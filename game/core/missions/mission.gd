class_name Mission
extends RefCounted
## A mission from a story pack's missions file (add-story-pack): the giver, the ordered typed
## objectives and the fail conditions. Texts come from the variant the active tone picks, so
## nothing here reads mode ids. Positions are local metres (x east, z south).

const STEP_TYPES: PackedStringArray = ["go_to", "enter_vehicle", "follow", "deliver", "survive_until", "grab", "escape"]

var id: String = ""
var pack_id: String = ""
var data: Dictionary = {}
var objectives: Array[Dictionary] = []
var deadline_s: float = 0.0  # 0: none
var abandon_radius_m: float = 0.0  # 0: never abandoned


static func from_dict(d: Dictionary, pack: String = "") -> Mission:
	var m := Mission.new()
	m.data = d
	m.id = str(d.get("id", ""))
	m.pack_id = pack if pack != "" else str(d.get("pack_id", ""))
	for o: Variant in d.get("objectives", []):
		if o is Dictionary and STEP_TYPES.has(str(o.get("type", ""))):
			m.objectives.append(o)
	if m.objectives.is_empty():
		push_warning("Mission %s: no usable objectives; it is not offered" % m.key())
	var fail: Dictionary = d.get("fail", {})
	m.deadline_s = float(fail.get("deadline_s", 0.0))
	m.abandon_radius_m = float(fail.get("abandon_radius_m", 0.0))
	return m


## "pack:id", unique across packs.
func key() -> String:
	return "%s:%s" % [pack_id, id]


func giver() -> Dictionary:
	return data.get("giver", {})


func giver_xz() -> Vector2:
	var g := giver()
	return Vector2(float(g.get("x", 0.0)), float(g.get("z", 0.0)))


func item_model() -> String:
	return str((data.get("item", {}) as Dictionary).get("model", ""))


## The index of the first `grab` step, or -1: before it nobody holds the item.
func grab_index() -> int:
	for i in range(objectives.size()):
		if objectives[i].get("type") == "grab":
			return i
	return -1


## The objective's place, or Vector2.INF for steps without one.
func target(i: int) -> Vector2:
	if i < 0 or i >= objectives.size():
		return Vector2.INF
	var o := objectives[i]
	if not (o.has("x") and o.has("z")):
		return Vector2.INF
	return Vector2(float(o["x"]), float(o["z"]))


func shows_marker(i: int) -> bool:
	return i >= 0 and i < objectives.size() and bool(objectives[i].get("marker", true)) and target(i) != Vector2.INF


# --- texts from the active tone's variant ---

func variant() -> Dictionary:
	return ContentMode.allowed_variant(data)


func available() -> bool:
	return not objectives.is_empty() and not variant().is_empty()


func title() -> String:
	return str(variant().get("title", id))


func giver_name() -> String:
	return str(variant().get("giver_name", ""))


func lines() -> PackedStringArray:
	var out := PackedStringArray()
	for l: Variant in variant().get("giver_lines", []):
		out.append(str(l))
	return out


func objective_text(i: int) -> String:
	if i < 0 or i >= objectives.size():
		return ""
	return str((variant().get("objectives", {}) as Dictionary).get(str(objectives[i].get("id", "")), ""))


func item_name() -> String:
	return str(variant().get("item", ""))


func success_text() -> String:
	return str(variant().get("success", "Mission complete."))


func failure_text() -> String:
	return str(variant().get("failure", "Mission failed."))
