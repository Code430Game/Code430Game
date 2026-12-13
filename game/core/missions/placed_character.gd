class_name PlacedCharacter
extends StaticBody3D
## A person standing at a fixed place (add-story-pack): a mission giver built from the
## character pipeline, idling with a slow breathing bob, solid so it can be bumped, and an
## obstacle for walkers. It never walks. An optional companion animal sits beside it.

const BREATH_HZ := 0.25
const BREATH_M := 0.012

var profile: Dictionary = {}
var companion: String = ""  # "dog": sits at the giver's right

var _rig: CharacterRig
var _t: float = 0.0


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.75
	shape.shape = capsule
	shape.position.y = 0.875
	add_child(shape)
	_rig = CharacterRig.new()
	_rig.name = "Rig"
	_rig.profile = profile
	add_child(_rig)
	if companion == "dog":
		var dog := MissionItem.make("dog")
		dog.name = "Companion"
		dog.position = Vector3(0.7, 0.0, 0.2)
		add_child(dog)


func _process(delta: float) -> void:
	_t += delta
	if _rig != null:
		_rig.position.y = sin(_t * TAU * BREATH_HZ) * BREATH_M
		_rig.advance(delta, 0.0)
