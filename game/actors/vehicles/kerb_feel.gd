class_name KerbFeel
extends RefCounted
## What the local driver feels and hears with wheels on a race track's kerb (add-track-kerbs):
## the controller's motors, a buzz whose pitch follows the speed, and a small camera shake. Local
## to each player; the kerb itself is plain solid ground, the same for every peer.

const PULSE_S := 0.12  # each motor pulse; renewed while on the kerb, so it stops by itself

var amount: float = 0.0  # 0..1 this step
var _renew_s: float = 0.0


## 0 off the kerbs, up to 1 with half the wheels on one at speed.
static func strength(car: VehicleBody3D, kerbs: TrackKerbs) -> float:
	if car == null or kerbs == null or kerbs.strips.is_empty():
		return 0.0
	var on := 0
	var wheels := 0
	for w in car.get_children():
		if w is VehicleWheel3D:
			wheels += 1
			if w.is_in_contact() and kerbs.contains(w.get_contact_point()):
				on += 1
	if on == 0:
		return 0.0
	var speed := car.linear_velocity.length() / float(TrackKerbs.rules()["feel"]["full_speed_mps"])
	return clampf(2.0 * on / wheels, 0.0, 1.0) * clampf(speed, 0.0, 1.0)


## Steps the feel for the car the local player drives (null on foot).
func step(car: VehicleBody3D, kerbs: TrackKerbs, audio: VehicleAudio, camera: ChaseCamera, delta: float) -> void:
	amount = strength(car, kerbs)
	var feel: Dictionary = TrackKerbs.rules().get("feel", {})
	if audio != null:
		audio.kerb = amount * float(feel.get("sound", 0.0))
		audio.kerb_ridge_m = float(feel.get("ridge_m", 0.5))
	if camera != null:
		camera.shake_m = amount * float(feel.get("camera_m", 0.0))
	_renew_s -= delta
	if amount > 0.0 and _renew_s <= 0.0:
		_renew_s = PULSE_S * 0.5
		for pad in Input.get_connected_joypads():
			Input.start_joy_vibration(pad, amount * float(feel["weak_motor"]), amount * float(feel["strong_motor"]), PULSE_S)
