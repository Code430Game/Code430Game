class_name FacadeWindows
extends RefCounted
## Shared window profiles for the kit and the generated facade. Shader input is the
## building variant, a storey index and a bay index counted around the footprint.

const STYLES: JSON = preload("res://assets/buildings/kit/window_styles.json")
const SEED_COUNT := 10007
const PROFILE_COUNT := 14
const KIND_STRIDE := 16
const SHOP := 1
const DOOR := 2
const PANE_FLAG := 256


## Stable portion of the facade variant that also fits in the generated wall's UV2.
static func seed_key(variant: int) -> int:
	return posmod(variant, SEED_COUNT)


## Pack the per-window attributes in the MultiMesh custom data channels.
static func instance_data(variant: int, floor_index: int, bay: int, profile: int, kind: int = 0) -> Color:
	return Color(seed_key(variant), floor_index, bay, profile + kind * KIND_STRIDE)


## Write the same glass inputs in a permanent wall surface's vertex attributes.
static func add_pane(out: RoadMeshBuilder.ChunkTriangles, a: Vector3, b: Vector3, c: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, window: Color) -> void:
	var floor_index := int(window.g)
	var bay := int(window.b)
	# Mesh vertex colours are stored as four bytes, even when the input array uses floats.
	var grid := Color(float(floor_index & 255), float(floor_index >> 8),
		float(bay & 255), float(bay >> 8)) / 255.0
	out.add_triangle_uv(a, b, c, grid, ua, ub, uc, Vector2(PANE_FLAG + window.a, window.r))


## Pick a trim colour from the style's small shared palette.
static func trim_colour(style: String, variant: int) -> Color:
	var data: Dictionary = STYLES.data.get(style, STYLES.data["house"])
	var colours: Array = data["trim"]
	var colour := Color.html(colours[posmod(variant, colours.size())])
	var minimum := clampf(float(data.get("trim_min_luminance", 0.0)), 0.0, 1.0)
	var luminance := colour.get_luminance()
	return colour.lerp(Color.WHITE, (minimum - luminance) / (1.0 - luminance)) if luminance < minimum else colour


## Upload the cumulative probabilities shared by both facade shaders.
static func configure(material: ShaderMaterial) -> void:
	var cuts := PackedVector4Array()
	var tv := PackedFloat32Array()
	for profile: int in range(PROFILE_COUNT):
		var style: String = "house"
		for name: String in BuildingBuilder.FACADE_STYLES:
			if BuildingBuilder.FACADE_STYLES[name] == profile:
				style = name
				break
		var limits := _limits(style)
		cuts.append(Vector4(limits[0], limits[1], limits[2], limits[3]))
		tv.append(limits[4])
	material.set_shader_parameter("window_look_cuts", cuts)
	material.set_shader_parameter("window_tv_cut", tv)


## CPU reference for the unsigned hash and thresholds in facade_window_looks.gdshaderinc.
static func look_for(style: String, seed: int, floor_index: int, bay: int) -> int:
	var key := (seed * 31337 + floor_index * 17431 + bay * 8791) & 65535
	key = ((key ^ (key >> 8)) * 40503) & 65535
	key = ((key ^ (key >> 7)) * 32719) & 65535
	var roll := float(key ^ (key >> 8)) / 65536.0
	var limits := _limits(style)
	for look: int in range(limits.size()):
		if roll < limits[look]:
			return look
	return limits.size()


static func _limits(style: String) -> PackedFloat32Array:
	var data: Dictionary = STYLES.data.get(style, STYLES.data["house"])
	var weights: Array = data["looks"]
	var total := 0.0
	for weight: float in weights:
		total += weight
	var limits := PackedFloat32Array()
	var sum := 0.0
	for i: int in range(weights.size() - 1):
		sum += float(weights[i])
		limits.append(sum / total)
	return limits
