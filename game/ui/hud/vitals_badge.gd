class_name VitalsBadge
extends Control
## The vitals badge (update-player-hud): the player's health and armour as one round badge
## beside the weapon tile, in the style of the seen eye. The tone's health glyph in the middle
## (a cross in gritty, a ration can in dystopia), a ring for health that reddens as it drops,
## and an outer ring for armour in the tone's accent touching it, a nested donut. Clean has no damage, so
## the badge hides there.
##
## `pulse(ring)` says the player is standing on a pickup that would give them nothing: the badge
## grows a little and that ring strobes until `pulse("")`. `flash(ring)` lights a ring once after
## a pickup filled it.

const DARK := Color(0.05, 0.06, 0.08, 0.75)
const WHITE := Color(0.96, 0.96, 0.98)
const RED := Color(1.0, 0.3, 0.28)

var health: float = 1.0  # 0..1
var armour: float = 0.0  # 0..1
var pulsing: String = ""  # "health", "armour" or ""
var flashing: String = ""
var _pulse_t: float = 0.0
var _flash_left: float = 0.0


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


## The armour ring's outer radius: the badge plus a gap and the ring.
static func _outer_px() -> float:
	return _size_px() * 0.5 + float(_tun().get("armour_gap_px", 2.0)) + _ring_px()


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


## Strobes `ring` ("health" or "armour") and grows the badge while the player stands on a pickup
## that would give them nothing; "" stops it.
func pulse(ring: String) -> void:
	if ring == pulsing:
		return
	pulsing = ring
	_pulse_t = 0.0
	if ring == "":
		scale = Vector2.ONE
	queue_redraw()


## Lights `ring` once, after a pickup filled it.
func flash(ring: String) -> void:
	flashing = ring
	_flash_left = float(_tun().get("flash_s", 0.6))
	queue_redraw()


## The strobe's bright half (always true when not pulsing).
func strobe_on() -> bool:
	if pulsing == "":
		return true
	return fmod(_pulse_t * float(_tun().get("pulse_hz", 3.0)), 1.0) < 0.5


func _process(delta: float) -> void:
	if pulsing != "":
		_pulse_t += delta
		var hz := float(_tun().get("pulse_hz", 3.0))
		var grow := float(_tun().get("pulse_grow", 0.14))
		scale = Vector2.ONE * (1.0 + grow * (0.5 + 0.5 * sin(_pulse_t * hz * TAU)))
		queue_redraw()
	if _flash_left > 0.0:
		_flash_left = maxf(_flash_left - delta, 0.0)
		if _flash_left <= 0.0:
			flashing = ""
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
	var flash_t := _flash_left / maxf(float(_tun().get("flash_s", 0.6)), 0.001)
	draw_circle(c, _outer_px(), DARK)  # one dark disc under both rings
	_draw_glyph(c, px, health_color() if health < 1.0 else WHITE)
	# Health: inside the disc's edge, from twelve o'clock.
	var hr := px * 0.5 - ring * 0.5
	var h_alpha := _ring_alpha("health")
	draw_arc(c, hr, 0.0, TAU, 40, Color(1, 1, 1, 0.18), ring, true)
	if health > 0.0:
		var hc := health_color()
		if flashing == "health":
			hc = hc.lerp(accent, flash_t)
		draw_arc(c, hr, -PI * 0.5, -PI * 0.5 + TAU * health, 40, Color(hc, h_alpha), ring, true)
	# Armour: the ring touching it outside, a nested donut; its track shows faintly at zero.
	var ar := _outer_px() - ring * 0.5
	draw_arc(c, ar, 0.0, TAU, 48, Color(accent, 0.2), ring, true)
	if armour > 0.0:
		var ac := accent.lerp(WHITE, flash_t) if flashing == "armour" else accent
		draw_arc(c, ar, -PI * 0.5, -PI * 0.5 + TAU * armour, 48, Color(ac, _ring_alpha("armour")), ring, true)


func _ring_alpha(ring: String) -> float:
	if pulsing != ring:
		return 1.0
	return 1.0 if strobe_on() else 0.25


## The tone's health mark: a ration can in dystopia, a cross elsewhere.
func _draw_glyph(c: Vector2, px: float, col: Color) -> void:
	if ContentMode.current == "dystopia":
		var w := px * 0.26
		var h := px * 0.38
		draw_rect(Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h)), col)
		draw_rect(Rect2(c - Vector2(w * 0.5, h * 0.1), Vector2(w, h * 0.2)), ContentMode.hud_accent())
	else:
		var arm := px * 0.36
		var thick := px * 0.12
		draw_rect(Rect2(c - Vector2(arm, thick) * 0.5, Vector2(arm, thick)), col)
		draw_rect(Rect2(c - Vector2(thick, arm) * 0.5, Vector2(thick, arm)), col)
