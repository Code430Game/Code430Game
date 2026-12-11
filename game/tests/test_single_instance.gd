extends GdUnitTestSuite

const SingleInstance := preload("res://core/app/single_instance.gd")


func test_a_second_claim_fails_until_the_first_is_released() -> void:
	# Port 0 lets the OS pick a free port, so parallel test runs never share one.
	var first := SingleInstance.claim(0)
	assert_object(first).is_not_null()
	var port := first.get_local_port()
	assert_int(port).is_greater(0)
	assert_object(SingleInstance.claim(port)).is_null()
	first.close()
	var again := SingleInstance.claim(port)
	assert_object(again).is_not_null()
	again.close()
