class_name Animal
extends Node3D
## A pug or a cat from assets/animals (add-story-pack): the model with its clips, played by name.
## Faces -Z and stands on y = 0, like the characters. A cat wears one of the coats in
## assets/animals/cat_coats, picked by `coat` or from a seed so a gang isn't all one colour.
## Clips: pug Idle, Walk, WalkSlow, Run, Jump, Death; cat Idle, Walk, Run, Pounce, Flinch, Leap, Sit.

const MODELS := {
	"pug": preload("res://assets/animals/pug.glb"),
	"cat": preload("res://assets/animals/cat.glb"),
}
const COATS: PackedStringArray = ["grey", "black", "ginger", "white", "brown"]
const COAT_DIR := "res://assets/animals/cat_coats/%s.png"
## Clips that play once and hold their last frame; the rest loop.
const ONE_SHOT: PackedStringArray = ["Pounce", "Flinch", "Leap", "Jump", "Death"]

var kind: String = "pug"
var coat: String = ""  # a cat's coat; "" keeps the model's own (grey)
var clip: String = ""  # the clip playing
## Each animal's own pace and stride (from `seed`): a crew never walks or runs in step.
var seed: int = 0
var pace: float = 1.0
var _rng := RandomNumberGenerator.new()

var _player: AnimationPlayer


## A new animal of `animal_kind` ("pug", "cat") in `animal_coat`, not yet in the tree.
static func make(animal_kind: String, animal_coat: String = "") -> Animal:
	var a := Animal.new()
	a.kind = animal_kind
	a.coat = animal_coat
	a.name = animal_kind.capitalize()
	return a


## The coat for a seed: every cat of a gang gets its own, the same each time.
static func coat_for(seed: int) -> String:
	return COATS[posmod(seed, COATS.size())]


func _ready() -> void:
	var scene: PackedScene = MODELS.get(kind, MODELS["pug"])
	var model := scene.instantiate()
	model.name = "Model"
	add_child(model)
	_player = model.find_child("AnimationPlayer", true, false)
	_rng.seed = seed
	pace = _rng.randf_range(0.9, 1.1)
	if _player != null:
		_player.speed_scale = pace
	if kind == "cat" and coat != "" and COATS.has(coat):
		_wear(model, load(COAT_DIR % coat))
	play("Idle")


## Plays `name` (looping unless it is a one-shot); does nothing for a clip the model lacks.
func play(name_: String, blend_s: float = 0.15) -> void:
	if _player == null or not _player.has_animation(name_):
		return
	var anim := _player.get_animation(name_)
	anim.loop_mode = Animation.LOOP_NONE if ONE_SHOT.has(name_) else Animation.LOOP_LINEAR
	_player.play(name_, blend_s)
	if not ONE_SHOT.has(name_) and anim.length > 0.0:
		_player.seek(_rng.randf() * anim.length, false)  # start somewhere in the cycle
	clip = name_


## The clips the model carries (empty until it is in the tree).
func clips() -> PackedStringArray:
	return _player.get_animation_list() if _player != null else PackedStringArray()


func _wear(model: Node, tex: Texture2D) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in range(mi.mesh.get_surface_count()):
			var base := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if base == null:
				continue
			var m := base.duplicate() as StandardMaterial3D
			m.albedo_texture = tex
			mi.set_surface_override_material(i, m)
