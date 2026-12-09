class_name VitalsBadge
extends Control
## The vitals badge (update-player-hud): the player's health and armour as one round badge
## beside the weapon tile, in the style of the seen eye. The tone's health glyph in the middle
## (a cross in gritty, a ration can in dystopia), a ring for health that reddens as it drops,
## and an outer ring for armour in the tone's accent touching it, a nested donut. Clean has no damage, so
## the badge hides there.
##
## `pulse(rings)` says the player is standing on pickups that would give them nothing: the badge
## grows a little and those rings strobe until `pulse([])`. `flash(ring)` lights a ring once
## after a pickup filled it; each ring keeps its own flash.

const DARK := Color(0.05, 0.06, 0.08, 0.75)
const WHITE := Color(0.96, 0.96, 0.98)
const RED := Color(1.0, 0.3, 0.28)

var health: float = 1.0  # 0..1
var armour: float = 0.0  # 0..1
var pulsing: Array = []  # the full meters to strobe: "health", "armour"
var _pulse_t: float = 0.0
var _flash_left := {"health": 0.0, "armour": 0.0}
static var _health_kind: Dictionary = {}  # the health pickup kind, for the tone's glyph


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var full := _outer_px() * 2.0
	custom_minimum_size = Vector2(full, full)
	size = custom_minimum_size
	pivot_offset = size * 0.5


static func _tun() -> Dictionary:
	return WeaponWheel.config().get("vitals", {})


static func _size_px() -> float:
	return float(_tun().get("size_px", 44.0))


static func _ring_px() -> float:
	return float(_tun().get("ring_px", 3.0))


## The badge's outer radius: the same size as the other round badges, armour ring included.
static func _outer_px() -> float:
	return _size_px() * 0.5


## True in a tone where the player takes damage.
static func shown_in_tone() -> bool:
	return ContentMode.flag("lethal_weapons")


## Takes the player's health and armour for this frame.
func show_vitals(hp: float, max_hp: float, ar: float, max_ar: float) -> void:
	var h := clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	var a := clampf(ar / maxf(max_ar, 0.001), 0.0, 1.0)
	visible = shown_in_tone()
	if is_equal_approx(h, health) and is_equal_approx(a, armour):
		return
	health = h
	armour = a
	queue_redraw()


## Strobes `rings` ("health", "armour") and grows the badge while the player stands on pickups
## that would give them nothing; [] stops it.
func pulse(rings: Array) -> void:
	if rings == pulsing:
		return
	pulsing = rings.duplicate()
	_pulse_t = 0.0
	if rings.is_empty():
		scale = Vector2.ONE
	queue_redraw()


## Lights `ring` once, after a pickup filled it.
func flash(ring: String) -> void:
	if _flash_left.has(ring):
		_flash_left[ring] = float(_tun().get("flash_s", 0.6))
		queue_redraw()


## True while `ring`'s flash is lit.
func flashing(ring: String) -> bool:
	return float(_flash_left.get(ring, 0.0)) > 0.0


## The strobe's bright half (always true when not pulsing).
func strobe_on() -> bool:
	if pulsing.is_empty():
		return true
	return fmod(_pulse_t * float(_tun().get("pulse_hz", 3.0)), 1.0) < 0.5


func _process(delta: float) -> void:
	if not pulsing.is_empty():
		_pulse_t += delta
		var hz := float(_tun().get("pulse_hz", 3.0))
		var grow := float(_tun().get("pulse_grow", 0.14))
		scale = Vector2.ONE * (1.0 + grow * (0.5 + 0.5 * sin(_pulse_t * hz * TAU)))
		queue_redraw()
	for ring: String in _flash_left:
		if _flash_left[ring] > 0.0:
			_flash_left[ring] = maxf(_flash_left[ring] - delta, 0.0)
			queue_redraw()


## The health ring's colour: white, then red below `low_health`.
func health_color() -> Color:
	var low := float(_tun().get("low_health", 0.35))
	return RED if health <= low else WHITE.lerp(RED, clampf((1.0 - health) / maxf(1.0 - low, 0.001), 0.0, 1.0) * 0.5)


func _draw() -> void:
	if not shown_in_tone():
		return
	var px := _size_px()
	var ring := _ring_px()
	var accent := ContentMode.hud_accent()
	var c := size * 0.5
	var flash_s := maxf(float(_tun().get("flash_s", 0.6)), 0.001)
	draw_circle(c, _outer_px(), DARK)  # one dark disc under both rings
	_draw_glyph(c, px - ring * 4.0, health_color() if health < 1.0 else WHITE)
	# Health: the ring just inside the armour ring, from twelve o'clock.
	var hr := _outer_px() - ring * 1.5
	var h_alpha := _ring_alpha("health")
	draw_arc(c, hr, 0.0, TAU, 40, Color(1, 1, 1, 0.18), ring, true)
	if health > 0.0:
		var hc := health_color()
		hc = hc.lerp(accent, _flash_left["health"] / flash_s)
		draw_arc(c, hr, -PI * 0.5, -PI * 0.5 + TAU * health, 40, Color(hc, h_alpha), ring, true)
	# Armour: the ring touching it outside, a nested donut; its track shows faintly at zero.
	var ar := _outer_px() - ring * 0.5
	draw_arc(c, ar, 0.0, TAU, 48, Color(accent, 0.2), ring, true)
	if armour > 0.0:
		var ac := accent.lerp(WHITE, _flash_left["armour"] / flash_s)
		draw_arc(c, ar, -PI * 0.5, -PI * 0.5 + TAU * armour, 48, Color(ac, _ring_alpha("armour")), ring, true)


func _ring_alpha(ring: String) -> float:
	if not pulsing.has(ring):
		return 1.0
	return 1.0 if strobe_on() else 0.25


## The tone's health glyph, from the health pickup's variant for the tone (content data, so a
## mode with a dystopia `variant_key` gets the ration too): "ration" or "first_aid" (fallback).
static func glyph() -> String:
	if _health_kind.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PickupManager.KINDS_PATH))
		for k: Variant in (parsed.get("kinds", []) if parsed is Dictionary else []):
			if k is Dictionary and str(k.get("id", "")) == "health":
				_health_kind = k
	var model := str(ContentMode.allowed_variant(_health_kind).get("model", "first_aid"))
	return "ration" if model == "ration" else "first_aid"


## The tone's health mark: a ration can or a cross.
func _draw_glyph(c: Vector2, px: float, col: Color) -> void:
	if glyph() == "ration":
		var w := px * 0.26
		var h := px * 0.38
		draw_rect(Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h)), col)
		draw_rect(Rect2(c - Vector2(w * 0.5, h * 0.1), Vector2(w, h * 0.2)), ContentMode.hud_accent())
	else:
		var arm := px * 0.36
		var thick := px * 0.12
		draw_rect(Rect2(c - Vector2(arm, thick) * 0.5, Vector2(arm, thick)), col)
		draw_rect(Rect2(c - Vector2(thick, arm) * 0.5, Vector2(thick, arm)), col)
