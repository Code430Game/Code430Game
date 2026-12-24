extends GdUnitTestSuite
## A lost release left `fire` pressed with nothing held, and the gun fired on its own until a
## restart (#454). The shooter only fires while an input bound to `fire` is really held.


func after_test() -> void:
	Input.action_release("fire")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()


func test_a_fire_action_with_nothing_held_is_released_and_does_not_fire() -> void:
	var shooter: Shooter = auto_free(Shooter.new())
	Input.action_press("fire")  # pressed, as a lost release leaves it, with no device down
	assert_bool(shooter.fire_held()).is_false()
	assert_bool(Input.is_action_pressed("fire")).is_false()


func test_a_held_mouse_button_fires() -> void:
	var shooter: Shooter = auto_free(Shooter.new())
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	assert_bool(Input.is_action_pressed("fire")).is_true()
	assert_bool(shooter.fire_held()).is_true()


func test_a_rebound_key_counts_as_held() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	InputMap.action_add_event("fire", key)
	var down := key.duplicate() as InputEventKey
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	assert_bool(Shooter.bound_input_down("fire")).is_true()
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	InputMap.action_erase_event("fire", key)
	assert_bool(Shooter.bound_input_down("fire")).is_false()
