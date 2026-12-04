class_name PlayerHitHUD
extends Control
## Hit direction uses position and an outlined chevron. A rear hit gets a double chevron
## and an unknown direction gets a symmetric diamond.

const REFERENCE_HEIGHT := 800.0
const DIRECTION_OFFSET_PX := 218.0
const GLYPH_MARGIN_PX := 38.0
const EDGES := {
	"front": Vector2.UP, "rear": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT
}
const GLYPH_SHADER := preload("res://ui/hud/hit_glyphs.gdshader")
const EDGE_SHADER := preload("res://ui/hud/injury_edge.gdshader")

var direction: String = "unknown"
var remaining_s: float = 0.0
var confirm_remaining_s: float = 0.0
var confirm_center: Vector2
var _confirm_duration_s: float
var duration_s: float
var fade_s: float
var injury_blend_s: float
var _injury_strength: float = 0.0
var _injury_edge: ColorRect


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var glyphs := ShaderMaterial.new()
	glyphs.shader = GLYPH_SHADER
	material = glyphs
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


## Refreshes the shooter cross independently of the victim cue and the aim dot.
func show_confirm(seconds: float) -> void:
	_confirm_duration_s = seconds
	confirm_remaining_s = seconds
	queue_redraw()


## Clears the shooter confirmation immediately.
func clear_confirm() -> void:
	confirm_remaining_s = 0.0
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
	if confirm_remaining_s > 0.0:
		confirm_remaining_s = maxf(0.0, confirm_remaining_s - delta)
		queue_redraw()
	if _injury_edge.visible and _injury_strength < 1.0:
		_injury_strength = move_toward(_injury_strength, 1.0, delta / injury_blend_s)
		(_injury_edge.material as ShaderMaterial).set_shader_parameter("strength", _injury_strength)


func _draw() -> void:
	if remaining_s <= 0.0 and confirm_remaining_s <= 0.0:
		return
	var metric: float = maxf(1.0, size.y / REFERENCE_HEIGHT)
	var outward: Vector2 = EDGES.get(direction, Vector2.UP)
	var centre: Vector2 = size * 0.5 + outward * DIRECTION_OFFSET_PX * metric
	var params: ShaderMaterial = material
	params.set_shader_parameter(&"metric", metric)
	params.set_shader_parameter(&"direction_center", centre)
	params.set_shader_parameter(&"outward", outward)
	params.set_shader_parameter(&"direction_alpha", minf(1.0, remaining_s / fade_s))
	params.set_shader_parameter(&"rear", direction == "rear")
	params.set_shader_parameter(&"unknown", direction == "unknown")
	params.set_shader_parameter(&"confirm_center", confirm_center)
	params.set_shader_parameter(&"confirm_alpha", confirm_remaining_s / maxf(_confirm_duration_s, 0.001))
	var margin: Vector2 = Vector2.ONE * GLYPH_MARGIN_PX * metric
	var bounds: Rect2 = Rect2(centre - margin, margin * 2.0)
	if confirm_remaining_s > 0.0:
		var cross: Rect2 = Rect2(confirm_center - margin, margin * 2.0)
		bounds = bounds.merge(cross) if remaining_s > 0.0 else cross
	draw_rect(bounds, Color.WHITE)
