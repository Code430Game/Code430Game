class_name PlayerHitHUD
extends Control
## Hit direction uses position and an outlined chevron. A rear hit gets a double chevron
## and an unknown direction gets a symmetric diamond.

const REFERENCE_HEIGHT := 800.0
const DIRECTION_OFFSET_PX := 218.0
const CHEVRON_HALF_WIDTH_PX := 22.0
const CHEVRON_HALF_HEIGHT_PX := 12.0
const REAR_GAP_PX := 15.0
const STROKE_PX := 5.0
const OUTLINE_PX := 11.0
const EDGES := {
	"front": Vector2.UP, "rear": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT
}
const EDGE_SHADER := preload("res://ui/hud/injury_edge.gdshader")

var direction: String = "unknown"
var remaining_s: float = 0.0
var duration_s: float
var fade_s: float
var injury_blend_s: float
var _injury_strength: float = 0.0
var _injury_edge: ColorRect


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_injury_edge = ColorRect.new()
	_injury_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var effect := ShaderMaterial.new()
	effect.shader = EDGE_SHADER
	_injury_edge.material = effect
	add_child(_injury_edge, false, Node.INTERNAL_MODE_FRONT)
	_injury_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_injury_edge.show_behind_parent = true
	_injury_edge.hide()


## Refreshes the indicator for this direction, replacing a previous hit.
func show_hit(sector: String) -> void:
	direction = sector
	remaining_s = duration_s
	queue_redraw()


## Clears the direction indicator immediately.
func clear_hit() -> void:
	remaining_s = 0.0
	queue_redraw()


## Starts blending in a tone's injury edge or clears it when injury cues are suspended.
func set_injury(active: bool, color: Color) -> void:
	var effect := _injury_edge.material as ShaderMaterial
	if not active:
		_injury_strength = 0.0
		effect.set_shader_parameter("strength", 0.0)
	else:
		effect.set_shader_parameter("edge_color", color)
	_injury_edge.visible = active


func _process(delta: float) -> void:
	if remaining_s > 0.0:
		remaining_s = maxf(0.0, remaining_s - delta)
		queue_redraw()
	if _injury_edge.visible and _injury_strength < 1.0:
		_injury_strength = move_toward(_injury_strength, 1.0, delta / injury_blend_s)
		(_injury_edge.material as ShaderMaterial).set_shader_parameter("strength", _injury_strength)


func _draw() -> void:
	if remaining_s <= 0.0:
		return
	var metric: float = maxf(1.0, size.y / REFERENCE_HEIGHT)
	var alpha: float = minf(1.0, remaining_s / fade_s)
	var outward: Vector2 = EDGES.get(direction, Vector2.UP)
	var centre: Vector2 = size * 0.5 + outward * DIRECTION_OFFSET_PX * metric
	var chevron := PackedVector2Array([
		Vector2(-CHEVRON_HALF_WIDTH_PX, CHEVRON_HALF_HEIGHT_PX),
		Vector2(0.0, -CHEVRON_HALF_HEIGHT_PX),
		Vector2(CHEVRON_HALF_WIDTH_PX, CHEVRON_HALF_HEIGHT_PX),
	])
	if direction == "unknown":
		chevron = PackedVector2Array([Vector2(-18, 0), Vector2(0, -16), Vector2(18, 0), Vector2(0, 16), Vector2(-18, 0)])
	var angle: float = Vector2.UP.angle_to(outward)
	var contours: Array[PackedVector2Array] = []
	var count: int = 2 if direction == "rear" else 1
	for index in range(count):
		var points := PackedVector2Array()
		for point: Vector2 in chevron:
			points.append(centre + point.rotated(angle) * metric + outward * index * REAR_GAP_PX * metric)
		contours.append(points)
	for points: PackedVector2Array in contours:
		draw_polyline(points, Color(0.025, 0.025, 0.035, alpha), OUTLINE_PX * metric, true)
	for points: PackedVector2Array in contours:
		draw_polyline(points, Color(1.0, 0.98, 0.87, alpha), STROKE_PX * metric, true)
