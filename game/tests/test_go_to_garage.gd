extends GdUnitTestSuite
## "Go to" a garage (#390, #389, #392, #393): an underground garage's place is the middle of its
## outline, under the building above it, and arriving there stood the player inside that building.
## It arrives at the top of the garage's ramp, on the street, facing down it.

const BED := preload("res://scenes/play_testbed.gd")


func _box(x0: float, z0: float, x1: float, z1: float) -> BuildingBuilder.Building:
	var b := BuildingBuilder.Building.new()
	b.rings = [PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])]
	return b


func _garage(lot_id: String, start: Vector3, dir: Vector2) -> GarageBuilder.Garage:
	var g := GarageBuilder.Garage.new()
	g.lot = ParkingLotBuilder.Lot.new()
	g.lot.id = lot_id
	var r := GarageBuilder.Ramp.new()
	r.start = start
	r.dir = dir
	g.ramps.append(r)
	return g


func test_arrives_at_the_top_of_the_ramp_facing_down_it() -> void:
	var buildings: Array[BuildingBuilder.Building] = [_box(-20, 10, 20, 40)]  # the building over the garage
	var garages: Array[GarageBuilder.Garage] = [_garage("garage:g1", Vector3(0, 60, 0), Vector2(0, 1))]
	var got: Array = BED.garage_arrival("garage:g1", garages, buildings)
	assert_vector(got[0]).is_equal(Vector3(0, 60, 0))
	var facing := Vector3(0, 0, -1).rotated(Vector3.UP, float(got[1]))  # the player's forward for a yaw
	assert_vector(facing).is_equal_approx(Vector3(0, 0, 1), Vector3.ONE * 0.001)


func test_a_ramp_starting_under_a_building_backs_out_until_clear() -> void:
	var buildings: Array[BuildingBuilder.Building] = [_box(-20, -5, 20, 40)]  # an arcade over the driveway's end
	var garages: Array[GarageBuilder.Garage] = [_garage("garage:g1", Vector3(0, 60, 0), Vector2(0, 1))]
	var got: Array = BED.garage_arrival("garage:g1", garages, buildings)
	var at: Vector3 = got[0]
	assert_bool(BED._in_a_building(Vector2(at.x, at.z), buildings, BED.GO_TO_CLEAR_M)).is_false()
	assert_float(at.z).is_less(-5.0)  # backed up the driveway, away from the ramp


func test_a_garage_without_a_ramp_keeps_the_old_arrival() -> void:
	var g := _garage("garage:g1", Vector3.ZERO, Vector2(0, 1))
	g.ramps.clear()
	var garages: Array[GarageBuilder.Garage] = [g]
	var none: Array[BuildingBuilder.Building] = []
	assert_array(BED.garage_arrival("garage:g1", garages, none)).is_empty()
	assert_array(BED.garage_arrival("garage:other", garages, none)).is_empty()


func test_a_driveway_built_over_the_whole_way_back_gives_no_ramp_arrival() -> void:
	var buildings: Array[BuildingBuilder.Building] = [_box(-20, -40, 20, 40)]  # covers 30 m of the way back
	var garages: Array[GarageBuilder.Garage] = [_garage("garage:g1", Vector3(0, 60, 0), Vector2(0, 1))]
	assert_array(BED.garage_arrival("garage:g1", garages, buildings)).is_empty()
	var none: RoadGraph = null
	assert_array(BED.garage_destination(Vector3.ZERO, "garage:g1", garages, buildings, none)).is_empty()


func test_no_garage_in_centretown_lands_the_player_in_a_building() -> void:
	var pack := SharedPacks.get_pack("code430.ottawa-centretown")
	assert_object(pack).is_not_null()
	if pack == null:
		return
	var places := Services.garage_places(pack.parking_lots, pack.graph)
	assert_int(places.size()).is_greater(5)
	for p in places:
		# The caller's path: the ramp top, or the nearest street when the ramp has no clear top.
		var got: Array = BED.garage_destination(p.at, p.id, pack.garages, pack.buildings, pack.graph)
		assert_array(got).override_failure_message("Go to %s ('%s') has no destination" % [p.id, p.name]).is_not_empty()
		if got.is_empty():
			continue
		var at: Vector3 = got[0]
		assert_bool(BED._in_a_building(Vector2(at.x, at.z), pack.buildings, 0.0)).override_failure_message("Go to %s ('%s') arrives inside a building at %s" % [p.id, p.name, at]).is_false()
		# On the terrain, or on a road under it (City Hall P2's ramp starts on an underground driveway).
		var road: Dictionary = pack.graph.nearest_edge(at, 5.0)
		var off := absf(at.y - pack.ground_height(at.x, at.z))
		if not road.is_empty():
			off = minf(off, absf(at.y - (road["point"] as Vector3).y))
		assert_float(off).override_failure_message("Go to %s ('%s') arrives %.1f m off the ground at %s" % [p.id, p.name, off, at]).is_less(3.0)
