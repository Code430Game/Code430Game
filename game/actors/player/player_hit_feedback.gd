class_name PlayerHitFeedback
extends Node
## Presents accepted hits for the local victim. CharacterImpactEffects owns the contact
## rendering. The kick, HUD and two SFX voices are independent of the contact draw budget.

const DATA_PATH := "res://actors/combat/player_hit_feedback.json"
const IMPACT_DB := -10.0
const BREATH_DB := -24.0
const AUDIO_RATE := 16000
const PCM_PEAK := 32767.0
const BREATH_S := 2.35
const IMPACT_S := 0.18

var player: Player
var hud: PlayerHitHUD
var paint_palette: Array = []
var data: Dictionary = {}
var effects: CharacterImpactEffects
var _impact: AudioStreamPlayer
var _breath: AudioStreamPlayer
var _streams: Dictionary = {}


func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	hud.duration_s = float(data["indicator_s"])
	hud.fade_s = float(data["indicator_fade_s"])
	hud.injury_blend_s = float(data["injury_blend_s"])
	effects = CharacterImpactEffects.new()
	add_child(effects)
	_impact = AudioStreamPlayer.new()
	_impact.bus = &"SFX"
	_impact.volume_db = IMPACT_DB
	add_child(_impact)
	_breath = AudioStreamPlayer.new()
	_breath.bus = &"SFX"
	_breath.volume_db = BREATH_DB
	_breath.stream = _make_voice("breath")
	add_child(_breath)
	player.hit_feedback_cleared.connect(clear)
	player.low_health_changed.connect(_on_low_health_changed)
	ContentMode.mode_changed.connect(_on_mode_changed)


## Uses the tagged impact family, falling back to dry feedback if no entry is allowed.
func variant_for(impact: String) -> Dictionary:
	var item: Dictionary = data["impacts"].get(impact, {})
	var variants: Dictionary = item.get("variants", {}).duplicate()
	variants["fallback"] = data["fallback"]
	var selected: Dictionary = ContentMode.pick_variant({"id": "player_" + impact, "variants": variants})
	if bool(selected.get("lethal", false)) and not ContentMode.flag("lethal_weapons"):
		return data["fallback"]
	return selected


## Restraint and larger hits use the heavy pose. A paint tag uses the light pose.
func severity(hit: PlayerHit, applied_damage: float) -> String:
	var cutoff: float = player.max_health * float(data["heavy_damage_fraction"])
	return "heavy" if hit.restraint_s > 0.0 or (applied_damage > 0.0 and applied_damage >= cutoff) else "light"


## Shows an accepted hit. A terminal hit leaves a HUD/audio cue beside the wasted banner.
func present(hit: PlayerHit, sector: String, contact: Vector3, toward: Vector3,
		strength: String, terminal: bool) -> void:
	if player.is_driving():
		return
	var variant: Dictionary = variant_for(hit.impact)
	hud.show_hit(sector)
	_play_impact(str(variant["sound"]))
	if terminal:
		return
	var pose: Dictionary = data["poses"][variant["pose"]][strength]
	player.react_to_hit(toward, pose, float(data[strength + "_pose_s"]), strength == "heavy")
	var paint_color := Color.WHITE
	if not paint_palette.is_empty():
		var paint: Array = paint_palette[posmod(hit.tag_count - 1, paint_palette.size())]
		paint_color = Color(float(paint[0]), float(paint[1]), float(paint[2]))
	effects.play(player.rig(), contact, toward, variant, data, paint_color)


## Clears the active direction cue, impact audio and body effects.
func clear() -> void:
	hud.clear_hit()
	_impact.stop()
	effects.clear()


func _on_low_health_changed(active: bool, _fraction: float) -> void:
	var injury: Dictionary = ContentMode.pick_variant(data["injury"]) if active else {}
	hud.set_injury(active, Color.html(injury.get("edge", "#393c46")))
	if active and not _breath.playing:
		_breath.play()
	elif not active:
		_breath.stop()


func _on_mode_changed(_id: String) -> void:
	_on_low_health_changed(player.is_low_health(), 0.0)


func _play_impact(voice: String) -> void:
	if not _streams.has(voice):
		_streams[voice] = _make_voice(voice)
	_impact.stream = _streams[voice]
	_impact.play()


# Short placeholders use the existing synth noise source and a separate victim voice on SFX.
func _make_voice(voice: String) -> AudioStreamWAV:
	var is_breath: bool = voice == "breath"
	var duration: float = BREATH_S if is_breath else IMPACT_S
	var frames: int = roundi(duration * AUDIO_RATE)
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	var seed: Array = [0x2545F491]
	var filtered: float = 0.0
	for frame in range(frames):
		var t: float = float(frame) / AUDIO_RATE
		var noise: float = Synth.noise(seed)
		filtered = lerpf(filtered, noise, 0.12)
		var value: float
		match voice:
			"breath":
				var cycle: float = t / duration
				var inhale: float = sin(PI * clampf(cycle / 0.43, 0.0, 1.0))
				var exhale: float = sin(PI * clampf((cycle - 0.49) / 0.47, 0.0, 1.0))
				value = (filtered * 1.3 + noise * 0.08) * (inhale + exhale * 0.8)
			"pop":
				value = sin(TAU * (235.0 - 400.0 * t) * t) * exp(-45.0 * t) * 0.65 + noise * exp(-75.0 * t) * 0.22
			"snap":
				value = (noise * 0.5 + filtered) * exp(-48.0 * t) * sin(PI * minf(t / 0.12, 1.0))
			"crackle":
				value = (noise * 0.46 + sin(TAU * (940.0 - 3400.0 * t) * t) * 0.34) * exp(-25.0 * t)
			_:
				value = sin(TAU * 94.0 * t) * exp(-30.0 * t) * 0.72 + filtered * exp(-22.0 * t) * 0.58
		pcm.encode_s16(frame * 2, roundi(clampf(value, -1.0, 1.0) * PCM_PEAK))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = AUDIO_RATE
	stream.data = pcm
	if is_breath:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = frames
	return stream
