class_name ShopSigns
extends Node3D
## Shop signs on storefront bays (add-shop-signs): a fascia band, an awning or a projecting
## blade per bay, in the colours of the brand ShopBrands picks for it, with the brand's icon
## from the sign atlas. Panels and icons are two MultiMeshes per 256 m chunk sharing one
## material each; the name (and, close up, the slogan) is a Label3D from a small pool given to
## the nearest signs within range. Lit at night through `panel_material` and `icon_material`
## (register them with DayNight). A tone switch recolours and renames every sign in place.

const CONFIG_PATH := "res://world/dressing/shop_signs_config.json"
const LABEL_FONT_PX := 48
const SLOGAN_FONT_PX := 32

## The storefront face at the building's ground height, with basis Z toward the street.
class BayFace:
	extends RefCounted
	var transform: Transform3D
	var width_m: float

## One placed sign: where its panels, icon and text go, and what it shows.
class Sign:
	extends RefCounted
	var pick: Dictionary
	var basis: Basis  # x along the face (a to b), y up, z out to the street
	var origin: Vector3  # the bay's middle at sign height, on the wall
	var form: String
	var width: float
	var text_at: Transform3D  # the name's centre, facing out
	var text_w: float
	var text_h: float
	var fascia_height: float
	var slogan_at: Transform3D
	var text_back: Transform3D  # blades: the name on the other face
	var chunk: Vector2i
	var panel_index: PackedInt32Array = []  # instance indexes in the chunk's panel MultiMesh
	var icon_index: PackedInt32Array = []
	var shown: Dictionary = {}  # ShopBrands.text for the active tone

var signs: Array[Sign] = []
var brands: ShopBrands
var panel_material: ShaderMaterial
var icon_material: ShaderMaterial

var _cfg: Dictionary = {}
var _atlas_index: Dictionary = {}
var _chunks: Dictionary = {}  # Vector2i -> {"panels": MultiMesh, "icons": MultiMesh}
var _grid: Dictionary = {}  # Vector2i (64 m) -> Array[int] into signs
var _labels: Array[Label3D] = []
var _slogans: Array[Label3D] = []
var _label_owner: Dictionary = {}  # sign index -> label slot
var _slogan_owner: Dictionary = {}
var _since_update := 0.0
var _fonts: Dictionary = {}


static func config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	return parsed if parsed is Dictionary else {}


## Builds a sign for every bay. `bays` are storefronts.v0.json rows; `buildings_by_id` maps a
## building id to its BuildingBuilder.Building (for ground and roof height); `brand_items` are
## the registry's brands; `district` is the place word for mad-lib names with no street.
func setup(bays: Array, buildings_by_id: Dictionary, brand_items: Array, district: String = "") -> void:
	_cfg = config()
	_atlas_index = SignIconAtlas.load_index()
	brands = ShopBrands.new(brand_items)
	var sorted := bays.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	var picks := brands.resolve(sorted, district)
	signs.clear()
	for pick in picks:
		var s := _place(pick, buildings_by_id)
		if s != null:
			signs.append(s)
	_build()
	refresh()
	if not ContentMode.mode_changed.is_connected(_on_mode_changed):
		ContentMode.mode_changed.connect(_on_mode_changed)


func count() -> int:
	return signs.size()


## Recolours and renames every sign for the active tone.
func refresh() -> void:
	for s in signs:
		s.shown = brands.text(s.pick)
		var bg := _colour(str(s.shown.get("bg", "#808080"))) if not s.shown.is_empty() else Color(0.4, 0.4, 0.4)
		var fg := _colour(str(s.shown.get("fg", "#ffffff"))) if not s.shown.is_empty() else Color(0.4, 0.4, 0.4)
		var mms: Dictionary = _chunks[s.chunk]
		for i in s.panel_index:
			(mms["panels"] as MultiMesh).set_instance_color(i, bg.srgb_to_linear())
		for i in s.icon_index:
			(mms["icons"] as MultiMesh).set_instance_color(i, fg.srgb_to_linear() if not s.shown.is_empty() else Color(0, 0, 0, 0))
	_label_owner.clear()
	_slogan_owner.clear()
	for l in _labels + _slogans:
		l.visible = false
	_since_update = INF


## Where brand items come from after a tone switch (the registry in the game; tests may swap
## it). Empty keeps the items given to `setup`.
var brand_source: Callable = func() -> Array: return PackLoader.items("brands")


