class_name CarMoves
extends RefCounted
## Getting in and out of a car, pulling someone out and being pulled out, as poses built in
## code like the walk, aim and kick (add-car-doors-and-pull-outs 2.1; the art kit's clips have no
## sitting, driving or door moves). A move is a timeline of keys: by `at` seconds the body is in
## `pose` and at `place` (a point in the car's frame: "outside" beside the door, "doorway",
## "seat", "dropped" a little further out), with `events` (open_door, close_door) at set times.
## CarMove plays a timeline on a rig.
##
## Pose convention (CharacterMesh): bones hang down and the body faces -Z, so a positive turn
## about X swings a limb forward (an arm at +1.57 points ahead, a thigh at +1.5 is level, as
## when sitting); a negative one on the spine leans the body forward.

const GET_IN := "get_in"
const GET_OUT := "get_out"
const PULL_OUT := "pull_out"  # the one pulling, at the door
const PULLED_OUT := "pulled_out"  # the one in the seat
const SEATED := "seated"


static func stand() -> Dictionary:
	return {}


## Reaching for the door handle with the near hand.
static func reach() -> Dictionary:
	return {
		"upper_arm_l": Quaternion(Vector3.RIGHT, 1.2),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.25),
		"spine": Quaternion(Vector3.RIGHT, -0.12),
	}


## Swinging the door open: the arm drawn back and out.
static func pull_door() -> Dictionary:
	return {
		"upper_arm_l": Quaternion(Vector3.BACK, 0.45) * Quaternion(Vector3.RIGHT, 0.7),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.5),
		"spine": Quaternion(Vector3.RIGHT, 0.05),
	}


## Ducking in under the roof, the leading leg lifted over the sill.
static func step_in() -> Dictionary:
	return {
		"spine": Quaternion(Vector3.RIGHT, -0.4),
		"head": Quaternion(Vector3.RIGHT, -0.25),
		"thigh_l": Quaternion(Vector3.RIGHT, 1.1),
		"shin_l": Quaternion(Vector3.RIGHT, -0.9),
		"upper_arm_l": Quaternion(Vector3.RIGHT, 0.6),
		"upper_arm_r": Quaternion(Vector3.RIGHT, 0.6),
	}


## At the wheel: sitting low with the legs out to the pedals (the kit cars are low; a tall driver
## sitting up would put their head through the roof), leaning back a little, hands forward.
static func seated() -> Dictionary:
	return {
		"spine": Quaternion(Vector3.RIGHT, 0.26),
		"head": Quaternion(Vector3.RIGHT, -0.18),
		# Thighs level and shins nearly straight: the seat is low, so legs angled down put the
		# feet through the floor.
		"thigh_l": Quaternion(Vector3.RIGHT, 1.55),
		"thigh_r": Quaternion(Vector3.RIGHT, 1.55),
		"shin_l": Quaternion(Vector3.RIGHT, -0.18),
		"shin_r": Quaternion(Vector3.RIGHT, -0.18),
		"upper_arm_l": Quaternion(Vector3.RIGHT, 1.05),
		"upper_arm_r": Quaternion(Vector3.RIGHT, 1.05),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.45),
		"forearm_r": Quaternion(Vector3.RIGHT, 0.45),
	}


## Both hands in, grabbing the driver.
static func grab() -> Dictionary:
	return {
		"upper_arm_l": Quaternion(Vector3.RIGHT, 1.4),
		"upper_arm_r": Quaternion(Vector3.RIGHT, 1.4),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.3),
		"forearm_r": Quaternion(Vector3.RIGHT, 0.3),
		"spine": Quaternion(Vector3.RIGHT, -0.3),
	}


## Hauling them out: leaning back, elbows bent.
static func haul() -> Dictionary:
	return {
		"upper_arm_l": Quaternion(Vector3.RIGHT, 0.9),
		"upper_arm_r": Quaternion(Vector3.RIGHT, 0.9),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.9),
		"forearm_r": Quaternion(Vector3.RIGHT, 0.9),
		"spine": Quaternion(Vector3.RIGHT, 0.28),
	}


