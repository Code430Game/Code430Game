class_name WeaponTile
extends Control
## The idle tile (add-weapon-selector): a small round tile with the icon of what is in hand,
## always shown on foot so empty hands are visible too. A slot change flashes it in the tone's
## accent for `flash_s`. A weapon with a magazine has a ring round it for the rounds left
## (update-player-hud), refilling over a reload.

var icon: Texture2D
var ammo: float = -1.0  # 0..1 of the magazine left; < 0 for no ring
var reloading: bool = false
var rounds_line: String = ""  # under the tile: "9" or "9 / 999+" (rounds_text); "" for none
var _flash_left: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # icons are imported at 2x
	var px := _size_px()
	custom_minimum_size = Vector2(px, px)
	size = custom_minimum_size


static func _tun() -> Dictionary:
	return WeaponWheel.config().get("tile", {})


static func _size_px() -> float:
	return float(_tun().get("size_px", 40.0))


## Shows `tex` (what is in hand now) without a flash.
func show_icon(tex: Texture2D) -> void:
	icon = tex
	queue_redraw()


## The ammo ring: `fraction` of the magazine (< 0 hides it), drawn dimmer while reloading.
func show_ammo(fraction: float, is_reloading: bool) -> void:
	var f := clampf(fraction, 0.0, 1.0) if fraction >= 0.0 else -1.0
	if is_equal_approx(f, ammo) and is_reloading == reloading:
		return
	ammo = f
	reloading = is_reloading
	queue_redraw()


## The rounds in the magazine and, once ammo is owned (add-pickups stage 2), the reserve for
## the weapon's ammo type: "9 / 120", capped at "999+". `reserve` < 0 (unlimited, today) shows
## only the magazine; `magazine` < 0 shows nothing (no magazine).
static func rounds_text(magazine: int, reserve: int) -> String:
	if magazine < 0:
		return ""
	if reserve < 0:
		return str(magazine)
	return "%d / %s" % [magazine, "999+" if reserve > 999 else str(reserve)]


func show_rounds(magazine: int, reserve: int) -> void:
	var t := rounds_text(magazine, reserve)
	if t != rounds_line:
		rounds_line = t
		queue_redraw()


## Lights the tile in the accent for `flash_s`.
func flash() -> void:
	_flash_left = float(_tun().get("flash_s", 0.6))
	queue_redraw()


func flashing() -> bool:
	return _flash_left > 0.0


func _process(delta: float) -> void:
	if _flash_left > 0.0:
		_flash_left = maxf(_flash_left - delta, 0.0)
		queue_redraw()


func _draw() -> void:
	var px := _size_px()
	var c := Vector2(px, px) * 0.5
	var t := _flash_left / maxf(float(_tun().get("flash_s", 0.6)), 0.001)
	var accent := ContentMode.hud_accent()
	var alpha := lerpf(float(_tun().get("opacity", 0.7)), 1.0, t)
	draw_circle(c, px * 0.5, Color(0.05, 0.06, 0.08, 0.75 * alpha))
	if ammo >= 0.0:
		var ring := float(_tun().get("ring_px", 3.0))
		var r := px * 0.5 - ring * 0.5
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.18), ring, true)
		if ammo > 0.0:
			var col := Color(accent, 0.55) if reloading else Color(0.96, 0.96, 0.98)
			if not reloading and ammo <= float(_tun().get("low_ammo", 0.25)):
				col = Color(1.0, 0.35, 0.3)
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * ammo, 40, col, ring, true)
	if t > 0.0:
		draw_arc(c, px * 0.5 - 1.5, 0.0, TAU, 40, Color(accent, t), 2.5, true)
	if rounds_line != "":
		var font := ThemeDB.fallback_font
		var fs := int(_tun().get("rounds_font_px", 13))
		var w := font.get_string_size(rounds_line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := Vector2(c.x - w * 0.5, px + 4.0 + fs)
		draw_string(font, at + Vector2(1, 1), rounds_line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.8))
		draw_string(font, at, rounds_line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.96, 0.98, alpha))
	if icon != null:
		draw_texture_rect(icon, Rect2(c - Vector2.ONE * px * 0.32, Vector2.ONE * px * 0.64), false, Color(Color.WHITE.lerp(accent, t), alpha))