func _on_mode_changed(_id: String) -> void:
	if brand_source.is_valid():
		brands.rebind(signs.map(func(s: Sign) -> Dictionary: return s.pick), brand_source.call())
	refresh()


func _process(delta: float) -> void:
	_since_update += delta
	if _since_update < float(_cfg.get("label_update_s", 0.15)):
		return
	_since_update = 0.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		update_labels(cam.global_position)


## Gives the label pool to the nearest signs within range of `eye` (and the slogan pool to the
## nearest within slogan range).
func update_labels(eye: Vector3) -> void:
	var near := nearest(eye, float(_cfg.get("text_range_m", 60.0)), int(_cfg.get("max_labels", 40)))
	_assign(near, _labels, _label_owner, false, eye)
	var close := near.filter(func(i: int) -> bool:
		return signs[i].form == "fascia" and signs[i].origin.distance_to(eye) <= float(_cfg.get("slogan_range_m", 25.0)) \
			and str(signs[i].shown.get("slogan", "")) != "")
	_assign(close.slice(0, int(_cfg.get("max_slogans", 16))), _slogans, _slogan_owner, true, eye)


## Indexes of the signs within `range_m` of `eye`, nearest first, at most `limit`.
func nearest(eye: Vector3, range_m: float, limit: int) -> Array[int]:
	var found: Array = []
	var reach := ceili(range_m / 64.0)
	var c := Vector2i(floori(eye.x / 64.0), floori(eye.z / 64.0))
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			for i: int in _grid.get(c + Vector2i(dx, dz), []):
				var d := signs[i].origin.distance_to(eye)
				if d <= range_m and not signs[i].shown.is_empty():
					found.append([d, i])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array[int] = []
	for item: Array in found.slice(0, limit):
		out.append(int(item[1]))
	return out


func _assign(wanted: Array, pool: Array[Label3D], owner: Dictionary, slogan: bool, eye: Vector3) -> void:
	var keep := {}
	for i: int in wanted:
		keep[i] = true
	var free: Array[int] = []
	for slot in pool.size():
		free.append(slot)
	for i: int in owner.keys():
		if keep.has(i):
			free.erase(owner[i])
		else:
			pool[owner[i]].visible = false
			owner.erase(i)
	for i: int in wanted:
		if owner.has(i):
			if signs[i].form == "blade":
				pool[owner[i]].transform = _blade_face(signs[i], eye)
			continue
		if free.is_empty():
			continue
		var slot: int = free.pop_front()
		owner[i] = slot
		_dress(pool[slot], signs[i], slogan)
		if signs[i].form == "blade":
			pool[slot].transform = _blade_face(signs[i], eye)


## The blade face whose name `eye` can see (the panel hides the other one).
static func _blade_face(s: Sign, eye: Vector3) -> Transform3D:
	var front := s.text_at.basis.z
	return s.text_at if front.dot(eye - s.text_at.origin) >= 0.0 else s.text_back


