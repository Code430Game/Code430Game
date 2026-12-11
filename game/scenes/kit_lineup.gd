extends Node3D
## Groups the facade pieces by family for a single orthographic screenshot.

const FAMILIES := ["brick", "brick_pale", "metal", "trim"]
const COLUMNS := 8
const COLUMN_M := 5.6
const ROW_M := 5.2
const FAMILY_GAP_M := 0.8
const LABEL_PIXEL_M := 0.011
const LABEL_WIDTH_M := COLUMN_M - 0.4
const LABEL_HEIGHT_M := 0.66
const CAMERA_OFFSET := Vector3(0, 13, 44)

@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	var top: float = 0.0
	for family: String in FAMILIES:
		var names := KitPieces.names("", family)
		_label(family.replace("_", " ").capitalize(), Vector3(0, top - 0.2, 0), 66)
		for i: int in range(names.size()):
			var piece := KitPieces.get_piece(names[i])
			if piece == null:
				continue
			var center_x: float = (i % COLUMNS + 0.5) * COLUMN_M
			var y: float = top - (floori(float(i) / COLUMNS) + 1) * ROW_M
			var instance := MeshInstance3D.new()
			instance.mesh = piece.mesh
			instance.position = Vector3(center_x - piece.dims.x * 0.5, y, 0)
			add_child(instance)
			_label(piece.name, Vector3(center_x, y - LABEL_HEIGHT_M, 0), 38)
		top -= ceili(float(names.size()) / COLUMNS) * ROW_M + FAMILY_GAP_M

	var center := Vector3(COLUMNS * COLUMN_M * 0.5, top * 0.5, -0.5)
	_camera.position = center + CAMERA_OFFSET
	_camera.look_at(center)
	var aspect: float = get_viewport().get_visible_rect().size.aspect()
	_camera.size = maxf(-top + 2.0, (COLUMNS * COLUMN_M + 2.0) / aspect)


func _label(text: String, at: Vector3, font_size: int) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.pixel_size = LABEL_PIXEL_M
	label.font_size = font_size
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if at.x == 0:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		var text_width := ThemeDB.fallback_font.get_string_size(
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		label.pixel_size = minf(LABEL_PIXEL_M, LABEL_WIDTH_M / text_width)
	add_child(label)
