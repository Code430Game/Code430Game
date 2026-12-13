class_name MissionWorld
extends RefCounted
## What the mission logic sees of the world on one tick (add-story-pack): filled by the runner
## from the players, police, factions and traffic, or by a test by hand. Keyed by peer id.

var positions: Dictionary = {}  # peer -> Vector3 (the controlled body)
var driving: Dictionary = {}  # peer -> bool
var stars: Dictionary = {}  # peer -> int wanted level
var heat: Dictionary = {}  # peer -> float gang heat (0 when none)
var caught: Array[int] = []  # peers busted or downed on this tick
var tripped: Dictionary = {}  # peer -> Vector3: tripped by a cat on this tick; where their item lands
var interacting: Array[int] = []  # peers who pressed interact on this tick
var traffic: Dictionary = {}  # agent id -> Vector3, for `follow`
var traffic_kind: Dictionary = {}  # agent id -> vehicle id ("bus", ...), for a `follow` target
var in_turf: Callable = func(_p: Vector3) -> bool: return false


func peers() -> Array:
	return positions.keys()


func pos(peer: int) -> Vector3:
	return positions.get(peer, Vector3.INF)
