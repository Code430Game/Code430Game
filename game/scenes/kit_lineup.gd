extends Node3D
## Shows the facade pieces by family and one assembled building per style.

const FAMILIES := ["brick", "brick_pale", "metal", "trim"]
const COLUMNS := 8
const COLUMN_M := 5.6
const ROW_M := 5.2
const FAMILY_GAP_M := 0.8
const LABEL_PIXEL_M := 0.011
const LABEL_WIDTH_M := COLUMN_M - 0.4
const LABEL_HEIGHT_M := 0.66
const CAMERA_OFFSET := Vector3(0, 13, 44)
const SAMPLE_WIDTH_M := 12.0
const SAMPLE_DEPTH_M := 8.0
const SAMPLE_HEIGHT_M := 9.0
const SAMPLE_LEVELS := 3
const SAMPLE_SPACING_M := 14.0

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

	top -= SAMPLE_HEIGHT_M + FAMILY_GAP_M
	var sample_width := _sample_row(top, COLUMNS * COLUMN_M * 0.5)
	top -= LABEL_HEIGHT_M
	var center := Vector3(COLUMNS * COLUMN_M * 0.5, top * 0.5, -0.5)
	_camera.position = center + CAMERA_OFFSET
	_camera.look_at(center)
	var aspect: float = get_viewport().get_visible_rect().size.aspect()
	_camera.size = maxf(-top + 2.0, (sample_width + 2.0) / aspect)


func _sample_row(y: float, mid: float) -> float:
	var styles: Dictionary = FacadeTiler.CONFIG.data["styles"]
	var width := styles.size() * SAMPLE_SPACING_M
	var buildings: Array[BuildingBuilder.Building] = []
	var x := mid - (width - SAMPLE_SPACING_M) * 0.5
	for style: String in styles:
		var b := BuildingBuilder.Building.new()
		b.id = "lineup_" + style
		b.kind = "house" if style == "house" else "office"
		b.roof_shape = "flat"
		b.height_m = SAMPLE_HEIGHT_M
		b.levels = SAMPLE_LEVELS
		b.ground_y = y
		var left := x - SAMPLE_WIDTH_M * 0.5
		var right := x + SAMPLE_WIDTH_M * 0.5
		b.rings = [PackedVector2Array([Vector2(left, 0), Vector2(left, -SAMPLE_DEPTH_M),
			Vector2(right, -SAMPLE_DEPTH_M), Vector2(right, 0)])]
		b.roof_vertices = b.rings[0]
		b.roof_triangles = PackedInt32Array([0, 1, 2, 0, 2, 3])
		b.facade = BuildingBuilder.Facade.new()
		b.facade.style = style
		b.entrance = BuildingBuilder.Entrance.new()
		b.entrance.point = Vector2(x, 0)
		b.entrance.edge = 3
		b.entrance.outward = Vector2(0, 1)
		var door_span := BuildingBuilder.ReservedSpan.new()
		door_span.edge = 3
		door_span.from_m = 5.4
		door_span.to_m = 6.6
		door_span.kind = "entrance"
		var shop_span := BuildingBuilder.ReservedSpan.new()
		shop_span.edge = 3
		shop_span.from_m = 7.0
		shop_span.to_m = 11.0
		shop_span.kind = "storefront"
		b.reserved = [door_span, shop_span]
		buildings.append(b)
		_label(style.replace("_", " ").capitalize(), Vector3(x, y - LABEL_HEIGHT_M, 0), 52)
		x += SAMPLE_SPACING_M
	var tiler := FacadeTiler.new(buildings)
	var built := BuildingBuilder.build(buildings, {}, null, tiler)
	var material := BuildingBuilder.material()
	for coord: Vector2i in built["facade_base"]:
		var faces: RoadMeshBuilder.ChunkTriangles = built["facade_base"][coord]
		var model := MeshInstance3D.new()
		model.mesh = faces.to_mesh()
		model.material_override = material
		add_child(model)
		FacadeTiler.add_to_chunk(self, tiler.chunks.get(coord, {}), material, MapPack.BUILDING_LOD0_END_M)
	return width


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
