class_name Synth
extends RefCounted
## Procedural audio helpers around AudioStreamGenerator: every sound in the game is made
## here at runtime, so the repo ships no audio assets. Each voice owns a generator stream
## and fills its playback buffer each frame from a small set of oscillators and noise.

const MIX_RATE := 22050.0
const BUFFER_S := 0.1
const KEEP_AFTER_EXIT_S := 0.5  # at least this long on the wall clock, a few audio mixes
const KEEP_CAP_S := 10.0
const OWN_REFS := 3  # references _releasable itself sees when only the retired list holds a playback  # at most this long, even if something still holds the playback

## Generators whose player has left the tree: [stream, playback or null, earliest ms, latest ms].
static var _retired: Array = []
static var _draining: bool = false


## A player with a generator stream on `bus`, ready to be fed.
static func make_player(bus: String, volume_db: float = 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_S
	p.stream = gen
	p.bus = bus
	p.volume_db = volume_db
	p.tree_exiting.connect(_outlive_playback.bind(gen, p))
	return p


## A positional player with a generator stream (sounds others hear from where they are).
static func make_player_3d(bus: String, volume_db: float = 0.0, unit_size: float = 10.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_S
	p.stream = gen
	p.bus = bus
	p.volume_db = volume_db
	p.unit_size = unit_size
	p.tree_exiting.connect(_outlive_playback.bind(gen, p))
	return p


## Godot's generator playback holds only a raw pointer to its stream and reads it on the audio
## thread every mix, and a player's stop reaches that thread a mix later. Freeing the player
## right away freed the stream under the mixer (signal 11 on the audio thread in CI), so the
## stream is kept after its player leaves the tree until the audio server has let go of the
## playback (we hold the only reference left), and at least KEEP_AFTER_EXIT_S on the wall clock.
## The old fixed 0.5 s timer counted frame time, so after one long teardown frame it could
## expire before the mixer's last mix: the occasional exit 134 in gdUnit runs.
static func _outlive_playback(gen: AudioStreamGenerator, player: Node) -> void:
	var playback: Variant = null
	if player != null and player.has_method("has_stream_playback") and bool(player.call("has_stream_playback")):
		playback = player.call("get_stream_playback")
	var now := Time.get_ticks_msec()
	_retired.append([gen, playback, now + int(KEEP_AFTER_EXIT_S * 1000.0), now + int(KEEP_CAP_S * 1000.0)])
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and not _draining:
		_draining = true
		tree.process_frame.connect(_drain_retired)


## Releases retired generators once nothing but this list holds their playback (or at the cap).
static func _drain_retired() -> void:
	var now := Time.get_ticks_msec()
	_retired = _retired.filter(func(e: Array) -> bool: return not _releasable(e, now))
	if _retired.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.process_frame.is_connected(_drain_retired):
			tree.process_frame.disconnect(_drain_retired)
		_draining = false


static func _releasable(e: Array, now: int) -> bool:
	if now >= int(e[3]):
		return true
	if now < int(e[2]):
		return false
	var playback: Variant = e[1]
	# Our own references, counted from here: the list's entry, the local `playback` and the cast's
	# temporary (measured; test_audio checks it). More means the audio server (or the player)
	# still has it.
	return playback == null or not (playback is RefCounted) or (playback as RefCounted).get_reference_count() <= OWN_REFS


## Retired generators still held (tests).
static func retired_count() -> int:
	return _retired.size()


## Engine pitch in Hz for a speed in m/s and throttle 0..1: an idle, rising with speed as
## if through gears, plus a little lift under throttle.
static func engine_hz(speed_mps: float, throttle: float) -> float:
	var gear := fmod(speed_mps, 9.0) / 9.0  # each "gear" spans 9 m/s and the revs climb within it
	var band := clampf(speed_mps / 9.0, 0.0, 4.0)
	return 55.0 + 25.0 * band + 70.0 * gear + 30.0 * throttle


## Impact loudness 0..1 for a collision speed in m/s.
static func impact_gain(speed_mps: float) -> float:
	return clampf((speed_mps - 1.5) / 14.0, 0.0, 1.0)


## A rolling-noise gain 0..1 for a speed in m/s.
static func tyre_gain(speed_mps: float) -> float:
	return clampf(speed_mps / 25.0, 0.0, 1.0)


## Pseudo-random noise sample in -1..1 from a running state (xorshift).
static func noise(state: Array) -> float:
	var x: int = state[0]
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	x &= 0xFFFFFFFF
	state[0] = x
	return float(x) / 2147483648.0 - 1.0
