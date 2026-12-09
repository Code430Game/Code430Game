class_name Pickup
extends Node3D
## One item lying in the world (add-pickups): a small model built in code for the tone's
## variant, floating and turning, with a pulse of light on its glow parts. The manager decides
## when it is taken, hidden or rebuilt.

const FLOAT_M := 0.55  # the model's centre above the ground
const BOB_M := 0.08
const TURN_RAD_S := 1.4
const SCALE := 1.3  # a little larger than life, so it reads from the chase camera

var kind: String = ""  # a kind id from pickup_kinds.v0.json
var model: String = ""  # the variant's model; "" when the tone shows nothing
var respawn_s: float = 0.0  # 0: never comes back (a drop)
var taken_left_s: float = 0.0  # > 0 while waiting to come back
var expire_left_s: float = INF  # a drop's time left before it despawns
var spot_id: String = ""
var dimmed: bool = false  # the player is on it and it would give them nothing (update-player-hud)
const DIM := 0.35  # albedo and glow kept while dimmed
var _glow: Array[StandardMaterial3D] = []
var _mats: Array[StandardMaterial3D] = []
var _base: Array[Color] = []
var _t: float = 0.0
var _spin: float = 0.0  # the model's turn, advanced per frame so dimming slows it without a jump
var _model_root: Node3D


func _init() -> void:
	_model_root = Node3D.new()
	_model_root.name = "Model"
	_model_root.scale = Vector3.ONE * SCALE
	add_child(_model_root)
	_t = randf() * TAU


## True when it can be taken now: shown in this tone and not waiting to respawn.
func available() -> bool:
	return model != "" and taken_left_s <= 0.0


## Builds the model for `variant_model` ("" hides it).
func set_model(variant_model: String) -> void:
	model = variant_model
	for c in _model_root.get_children():
		c.queue_free()
		_model_root.remove_child(c)
	_glow.clear()
	_mats.clear()
	_base.clear()
	match model:
		"first_aid":
			_box(Vector3(0.42, 0.28, 0.16), Color(0.95, 0.95, 0.93))
			_box(Vector3(0.24, 0.07, 0.17), Color(0.85, 0.1, 0.1), Vector3.ZERO, true)
			_box(Vector3(0.07, 0.2, 0.17), Color(0.85, 0.1, 0.1), Vector3.ZERO, true)
			_box(Vector3(0.14, 0.04, 0.06), Color(0.2, 0.2, 0.2), Vector3(0, 0.16, 0))  # handle
		"ration":
			_cylinder(0.12, 0.3, Color(0.42, 0.45, 0.4))
			_cylinder(0.125, 0.08, Color(0.25, 0.95, 1.0), Vector3.ZERO, true)  # the label band
		"vest":
			_box(Vector3(0.44, 0.5, 0.14), Color(0.16, 0.2, 0.26))
			_box(Vector3(0.1, 0.12, 0.12), Color(0.16, 0.2, 0.26), Vector3(-0.15, 0.3, 0))  # straps
			_box(Vector3(0.1, 0.12, 0.12), Color(0.16, 0.2, 0.26), Vector3(0.15, 0.3, 0))
			_box(Vector3(0.3, 0.06, 0.15), Color(0.9, 0.85, 0.3), Vector3(0, 0.08, 0), true)  # a reflective strip
		"shield_cell":
			_cylinder(0.1, 0.36, Color(0.15, 0.17, 0.2))
			_cylinder(0.07, 0.28, Color(0.25, 0.95, 1.0), Vector3.ZERO, true)  # the core shows through
			_box(Vector3(0.26, 0.04, 0.26), Color(0.15, 0.17, 0.2), Vector3(0, 0.19, 0))
			_box(Vector3(0.26, 0.04, 0.26), Color(0.15, 0.17, 0.2), Vector3(0, -0.19, 0))
	_model_root.position.y = FLOAT_M
	_apply_dim()
	_refresh_visible()


## Dims the model (darker, no glow pulse, turning slowly) while it would give the player nothing.
func set_dimmed(on: bool) -> void:
	if on == dimmed:
		return
	dimmed = on
	_apply_dim()


func _apply_dim() -> void:
	for i in _mats.size():
		var c := _base[i]
		_mats[i].albedo_color = Color(c.r * DIM, c.g * DIM, c.b * DIM, c.a) if dimmed else c


func take(respawn_after_s: float) -> void:
	taken_left_s = respawn_after_s if respawn_after_s > 0.0 else INF
	_refresh_visible()


## Advances the respawn and drop timers and the float. Returns false when a drop has expired.
func step(delta: float) -> bool:
	if expire_left_s != INF:
		expire_left_s -= delta
		if expire_left_s <= 0.0:
			return false
	if taken_left_s > 0.0 and taken_left_s != INF:
		taken_left_s = maxf(taken_left_s - delta, 0.0)
		if taken_left_s <= 0.0:
			_refresh_visible()
	if visible:
		_t += delta
		_spin = fmod(_spin + delta * TURN_RAD_S * (0.3 if dimmed else 1.0), TAU)
		_model_root.rotation.y = _spin
		_model_root.position.y = FLOAT_M + sin(_t * 2.2) * BOB_M
		var pulse := 0.15 if dimmed else 1.2 + 1.0 * (0.5 + 0.5 * sin(_t * 4.0))
		for m in _glow:
			m.emission_energy_multiplier = pulse
	return true


func _refresh_visible() -> void:
	visible = available()


func _material(color: Color, glow: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	_mats.append(m)
	_base.append(color)
	if glow:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.5
		_glow.append(m)
	return m


func _box(size: Vector3, color: Color, at := Vector3.ZERO, glow := false) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = _material(color, glow)
	mi.mesh = b
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model_root.add_child(mi)


func _cylinder(radius: float, height: float, color: Color, at := Vector3.ZERO, glow := false) -> void:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 12
	c.material = _material(color, glow)
	mi.mesh = c
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model_root.add_child(mi)
