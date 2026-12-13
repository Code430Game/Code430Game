class_name StoryCard
extends PanelContainer
## The full-width "Story complete" card (add-story-pack), shown for a few seconds.

var _title: Label
var _shown: int = 0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER)
	anchor_left = 0.0
	anchor_right = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = -70.0
	offset_bottom = 70.0
	grow_vertical = Control.GROW_DIRECTION_BOTH  # a wrapped title grows it both ways
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.02, 0.04, 0.82)
	style.set_content_margin_all(18)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(box)
	var head := Label.new()
	head.text = "STORY COMPLETE"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	box.add_child(head)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 54)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # a long title wraps inside the card
	_title.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(_title)


func show_story(title: String, seconds: float) -> void:
	_title.text = title
	visible = true
	_shown += 1
	var mine := _shown
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if mine == _shown:
			visible = false)


func title() -> String:
	return _title.text if visible else ""
