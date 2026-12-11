extends GdUnitTestSuite

const SingleInstance := preload("res://core/app/single_instance.gd")
const TEST_PORT := 43019


func test_a_second_claim_fails_until_the_first_is_released() -> void:
	var first := SingleInstance.claim(TEST_PORT)
	assert_object(first).is_not_null()
	assert_object(SingleInstance.claim(TEST_PORT)).is_null()
	first.close()
	var again := SingleInstance.claim(TEST_PORT)
	assert_object(again).is_not_null()
	again.close()