## Being dragged out: thrown off balance, arms up.
static func dragged() -> Dictionary:
	return {
		"spine": Quaternion(Vector3.RIGHT, 0.35),
		"head": Quaternion(Vector3.RIGHT, 0.2),
		"upper_arm_l": Quaternion(Vector3.BACK, 0.6) * Quaternion(Vector3.RIGHT, 1.6),
		"upper_arm_r": Quaternion(Vector3.BACK, -0.6) * Quaternion(Vector3.RIGHT, 1.6),
		"forearm_l": Quaternion(Vector3.RIGHT, 0.4),
		"forearm_r": Quaternion(Vector3.RIGHT, 0.4),
		"thigh_l": Quaternion(Vector3.RIGHT, 0.6),
		"shin_l": Quaternion(Vector3.RIGHT, -0.5),
	}


## The keys of a move: [{at, pose, place, events}] in time order, the first at 0.
static func timeline(kind: String) -> Array:
	match kind:
		GET_IN:
			return [
				{"at": 0.0, "pose": stand(), "place": "outside"},
				{"at": 0.2, "pose": reach(), "place": "outside", "events": ["open_door"]},
				{"at": 0.4, "pose": pull_door(), "place": "outside"},
				{"at": 0.75, "pose": step_in(), "place": "doorway"},
				{"at": 0.9, "pose": seated(), "place": "seat", "events": ["close_door"]},
				{"at": 1.0, "pose": seated(), "place": "seat"},
			]
		GET_OUT:
			return [
				{"at": 0.0, "pose": seated(), "place": "seat", "events": ["open_door"]},
				{"at": 0.35, "pose": step_in(), "place": "doorway"},
				{"at": 0.6, "pose": stand(), "place": "outside", "events": ["close_door"]},
				{"at": 0.9, "pose": stand(), "place": "outside"},
			]
		PULL_OUT:
			return [
				{"at": 0.0, "pose": stand(), "place": "outside"},
				{"at": 0.25, "pose": reach(), "place": "outside", "events": ["open_door"]},
				{"at": 0.5, "pose": pull_door(), "place": "outside"},
				{"at": 0.75, "pose": grab(), "place": "outside"},
				{"at": 1.25, "pose": haul(), "place": "outside"},
				{"at": 1.5, "pose": stand(), "place": "outside"},
			]
		PULLED_OUT:
			return [
				{"at": 0.0, "pose": seated(), "place": "seat"},
				{"at": 0.75, "pose": seated(), "place": "seat"},
				{"at": 1.1, "pose": dragged(), "place": "doorway"},
				{"at": 1.5, "pose": dragged(), "place": "dropped"},
			]
		SEATED:
			return [{"at": 0.0, "pose": seated(), "place": "seat"}]
	return []


## How long a move takes (s).
static func duration(kind: String) -> float:
	var keys := timeline(kind)
	return float(keys[-1]["at"]) if not keys.is_empty() else 0.0


## Until when a move can still be called off (a pull-out, when the car speeds off first): the
## moment the hands are on the driver. After it, it plays out.
static func cancel_until(kind: String) -> float:
	return 0.75 if kind == PULL_OUT or kind == PULLED_OUT else 0.0


## The places of a move for one car door, in the car's frame: `box` is the door's
## (CarDoors.door_box), `seat` the driver's seat top (the hips), `hips_m` the body's hip height
## standing. Each place is where the body's origin goes (its feet when standing), and which
## way it faces (a yaw: 0 faces the car's front).
static func places(box: Dictionary, seat: Vector3, hips_m: float) -> Dictionary:
	var side := float(box["side"])
	var hinge: Vector3 = box["hinge"]
	var mid_z := (float(box["z0"]) + float(box["z1"])) * 0.5
	var facing_car := PI * 0.5 * side  # turned to face in through the door
	return {
		"outside": {"at": Vector3(hinge.x + side * 0.7, 0.0, mid_z + 0.15), "yaw": facing_car},
		"doorway": {"at": Vector3(hinge.x - side * 0.15, maxf(seat.y - hips_m, 0.0) * 0.5, mid_z), "yaw": facing_car * 0.5},
		"seat": {"at": Vector3(seat.x, seat.y - hips_m, seat.z), "yaw": 0.0},
		"dropped": {"at": Vector3(hinge.x + side * 1.4, 0.0, mid_z + 0.3), "yaw": facing_car},
	}
