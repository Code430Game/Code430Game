extends GdUnitTestSuite
## add-story-pack 1.4: the pug and the cat load with their clips, stand at a real animal's size
## on y = 0 facing -Z like the characters, one-shot clips hold, a cat wears the coat it is given
## (or one picked from a seed), and the giver's companion is the pug.


## The box round the skeleton's bones at rest, in world space (a skinned mesh's own AABB is the
## bind pose's, not where the bones put it).
func _bounds(n: Node3D) -> AABB:
	var skel: Skeleton3D = n.find_children("*", "Skeleton3D", true, false)[0]
	var out := AABB(skel.global_transform * skel.get_bone_global_rest(0).origin, Vector3.ZERO)
	for i in range(skel.get_bone_count()):
		out = out.expand(skel.global_transform * skel.get_bone_global_rest(i).origin)
	return out


func _animal(kind: String, coat: String = "") -> Animal:
	var a: Animal = auto_free(Animal.make(kind, coat))
	add_child(a)
	return a


func test_the_pug_has_its_clips_and_a_pugs_size() -> void:
	var a := _animal("pug")
	for c in ["Idle", "Walk", "WalkSlow", "Run", "Jump", "Death"]:
		assert_array(a.clips()).contains([c])
	assert_str(a.clip).is_equal("Idle")
	var b := _bounds(a)  # bones: the head's top and the feet's ends fall inside the skin
	assert_float(b.end.y).is_between(0.2, 0.36)
	assert_float(b.position.y).is_between(-0.03, 0.05)
	assert_float(b.size.z).is_greater(b.size.x)  # long, not wide


func test_the_cat_has_its_clips_and_a_cats_size() -> void:
	var a := _animal("cat")
	for c in ["Idle", "Walk", "Run", "Pounce", "Flinch", "Leap", "Sit"]:
		assert_array(a.clips()).contains([c])
	var b := _bounds(a)
	assert_float(b.size.z).is_between(0.3, 0.6)  # head to tail tip
	assert_float(b.end.y).is_between(0.3, 0.55)
	assert_float(b.position.y).is_between(-0.03, 0.08)


func test_both_face_minus_z() -> void:
	for kind in ["pug", "cat"]:
		var a := _animal(kind)
		var head: Node3D = null
		var skel: Skeleton3D = a.find_child("*", true, false) as Skeleton3D
		for s: Skeleton3D in a.find_children("*", "Skeleton3D", true, false):
			skel = s
		var idx := skel.find_bone("Head")
		var at := skel.global_transform * skel.get_bone_global_rest(idx).origin
		assert_float(at.z).override_failure_message("%s's head is not toward -Z" % kind).is_less(-0.05)


func test_one_shot_clips_hold_and_the_rest_loop() -> void:
	var a := _animal("cat")
	a.play("Pounce")
	var ap: AnimationPlayer = a.find_child("AnimationPlayer", true, false)
	assert_int(ap.get_animation("Pounce").loop_mode).is_equal(Animation.LOOP_NONE)
	a.play("Walk")
	assert_int(ap.get_animation("Walk").loop_mode).is_equal(Animation.LOOP_LINEAR)
	a.play("Nope")
	assert_str(a.clip).is_equal("Walk")


func test_a_cat_wears_its_coat() -> void:
	var a := _animal("cat", "ginger")
	var mi: MeshInstance3D = a.find_children("*", "MeshInstance3D", true, false)[0]
	var m := mi.get_surface_override_material(0) as StandardMaterial3D
	assert_object(m).is_not_null()
	assert_str(m.albedo_texture.resource_path).ends_with("cat_coats/ginger.png")
	assert_str(Animal.coat_for(7)).is_equal(Animal.coat_for(7))
	var seen := {}
	for s in range(10):
		seen[Animal.coat_for(s)] = true
	assert_int(seen.size()).is_equal(Animal.COATS.size())


func test_the_givers_companion_is_the_pug() -> void:
	var g: PlacedCharacter = auto_free(PlacedCharacter.new())
	g.companion = "dog"
	add_child(g)
	var dog := g.find_child("Companion", false, false)
	assert_object(dog).is_instanceof(Animal)
	assert_str((dog as Animal).kind).is_equal("pug")
