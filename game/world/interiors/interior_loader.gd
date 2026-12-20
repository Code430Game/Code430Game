class_name InteriorLoader
extends Node
## Owns the one entered room for a district and moves its occupant between the two doors.

signal entered(door: InteriorDoors.Door)
signal left(door: InteriorDoors.Door)

const CONFIG := preload("res://world/interiors/interiors_config.json")

var _lowest_ground_y: float = INF
var _room: BackRoom
var _door: InteriorDoors.Door
var _occupant: Player


func _init(pack: MapPack) -> void:
	for chunk: Dictionary in pack.terrain_index.get("chunks", []):
		_lowest_ground_y = minf(_lowest_ground_y, float(chunk["min_y"]))


## Loads the door's kit and places the player inside. Returns false if entry is unavailable.
func enter(player: Player, door: InteriorDoors.Door) -> bool:
	if is_inside() or door == null or door.kit_id != BackRoom.KIT_ID or not is_finite(_lowest_ground_y):
		return false
	if not is_inside_tree() or not is_instance_valid(player) or not player.is_node_ready():
		return false
	var cfg: Dictionary = CONFIG.data["room"]
	_room = BackRoom.build(door.height_scale, door.kit_visual)
	var roof_y := _lowest_ground_y - float(cfg["depth_below_ground_m"])
	_room.position = Vector3(door.position.x,
		roof_y - _room.bounds.end.y - float(cfg["shell_thickness_m"]), door.position.z)
	add_child(_room)
	_door = door
	_occupant = player
	_place(player, _room.to_global(_room.spawn_point), _room.exit_facing)
	entered.emit(door)
	return true


## Returns the occupant to the street and releases the loaded room.
func leave(player: Player) -> bool:
	if not is_inside() or not is_instance_valid(player) or player != _occupant:
		return false
	var door := _door
	_place(player, door.standing_point, door.outward)
	_door = null
	_occupant = null
	remove_child(_room)
	_room.queue_free()
	_room = null
	left.emit(door)
	return true


## Returns whether the loader is holding an occupied room.
func is_inside() -> bool:
	return _door != null


## Returns the street door for the current room, or null when outside.
func current_door() -> InteriorDoors.Door:
	return _door


## Returns whether the room's occupant is within reach of its exit door.
func exit_in_reach(player: Player, reach: float) -> bool:
	return is_inside() and player == _occupant and player.global_position.distance_squared_to(
		_room.to_global(_room.exit_position)) <= reach * reach


static func _place(player: Player, at: Vector3, facing: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	player.reset_facing(atan2(-facing.x, -facing.z) - player.global_rotation.y)
	player.reset_physics_interpolation()
