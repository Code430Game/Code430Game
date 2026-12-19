class_name InteriorDoors
extends RefCounted
## Door selection uses one random draw per vacant bay so other bays cannot affect the draw.

const CONFIG := preload("res://world/interiors/interiors_config.json")
# Bay endpoints and the building footprint are rounded independently in the pack.
const BAY_POSITION_SLACK_M := 0.02
## An entrance on another wall of the building is not this bay's door.
const BAY_FACING_MIN_COS := 0.99

## One street entrance and the point the player returns to outside it.
class Door:
	extends RefCounted
	var bay_id: String
	var kit_id: String
	var position: Vector3
	var outward: Vector3
	var standing_point: Vector3
	var height_scale: float = 1.0
	var kit_visual: FacadeTiler.DoorAssembly

var doors: Array[Door] = []
var reach_m: float = float(CONFIG.data["door_reach_m"])


## Builds the door list for a loaded pack, optionally overriding its configured vacant share.
func setup(pack: MapPack, share: float = NAN) -> void:
	var cfg: Dictionary = CONFIG.data
	var signs_cfg := ShopSigns.config()
	var vacant_share := float(cfg["vacant_share"]) if is_nan(share) else clampf(share, 0.0, 1.0)
	var buildings_by_id: Dictionary[String, BuildingBuilder.Building] = {}
	for building in pack.buildings:
		buildings_by_id[building.id] = building
	doors.clear()
	var kit_candidates: Dictionary[Door, BuildingBuilder.Building] = {}
	var lowest: Door = null
	var lowest_seed: int = 0
	var rng := RandomNumberGenerator.new()
	for bay: Dictionary in pack.storefronts:
		if bay["kind"] != "vacant":
			continue
		var building: BuildingBuilder.Building = buildings_by_id.get(str(bay["building"]))
		var face := ShopSigns.bay_face(bay, building)
		if face == null:
			continue
		var door := Door.new()
		door.bay_id = str(bay["id"])
		door.kit_id = BackRoom.KIT_ID
		door.position = face.transform.origin
		door.outward = face.transform.basis.z
		if building.entrance != null:
			var entrance := building.entrance
			var position := Vector3(entrance.point.x, building.ground_y, entrance.point.y)
			var delta := position - door.position
			var outward := Vector3(entrance.outward.x, 0.0, entrance.outward.y)
			if (outward.dot(door.outward) >= BAY_FACING_MIN_COS
					and absf(delta.dot(door.outward)) <= BAY_POSITION_SLACK_M
					and absf(delta.dot(face.transform.basis.x)) <= face.width_m * 0.5 + BAY_POSITION_SLACK_M):
				door.position = position
				door.outward = outward
				kit_candidates[door] = building
		door.height_scale = InteriorDoorMesh.height_scale_below(ShopSigns.fascia_bottom_m(building.height_m, signs_cfg))
		door.standing_point = door.position + door.outward * float(cfg["standing_offset_m"])
		var ground := pack.ground_height(door.standing_point.x, door.standing_point.z)
		if is_finite(ground):
			door.standing_point.y = ground
		var seed_value := int(bay["seed"])
		if lowest == null or seed_value < lowest_seed or (seed_value == lowest_seed and door.bay_id < lowest.bay_id):
			lowest = door
			lowest_seed = seed_value
		rng.seed = seed_value
		if vacant_share >= 1.0 or rng.randf() < vacant_share:
			doors.append(door)
	if doors.is_empty() and lowest != null:
		doors.append(lowest)
	for door: Door in doors:
		if kit_candidates.has(door):
			door.kit_visual = pack.facade_entrance(kit_candidates[door])
	doors.sort_custom(func(a: Door, b: Door) -> bool: return a.bay_id < b.bay_id)


## Adds the pack's door visuals to the world when the district is loaded.
func add_meshes(world: Node3D) -> void:
	for i in doors.size():
		var door := doors[i]
		if door.kit_visual != null:
			continue
		var mesh := InteriorDoorMesh.build(door.position, door.outward, door.height_scale)
		mesh.name = "InteriorDoor%d" % i
		world.add_child(mesh)


## Returns the closest facade door within reach, or null when none is close enough.
func nearest(position: Vector3, reach: float) -> Door:
	var closest: Door = null
	var best_distance := reach * reach
	for door in doors:
		var distance := position.distance_squared_to(door.position)
		if distance <= best_distance and (closest == null or distance < best_distance):
			closest = door
			best_distance = distance
	return closest
