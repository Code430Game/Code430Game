class_name RotorVoice
extends Node3D
## A helicopter heard from outside: the rotor's thump from where the helicopter is, so a
## player on the ground (or a co-op partner) hears it come and go. Noise in sharp beats, like
## the pilot's rotor, over a low thump for weight. Set `level` (0 silent .. 1 flying) each frame.

const BEATS_HZ := 17.5
const THUMP_HZ := 52.0
const UNIT_SIZE_M := 40.0  # full volume this close; it falls off with distance past it
const VOLUME_DB := 2.0

var level: float = 0.0
var _player: AudioStreamPlayer3D
var _phase: float = 0.0
var _thump_phase: float = 0.0
var _noise_state: Array = [0x2c41]


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return  # no audio device: the level is still kept, for tests
	_player = Synth.make_player_3d("SFX", VOLUME_DB, UNIT_SIZE_M)
	add_child(_player)
	_player.play()


## One sample at full level: `noise` (-1..1) gated by the beat at `phase`, plus the thump.
static func sample(phase: float, thump_phase: float, noise: float) -> float:
	var beat := maxf(sin(phase), 0.0)
	return noise * pow(beat, 3.0) * 0.45 + sin(thump_phase) * pow(beat, 4.0) * 0.4


func _process(_delta: float) -> void:
	if _player == null or level <= 0.0:
		return  # let the buffer run dry: silence costs nothing
	var pb := _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var frames := pb.get_frames_available()
	var buf := PackedVector2Array()
	buf.resize(frames)
	var step := TAU * BEATS_HZ * maxf(level, 0.3) / Synth.MIX_RATE
	var thump_step := TAU * THUMP_HZ / Synth.MIX_RATE
	for i in range(frames):
		_phase = FlyableHelicopter.advance_phase(_phase, step)
		_thump_phase = FlyableHelicopter.advance_phase(_thump_phase, thump_step)
		var s := sample(_phase, _thump_phase, Synth.noise(_noise_state)) * level
		buf[i] = Vector2(s, s)
	pb.push_buffer(buf)
