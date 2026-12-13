class_name DialogueBox
extends PanelContainer
## A mission giver's lines, one at a time, along the bottom of the screen (add-story-pack).
## Accept (A, or interact) shows the next line and, on the last one, accepts the mission;
## cancel (B) closes it. Text only. The world keeps moving behind it.

signal accepted
signal closed

var lines: PackedStringArray = []
var index: int = 0

var _name: Label
var _line: Label
var _hint: Label
var _opened_frame: int = -1


const GROUP := "mission_dialogue"  # the pause menu leaves Escape to an open dialogue


func _ready() -> void:
	add_to_group(GROUP)
	visible = false
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -380.0
	offset_right = 380.0
	offset_top = -210.0
	offset_bottom = -90.0
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.86)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(16)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	add_child(box)
	_name = _label(18, Color(1.0, 0.82, 0.3))
	box.add_child(_name)
	_line = _label(24, Color.WHITE)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_line)
	_hint = _label(15, Color(0.75, 0.75, 0.8))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_hint)


static func _label(size: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	return l


func open(speaker: String, said: PackedStringArray) -> void:
	lines = said if not said.is_empty() else PackedStringArray(["..."])
	index = 0
	_name.text = speaker
	_name.visible = speaker != ""
	_opened_frame = Engine.get_process_frames()
	visible = true
	_show()


func _show() -> void:
	_line.text = lines[index]
	_hint.text = "A  accept   B  not now" if index == lines.size() - 1 else "A  next   B  not now"


## Moves on one line; on the last, accepts and closes.
func advance() -> void:
	if not visible:
		return
	if index < lines.size() - 1:
		index += 1
		_show()
		return
	visible = false
	accepted.emit()
	closed.emit()


func cancel() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or Engine.get_process_frames() == _opened_frame:
		return  # the press that opened it isn't also the first answer
	if event.is_action_pressed("ui_cancel"):
		cancel()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("interact"):
		advance()
		get_viewport().set_input_as_handled()
