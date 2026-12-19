class_name Scenario
extends RefCounted
## A trailer scenario (add-trailer-scenarios): where and when a scene happens, the goals its
## actors carry out with the game's own systems, and a camera track. The format is
## docs/scenario-format/scenario.schema.v1.json; `errors()` checks what the runner relies on.

const SCHEMA_VERSION := 1
## Every action the runner knows, with the keys each one needs.
const ACTIONS := {
	"wait": ["s"],
	"until": ["event"],
	"set_style": ["style"],
	"set_time": ["hour"],
	"place": ["actor", "at"],
	"turn": ["actor", "face"],
	"fly_route": ["points"],
	"drive_route": ["points"],
	"walk_to": ["actor"],
	"run_to": ["actor"],
	"camera_hold": [],
	"carry_item": ["mission", "actor"],
	"start_mission": ["mission"],
	"interact": ["actor"],
	"radio": ["station"],
	"radio_skip": [],
	"wanted": ["stars"],
	"place_officer": ["at"],
	"enter_vehicle": [],
	"exit_vehicle": [],
	"still": ["name"],
}
## Events `until` can wait for.
const EVENTS: PackedStringArray = ["busted", "route_done", "arrived"]
## Actors a step or the camera can name.
const ACTORS: PackedStringArray = ["player1", "player2", "car", "helicopter"]
## Actions that move a person: only a player role may carry them out.
const PLAYER_ACTIONS: PackedStringArray = ["walk_to", "run_to", "turn", "carry_item", "interact"]
## Routes that always move one vehicle, whatever actor they name.
const ROUTE_ACTORS := {"fly_route": "helicopter", "drive_route": "car"}

var data: Dictionary = {}
var path: String = ""


static func load_file(file: String) -> Scenario:
	var s := Scenario.new()
	s.path = file
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	s.data = parsed if parsed is Dictionary else {}
	return s


static func from_dict(d: Dictionary) -> Scenario:
	var s := Scenario.new()
	s.data = d
	return s


func id() -> String:
	return str(data.get("id", path.get_file().get_basename()))


## Command-line arguments for the testbed (where to start, time, weather, traffic...).
func args() -> PackedStringArray:
	return PackedStringArray(data.get("args", []))


## The styles this scenario is rendered in, one render each; empty when it switches style live.
func styles() -> PackedStringArray:
	return PackedStringArray(data.get("styles", []))


## Which of the cast the player is dressed as: "player1" or "player2".
func plays_as() -> String:
	return str(data.get("plays_as", "player1"))


func steps() -> Array:
	return data.get("steps", [])


func camera() -> Array:
	return data.get("camera", [])


## How long a render runs at most, in seconds of game time.
func length_s() -> float:
	return float(data.get("length_s", 30.0))


## What is wrong with the scenario; empty when the runner can play it.
func errors() -> PackedStringArray:
	var out := PackedStringArray()
	if int(data.get("schema_version", -1)) != SCHEMA_VERSION:
		out.append("schema_version must be %d" % SCHEMA_VERSION)
	if str(data.get("id", "")) == "":
		out.append("id is missing")
	if float(data.get("length_s", 0.0)) <= 0.0:
		out.append("length_s must be above 0")
	if not plays_as() in TrailerCast.ROLES:
		out.append("plays_as must be player1 or player2")
	for s in styles():
		if not s in ["clean", "gritty", "dystopia"]:
			out.append("unknown style %s" % s)
	var k := 0
	for step: Variant in steps():
		var at := "steps[%d]" % k
		k += 1
		if not step is Dictionary:
			out.append("%s: not an object" % at)
			continue
		var d := step as Dictionary
		var action := str(d.get("do", ""))
		if not ACTIONS.has(action):
			out.append("%s: unknown action %s" % [at, action])
			continue
		for key: String in ACTIONS[action]:
			if not d.has(key):
				out.append("%s: %s needs %s" % [at, action, key])
		if d.has("actor") and not str(d["actor"]) in ACTORS:
			out.append("%s: unknown actor %s" % [at, d["actor"]])
		if action == "until" and not str(d.get("event", "")) in EVENTS:
			out.append("%s: unknown event %s" % [at, d.get("event")])
		if action in ["walk_to", "run_to"] and not (d.has("to") or d.has("points")):
			out.append("%s: %s needs to or points" % [at, action])
		if action in ["walk_to", "run_to"] and d.has("points") and (d["points"] as Array).is_empty():
			out.append("%s: %s points is empty" % [at, action])
		if action in PLAYER_ACTIONS and d.has("actor") and not str(d["actor"]) in TrailerCast.ROLES:
			out.append("%s: %s moves a person (player1 or player2), not %s" % [at, action, d["actor"]])
		if ROUTE_ACTORS.has(action) and d.has("actor") and str(d["actor"]) != ROUTE_ACTORS[action]:
			out.append("%s: %s moves the %s, not %s" % [at, action, ROUTE_ACTORS[action], d["actor"]])
		for key in ["at", "to", "face"]:
			if d.has(key) and not is_point(d[key]):
				out.append("%s: %s must be [x, z] or [x, y, z]" % [at, key])
		if d.get("points") is Array:
			for p: Variant in d["points"]:
				if not is_point(p):
					out.append("%s: points must each be [x, z] or [x, y, z]" % at)
					break
		if action in ["fly_route", "drive_route"] and (d.get("points", []) as Array).size() < 2:
			out.append("%s: a route needs two points or more" % at)
	var last := -1.0
	k = 0
	for key: Variant in camera():
		var at := "camera[%d]" % k
		k += 1
		if not key is Dictionary:
			out.append("%s: not an object" % at)
			continue
		var c := key as Dictionary
		var t := float(c.get("t", -1.0))
		if t < last:
			out.append("%s: keys must be in time order" % at)
		last = t
		if not (c.has("pos") or c.has("follow") or c.has("orbit")):
			out.append("%s: needs pos, follow or orbit" % at)
		if not (c.has("look") or c.has("look_at") or c.has("orbit")):
			out.append("%s: needs look or look_at" % at)
		for name in ["follow", "look_at", "orbit"]:
			if c.has(name) and not str(c[name]) in ACTORS:
				out.append("%s: unknown actor %s" % [at, c[name]])
	return out


## [x, z] or [x, y, z] of numbers.
static func is_point(v: Variant) -> bool:
	if not v is Array or (v as Array).size() < 2 or (v as Array).size() > 3:
		return false
	for n: Variant in v:
		if not (n is float or n is int):
			return false
	return true


static func vec3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	if v is Array and (v as Array).size() == 2:
		return Vector3(float(v[0]), 0.0, float(v[1]))
	return fallback
