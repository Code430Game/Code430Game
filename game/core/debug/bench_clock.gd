class_name BenchClock
extends RefCounted
## Benchmark timing by the wall clock (fix/bench-wall-clock). The engine's `delta` is capped when a
## frame runs long (every Deck run reported exactly 150 ms as its worst frame), and the lost time
## makes the game run in slow motion instead of showing as a long frame. This records each frame's
## real length from `Time.get_ticks_usec()`, how much game time passed against real time (the
## slow-motion share), and, when the benchmark flies the helicopter, how far and fast it went and
## how long a stick reversal took to turn it around.

const HITCH_MS := 50.0
const WORST_KEPT := 6
const PRINT_HITCH_MS := 250.0

var _last_usec: int = 0
var _wall_ms: PackedFloat32Array = PackedFloat32Array()
var _worst: Array = []  # [ms, at real s, heli speed m/s] of the longest frames, longest first
var _game_s: float = 0.0
var _wall_s: float = 0.0
var _hitches: int = 0
var _lost_s: float = 0.0  # real time the game didn't advance for

var _heli: Node3D = null
var _heli_start := Vector3.INF
var _heli_max_speed := 0.0
var _reverse_dir := Vector3.ZERO  # world direction the stick asks for after the reversal
var _reverse_game_s := -1.0
var _reverse_wall_s := -1.0
var _reversal_game_s := -1.0
var _reversal_wall_s := -1.0
var _reverse_speed := 0.0  # m/s when the stick was flipped


## One benchmark frame: `delta` is the engine's (possibly capped) step in seconds.
func frame(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_usec == 0:
		_last_usec = now
		return
	var wall := (now - _last_usec) / 1_000_000.0
	_last_usec = now
	_wall_ms.append(wall * 1000.0)
	_wall_s += wall
	_game_s += delta
	# Lost time is the running gap between real and game time, not a sum of per-frame deficits:
	# late sampling makes frames alternate long and short, and those even out.
	_lost_s = maxf(_wall_s - _game_s, 0.0)
	if wall * 1000.0 > HITCH_MS:
		_hitches += 1
		if wall * 1000.0 > PRINT_HITCH_MS:
			print("hitch: %.0f ms at %.1f s real" % [wall * 1000.0, _wall_s])  # lands next to whatever froze it
		var speed := 0.0
		if _heli != null and is_instance_valid(_heli):
			speed = Vector2(_heli.linear_velocity.x, _heli.linear_velocity.z).length()
		_worst.append([wall * 1000.0, _wall_s, speed])
		_worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		if _worst.size() > WORST_KEPT:
			_worst.resize(WORST_KEPT)
	if _heli != null and is_instance_valid(_heli):
		_track_heli()


## A frame that isn't play (loading, paused): not counted, and the next frame starts fresh.
func skip() -> void:
	_last_usec = 0


## Follow `heli` (a FlyableHelicopter) for distance, speed and the reversal.
func watch_helicopter(heli: Node3D) -> void:
	_heli = heli
	_heli_start = heli.global_position


## The stick has just been flipped to ask for world direction `dir`; time until it moves that way.
func reversed(dir: Vector3) -> void:
	_reverse_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_reverse_game_s = _game_s
	_reverse_wall_s = _wall_s
	if _heli != null and is_instance_valid(_heli):
		_reverse_speed = Vector2(_heli.linear_velocity.x, _heli.linear_velocity.z).length()


func _track_heli() -> void:
	var v: Vector3 = _heli.linear_velocity
	_heli_max_speed = maxf(_heli_max_speed, Vector2(v.x, v.z).length())
	if _reverse_game_s >= 0.0 and _reversal_game_s < 0.0 and Vector3(v.x, 0.0, v.z).dot(_reverse_dir) > 1.0:
		_reversal_game_s = _game_s - _reverse_game_s
		_reversal_wall_s = _wall_s - _reverse_wall_s


## The summary lines, each starting "benchmark wall:" / "benchmark heli:".
func summary() -> PackedStringArray:
	var out := PackedStringArray()
	var n := _wall_ms.size()
	if n == 0:
		return out
	var sorted := _wall_ms.duplicate()
	sorted.sort()
	var sum := 0.0
	for f in sorted:
		sum += f
	out.append("benchmark wall: %d frames, avg %.2f ms, p99 %.2f ms, max %.1f ms, frames over %d ms %d, game time %.1f s of %.1f s real (%.0f%%), lost %.2f s" % [
		n, sum / n, sorted[int(n * 0.99)], sorted[n - 1], int(HITCH_MS), _hitches,
		_game_s, _wall_s, 100.0 * _game_s / maxf(_wall_s, 0.001), _lost_s,
	])
	if not _worst.is_empty():
		var parts := PackedStringArray()
		for w in _worst:
			parts.append("%.0f ms at %.1f s (%.0f m/s)" % [w[0], w[1], w[2]])
		out.append("benchmark wall: longest frames " + ", ".join(parts))
	if _heli_start != Vector3.INF and is_instance_valid(_heli):
		var d := _heli.global_position - _heli_start
		var reversal := "no reversal asked"
		if _reverse_game_s >= 0.0:
			reversal = ("never turned" if _reversal_game_s < 0.0 else "reversal took %.1f s game, %.1f s real" % [_reversal_game_s, _reversal_wall_s]) + " from %.1f m/s" % _reverse_speed
		out.append("benchmark heli: flown %.0f m (%.0f m up), top speed %.1f m/s, %s" % [Vector2(d.x, d.z).length(), d.y, _heli_max_speed, reversal])
	return out
