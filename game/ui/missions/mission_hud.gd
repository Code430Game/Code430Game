class_name MissionHud
extends Control
## The active mission's objective and countdown (top centre) and its outcome line
## (add-story-pack).

var _objective: Label
var _countdown: Label
var _flash: Label
var _flash_id: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective = _label(22, Color.WHITE, Vector2(-360, 58))
	_countdown = _label(26, Color(1.0, 0.82, 0.3), Vector2(-360, 90))
	_flash = _label(30, Color(1.0, 0.82, 0.3), Vector2(-360, 150))
	for l in [_objective, _countdown, _flash]:
		l.visible = false


func _label(size: int, colour: Color, at: Vector2) -> Label:
	var l := Label.new()
	l.anchor_left = 0.5
	l.anchor_right = 0.5
	l.offset_left = at.x
	l.offset_right = at.x + 720.0
	l.offset_top = at.y
	l.offset_bottom = at.y + 34.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_shadow_color", Color.BLACK)
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func show_objective(text: String) -> void:
	_objective.text = text
	_objective.visible = text != ""


func objective_text() -> String:
	return _objective.text if _objective.visible else ""


## Seconds left, or a negative number for no countdown.
func show_countdown(seconds: float) -> void:
	_countdown.visible = seconds >= 0.0
	if _countdown.visible:
		var s := int(ceil(seconds))
		_countdown.text = "%d:%02d" % [s / 60, s % 60]


func flash(text: String, seconds: float) -> void:
	_flash.text = text
	_flash.visible = true
	_flash_id += 1
	var mine := _flash_id
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if mine == _flash_id:
			_flash.visible = false)


func flash_text() -> String:
	return _flash.text if _flash.visible else ""