func _dress(l: Label3D, s: Sign, slogan: bool) -> void:
	var words := str(s.shown.get("slogan" if slogan else "name", ""))
	if s.form == "blade" and not slogan:
		words = stack_words(words)
	var px := SLOGAN_FONT_PX if slogan else LABEL_FONT_PX
	l.font = _font(str(s.pick["font"]) if not slogan else "rounded")
	l.font_size = px
	l.text = words
	l.modulate = _colour(str(s.shown.get("fg", "#ffffff")))
	var w_px := 1.0
	for line in words.split("\n"):
		w_px = maxf(w_px, l.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var h_px := l.font.get_height(px) * words.count("\n") + l.font.get_height(px)
	var max_h := s.text_h * (0.28 if slogan else (0.55 if s.form == "fascia" and str(s.shown.get("slogan", "")) != "" else 0.8))
	l.pixel_size = minf(s.text_w / w_px, max_h / h_px)
	l.transform = s.slogan_at if slogan else s.text_at
	if not slogan and s.form == "fascia" and str(s.shown.get("slogan", "")) != "":
		l.transform = s.text_at.translated_local(Vector3(0.0, s.text_h * 0.16, 0.0))
	l.visible = true


## Returns the fascia's bottom above ground, or INF if the building is too low for one.
static func fascia_bottom_m(height_m: float, cfg: Dictionary) -> float:
	var half_height := _fascia_half_height(cfg)
	var centre := _centre_height(height_m, half_height, cfg)
	return centre - half_height if centre >= float(cfg.get("min_sign_height_m", 2.2)) else INF


static func _centre_height(height_m: float, top_above_centre: float, cfg: Dictionary) -> float:
	return minf(float(cfg.get("sign_height_m", 3.4)), _roof_centre_limit(height_m, top_above_centre, cfg))


static func _roof_centre_limit(height_m: float, top_above_centre: float, cfg: Dictionary) -> float:
	return height_m - float(cfg.get("clear_below_roof_m", 0.2)) - top_above_centre


## How far a sign of `form` reaches above its centre.
func _top_above_centre(form: String) -> float:
	match form:
		"awning":
			return float(_cfg.get("awning", {}).get("lift_m", 0.25)) + 0.03
		"blade":
			return float(_cfg.get("blade", {}).get("height_m", 1.1)) * 0.5 + 0.08
		_:
			return _fascia_half_height(_cfg)


static func _fascia_half_height(cfg: Dictionary) -> float:
	return float(cfg.get("fascia", {}).get("height_m", 0.9)) * 0.5


## A blade's name stacked to fit its narrow panel: one word a line, at most three lines (the
## shortest words share a line first).
static func stack_words(name: String) -> String:
	var lines := Array(name.split(" ", false))
	while lines.size() > 3:
		var best := 0
		for i in range(lines.size() - 1):
			if str(lines[i]).length() + str(lines[i + 1]).length() < str(lines[best]).length() + str(lines[best + 1]).length():
				best = i
		lines[best] = "%s %s" % [lines[best], lines[best + 1]]
		lines.remove_at(best + 1)
	return "\n".join(PackedStringArray(lines))


## Returns the face shared by signs and doors, or null when the bay has no usable wall.
static func bay_face(bay: Dictionary, building: BuildingBuilder.Building) -> BayFace:
	if building == null:
		return null
	var a2 := Vector2(float(bay["a"][0]), float(bay["a"][1]))
	var b2 := Vector2(float(bay["b"][0]), float(bay["b"][1]))
	var length := a2.distance_to(b2)
	if is_zero_approx(length):
		return null
	var d := (b2 - a2) / length
	var mid := (a2 + b2) * 0.5
	var face_basis := Basis(Vector3(d.x, 0.0, d.y), Vector3.UP, Vector3(-d.y, 0.0, d.x))
	var face := BayFace.new()
	face.transform = Transform3D(face_basis, Vector3(mid.x, building.ground_y, mid.y))
	face.width_m = length
	return face


## The sign for a pick, or null when its building is unknown or its bay is too narrow.
func _place(pick: Dictionary, buildings_by_id: Dictionary) -> Sign:
	var bay: Dictionary = pick["bay"]
	var bld: BuildingBuilder.Building = buildings_by_id.get(str(bay.get("building", "")))
	var geometry := bay_face(bay, bld)
	if geometry == null or geometry.width_m < 0.5:
		return null
	var length := geometry.width_m
	var s := Sign.new()
	s.pick = pick
	s.basis = geometry.transform.basis
	# The sign's top stays clear_below_roof_m under the roof. An awning or blade that would then
	# hang lower than min_sign_height_m becomes a fascia; a fascia that still would is left off.
	var h := _centre_height(bld.height_m, _top_above_centre(str(pick["form"])), _cfg)
	if h < float(_cfg.get("min_sign_height_m", 2.2)) and str(pick["form"]) != "fascia":
		pick["form"] = "fascia"
		h = _centre_height(bld.height_m, _fascia_half_height(_cfg), _cfg)
	s.form = str(pick["form"])
	var wall_offset := 0.0
	if FacadeTiler.can_dress(bld):
		var half := s.basis.x * length * 0.5
		var mid := geometry.transform.origin
		var span := FacadeTiler.mapped_shop_span(bld, Vector2(mid.x - half.x, mid.z - half.z),
			Vector2(mid.x + half.x, mid.z + half.z))
		if span != null and _on_storefront(bld, span):
			var fascia := FacadeTiler.fascia_heights(bld)
			h = (fascia.x + fascia.y) * 0.5
			if s.form in ["awning", "blade"]:
				h = minf(h, _roof_centre_limit(bld.height_m, _top_above_centre(s.form), _cfg))
			s.fascia_height = fascia.y - fascia.x
			wall_offset = float(FacadeTiler.CONFIG.data["storefront"]["frame_depth_m"])
	if h < float(_cfg.get("min_sign_height_m", 2.2)):
		return null
	s.origin = geometry.transform.origin + Vector3.UP * h + s.basis.z * wall_offset
	s.chunk = RoadGeometry.chunk_of(s.origin)
	match s.form:
		"awning":
			var aw: Dictionary = _cfg.get("awning", {})
			s.width = clampf(length - 2.0 * float(aw.get("margin_m", 0.2)), 1.0, float(aw.get("max_width_m", 8.0)))
			var front := Vector3(0.0, float(aw.get("lift_m", 0.25)) - float(aw.get("drop_m", 0.5)) - float(aw.get("valance_m", 0.42)) * 0.5, float(aw.get("depth_m", 1.3)) + 0.04)
			s.text_h = float(aw.get("valance_m", 0.42))
			s.text_w = s.width - s.text_h * 1.3
			s.text_at = Transform3D(s.basis, s.origin + s.basis * (front + Vector3(s.text_h * 0.6, 0.0, 0.0)))
		"blade":
			var bl: Dictionary = _cfg.get("blade", {})
			var inset := minf(float(bl.get("inset_m", 0.5)), length * 0.5)
			s.width = float(bl.get("width_m", 0.9))
			s.text_h = float(bl.get("height_m", 1.1)) * 0.48
			s.text_w = s.width - 0.12
			var centre := Vector3(-length * 0.5 + inset, -float(bl.get("height_m", 1.1)) * 0.25, float(bl.get("out_m", 0.35)) + s.width * 0.5)
			var side := Basis(Vector3(0.0, 0.0, 1.0), Vector3.UP, Vector3(-1.0, 0.0, 0.0))  # faces back along the face
			var half_t := float(bl.get("thickness_m", 0.07)) * 0.5 + 0.02
			s.text_at = Transform3D(s.basis * side, s.origin + s.basis * (centre + Vector3(-half_t, 0.0, 0.0)))
			s.text_back = Transform3D(s.basis * side.rotated(Vector3.UP, PI), s.origin + s.basis * (centre + Vector3(half_t, 0.0, 0.0)))
		_:
			s.form = "fascia"
			var fa: Dictionary = _cfg.get("fascia", {})
			s.width = clampf(length - 2.0 * float(fa.get("margin_m", 0.3)), float(fa.get("min_width_m", 1.4)), float(fa.get("max_width_m", 8.0)))
			s.text_h = float(fa.get("height_m", 0.9))
			if s.fascia_height > 0.0:
				s.text_h = minf(s.text_h, s.fascia_height)
				s.width = minf(s.width, length)
			s.text_w = s.width - s.text_h * 1.1
			var face := Vector3(s.text_h * 0.5, 0.0, float(fa.get("depth_m", 0.12)) + 0.03)
			s.text_at = Transform3D(s.basis, s.origin + s.basis * face)
			s.slogan_at = s.text_at.translated_local(Vector3(0.0, -s.text_h * 0.27, 0.0))
	return s


static func _on_storefront(building: BuildingBuilder.Building, bay: BuildingBuilder.ReservedSpan) -> bool:
	var middle := (bay.from_m + bay.to_m) * 0.5
	return building.reserved.any(func(span: BuildingBuilder.ReservedSpan) -> bool:
		return span.kind == "storefront" and span.edge == bay.edge and middle >= span.from_m and middle <= span.to_m)


## Panel boxes (local centre, size, tilt about x, and optionally a shear: how far y drops per
## metre of z) and icons (local centre, size, facing basis) of a sign, in the sign's own frame.
func _parts(s: Sign) -> Dictionary:
	var panels: Array = []
	var icons: Array = []
	match s.form:
		"awning":
			var aw: Dictionary = _cfg.get("awning", {})
			var depth := float(aw.get("depth_m", 1.3))
			var drop := float(aw.get("drop_m", 0.5))
			var lift := float(aw.get("lift_m", 0.25))
			var slope := atan2(drop, depth)
			var slant := sqrt(depth * depth + drop * drop)
			panels.append([Vector3(0.0, lift - drop * 0.5, depth * 0.5), Vector3(s.width, 0.06, slant), slope])
			var val := float(aw.get("valance_m", 0.42))
			panels.append([Vector3(0.0, lift - drop - val * 0.5, depth), Vector3(s.width, val, 0.05), 0.0])
			# Closed ends: a side flap at each end, its top on the slope and as deep as the valance.
			for side in [-1.0, 1.0]:
				panels.append([Vector3(side * (s.width * 0.5 - 0.025), lift - drop * 0.5 - val * 0.5, depth * 0.5),
					Vector3(0.05, val, depth), 0.0, -drop / depth])
			icons.append([Vector3(-s.width * 0.5 + val * 0.6, lift - drop - val * 0.5, depth + 0.035), val * 0.8, Basis()])
		"blade":
			var bl: Dictionary = _cfg.get("blade", {})
			var bay_len := Vector2(float(s.pick["bay"]["a"][0]), float(s.pick["bay"]["a"][1])).distance_to(Vector2(float(s.pick["bay"]["b"][0]), float(s.pick["bay"]["b"][1])))
			var x := -bay_len * 0.5 + minf(float(bl.get("inset_m", 0.5)), bay_len * 0.5)
			var bh := float(bl.get("height_m", 1.1))
			var t := float(bl.get("thickness_m", 0.07))
			var out := float(bl.get("out_m", 0.35))
			panels.append([Vector3(x, bh * 0.5 + 0.05, (out + s.width) * 0.5), Vector3(0.05, 0.05, out + s.width), 0.0])  # bracket
			panels.append([Vector3(x, 0.0, out + s.width * 0.5), Vector3(t, bh, s.width), 0.0])
			var ic := s.width * 0.5
			icons.append([Vector3(x - t * 0.5 - 0.015, bh * 0.25, out + s.width * 0.5), ic, Basis(Vector3.UP, -PI * 0.5)])
			icons.append([Vector3(x + t * 0.5 + 0.015, bh * 0.25, out + s.width * 0.5), ic, Basis(Vector3.UP, PI * 0.5)])
		_:
			var fa: Dictionary = _cfg.get("fascia", {})
			var fh := s.text_h
			var depth := float(fa.get("depth_m", 0.12))
			panels.append([Vector3(0.0, 0.0, depth * 0.5 + 0.01), Vector3(s.width, fh, depth), 0.0])
			icons.append([Vector3(-s.width * 0.5 + fh * 0.5, 0.0, depth + 0.025), fh * 0.75, Basis()])
	return {"panels": panels, "icons": icons}


## The unit box's transform for one panel from `_parts`, in the sign's frame.
static func panel_transform(p: Array) -> Transform3D:
	var size: Vector3 = p[1]
	if p.size() > 3:  # sheared: a parallelogram side, its z edge sloping down by p[3] per metre
		return Transform3D(Basis(Vector3(size.x, 0.0, 0.0), Vector3(0.0, size.y, 0.0), Vector3(0.0, float(p[3]) * size.z, size.z)), p[0])
	return Transform3D(Basis(Vector3.RIGHT, float(p[2])).scaled_local(size), p[0])


func _build() -> void:
	for c in get_children():
		c.queue_free()
	_chunks.clear()
	_grid.clear()
	_labels.clear()
	_slogans.clear()
	_label_owner.clear()
	_slogan_owner.clear()
	if panel_material == null:
		panel_material = _panel_material(float(_cfg.get("panel_night_glow", 0.3)))
	if icon_material == null:
		icon_material = _icon_material(float(_cfg.get("icon_night_glow", 0.9)))
	var by_chunk: Dictionary = {}
	for i in signs.size():
		var s := signs[i]
		if not by_chunk.has(s.chunk):
			by_chunk[s.chunk] = []
		(by_chunk[s.chunk] as Array).append(i)
		var g := Vector2i(floori(s.origin.x / 64.0), floori(s.origin.z / 64.0))
		if not _grid.has(g):
			_grid[g] = []
		(_grid[g] as Array).append(i)
	var box := BoxMesh.new()
	var quad := QuadMesh.new()
	var coords: Array = by_chunk.keys()
	coords.sort()
	for coord: Vector2i in coords:
		var centre := Vector3((coord.x + 0.5) * RoadGeometry.CHUNK_SIZE_M, 0.0, (coord.y + 0.5) * RoadGeometry.CHUNK_SIZE_M)
		var panels: Array = []  # [Transform3D, sign index]
		var icons: Array = []  # [Transform3D, Rect2, sign index]
		for i: int in by_chunk[coord]:
			var s := signs[i]
			var parts := _parts(s)
			var frame := Transform3D(s.basis, s.origin - centre)
			for p: Array in parts["panels"]:
				s.panel_index.append(panels.size())
				panels.append([frame * panel_transform(p), i])
			var rect := SignIconAtlas.uv_rect(_atlas_index, str(s.pick["icon"]), str(s.pick["bay"].get("category", "shop")))
			for p: Array in parts["icons"]:
				var local := Transform3D((p[2] as Basis).scaled_local(Vector3(p[1], p[1], 1.0)), p[0])
				s.icon_index.append(icons.size())
				icons.append([frame * local, rect, i])
		var pm := _multimesh(box, panel_material, panels.size(), false)
		for k in panels.size():
			pm.multimesh.set_instance_transform(k, panels[k][0])
		var im := _multimesh(quad, icon_material, icons.size(), true)
		for k in icons.size():
			im.multimesh.set_instance_transform(k, icons[k][0])
			var r: Rect2 = icons[k][1]
			im.multimesh.set_instance_custom_data(k, Color(r.position.x, r.position.y, r.size.x, r.size.y))
		for mmi: MultiMeshInstance3D in [pm, im]:
			mmi.position = centre
			mmi.visibility_range_end = float(_cfg.get("chunk_visible_m", 600.0))
			mmi.name = "Chunk_%d_%d" % [coord.x, coord.y]
			add_child(mmi)
		_chunks[coord] = {"panels": pm.multimesh, "icons": im.multimesh}
	for k in int(_cfg.get("max_labels", 40)):
		_labels.append(_label())
	for k in int(_cfg.get("max_slogans", 16)):
		_slogans.append(_label())


func _label() -> Label3D:
	var l := Label3D.new()
	l.outline_size = 0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.double_sided = true
	l.visible = false
	add_child(l)
	return l


static func _multimesh(mesh: Mesh, material: Material, n: int, custom: bool) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = n
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if custom else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mmi


func _font(style: String) -> Font:
	if _fonts.has(style):
		return _fonts[style]
	var f := SystemFont.new()
	match style:
		"serif":
			f.font_names = PackedStringArray(["Georgia", "Times New Roman", "DejaVu Serif", "Liberation Serif", "Noto Serif", "serif"])
			f.font_weight = 700
		"script":
			f.font_names = PackedStringArray(["Brush Script MT", "Snell Roundhand", "URW Chancery L", "Z003", "cursive"])
			f.font_italic = true
		"condensed":
			f.font_names = PackedStringArray(["Arial Narrow", "DejaVu Sans Condensed", "Liberation Sans Narrow", "Noto Sans", "sans-serif"])
			f.font_weight = 700
			f.font_stretch = 75
		"rounded":
			f.font_names = PackedStringArray(["Arial Rounded MT Bold", "Nunito", "Ubuntu", "DejaVu Sans", "Noto Sans", "sans-serif"])
			f.font_weight = 700
		_:
			f.font_names = PackedStringArray(["Arial Black", "Helvetica Neue", "DejaVu Sans", "Liberation Sans", "Noto Sans", "sans-serif"])
			f.font_weight = 800
	_fonts[style] = f
	return f


static func _colour(hex: String) -> Color:
	return Color.html(hex) if Color.html_is_valid(hex) else Color(0.5, 0.5, 0.5)


static func _panel_material(glow: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
uniform float night = 0.0;
uniform float glow = 0.3;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.7;
	EMISSION = COLOR.rgb * night * glow;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("glow", glow)
	return m


static func _icon_material(glow: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_back;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform float night = 0.0;
uniform float glow = 0.9;
varying vec4 rect;
void vertex() {
	rect = INSTANCE_CUSTOM;
}
void fragment() {
	vec4 t = texture(atlas, rect.xy + UV * rect.zw);
	ALBEDO = COLOR.rgb * t.rgb;
	ALPHA = t.a * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.6;
	EMISSION = COLOR.rgb * t.rgb * night * glow;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("atlas", load(SignIconAtlas.ATLAS_PATH))
	m.set_shader_parameter("glow", glow)
	return m
