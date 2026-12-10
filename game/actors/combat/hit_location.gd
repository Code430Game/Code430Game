class_name HitLocation
extends RefCounted
## Where on the body a landed shot hits (add-hit-locations-and-cover 1.1-1.2): head, torso or legs,
## and how much that scales its damage. The player's shots hit a point, so the place comes from
## its height on the body; an NPC's landed shot (rolled by ShotOdds) picks a place by weight.

const CONFIG := preload("res://actors/combat/hit_locations.json")
const HEAD := "head"
const TORSO := "torso"
const LEGS := "legs"


## The place a hit at `point` lands on a body standing at `feet`, `height_m` tall.
static func of(feet: Vector3, point: Vector3, height_m: float) -> String:
	var share := (point.y - feet.y) / maxf(height_m, 0.1)
	if share >= float(CONFIG.data["head_from"]):
		return HEAD
	if share < float(CONFIG.data["legs_below"]):
		return LEGS
	return TORSO


## Whether a weapon's hits are scaled by where they land: shots are; punches, kicks and blades
## (melee) are not.
static func scales(w: Dictionary) -> bool:
	return str(w.get("mechanic", "")) != "melee" and not ["fist", "blade"].has(str(w.get("impact", ""))) and str(w.get("move", "")) != "kick"


## How much a hit at `place` scales its damage.
static func multiplier(place: String) -> float:
	return float((CONFIG.data["multiplier"] as Dictionary).get(place, 1.0))


## A place for an NPC's landed shot, by the configured weights; a better shot finds the head more.
static func pick(rng: RandomNumberGenerator, skill: float = 1.0) -> String:
	var w: Dictionary = CONFIG.data["npc_weights"]
	var head := float(w.get(HEAD, 0.08)) * clampf(skill, 0.5, 2.0)
	var torso := float(w.get(TORSO, 0.7))
	var legs := float(w.get(LEGS, 0.22))
	var roll := rng.randf() * (head + torso + legs)
	if roll < head:
		return HEAD
	if roll < head + torso:
		return TORSO
	return LEGS
