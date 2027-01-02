class_name MapPack
extends RefCounted
## Loads a data-only map pack and turns it into chunk scene nodes.
##
## Chunk layout (one Node3D per 256 m chunk, named "chunk_<cx>_<cz>"):
##   roads_lod0, roads_lod1, junctions_lod0, terrain_lod0/1/2  (MeshInstance3D)
##   collision  (StaticBody3D with trimesh shapes from roads, junctions, terrain LOD0)
## Visibility ranges implement the LODs. GLB chunks written by PackBuilder use the
## same names, so the loader can consume either.

const ROAD_LOD0_END_M := 500.0
const ROAD_LOD1_END_M := 3000.0
const TERRAIN_LOD0_END_M := 400.0
const TERRAIN_LOD1_END_M := 1200.0
const TERRAIN_LOD2_END_M := 6000.0
const BUILDING_LOD0_END_M := 600.0
const BUILDING_LOD1_END_M := 2500.0
const LOD_FADE_M := 40.0
## Detail tiers a chunk can be built at. FAR carries only the meshes visible from a distance
## (terrain LOD1/LOD2, roads LOD1, buildings LOD1, water); NEAR adds LOD0 detail and collision.
enum Tier { NONE = 0, FAR = 1, NEAR = 2 }
## Child names that only exist at the NEAR tier (dropped on a downgrade).
const NEAR_ROLES := ["roads_lod0", "junctions_lod0", "markings_lod0", "barriers_lod0", "bridges_lod0", "garages_lod0", "garage_lights", "tunnel_lights", "sidewalks_lod0", "underpasses_lod0", "buildings_lod0", "terrain_lod0", "collision", "water_floor", "parking_markings_lod0", "parking_props_lod0", "parking_signs", "yards_lod0", "yards_props_lod0", "yards_shrubs_lod0"]
const SPAWN_MIN_EDGE_M := 150.0  # spawn edges shorter than this are usually bbox stubs
const WATER_LAYER_BIT := 2  # physics layer 2: wading floors; only people carry it in their mask
const WADE_DEPTH_M := 1.0  # how far below the surface a person stands in water

var pack_dir: String = ""
var manifest: Dictionary = {}
var ads: Array = []  # billboard ads from ads.v0.json, if the pack has any
var graph: RoadGraph
var terrain_index: Dictionary = {}
var junctions: Dictionary = {}
var road_meshes: RoadMeshBuilder.Result
var road_material: Material
var terrain_material: Material
var water_material: Material
var water_polygons: Array[WaterBuilder.WaterPolygon] = []
var water_chunks: Dictionary = {}  # Vector2i -> RoadMeshBuilder.ChunkTriangles
var marking_material: Material
var marking_chunks: Dictionary = {}  # Vector2i -> RoadMeshBuilder.ChunkTriangles
var _crossing_chunks: Dictionary = {}
var _crossing_paint_lift_m: float = 0.0
var marking_visible_to_m: float = 350.0
var building_material: Material
var buildings: Array[BuildingBuilder.Building] = []
var building_chunks: Dictionary = {"lod0": {}, "lod1": {}}
class FacadeChunk:
	var cells: Dictionary
	var base: Array
	var far: Array


class FacadeLoad:
	var layout: FacadeChunk
	var cache_hit: bool
	var stored: bool
	var tiling_started_usec: int
	var tiling_usec: int

## Said on the loading screen while a cold cache is built.
const CACHE_BUILD_NOTE := "(building the city cache: first launch after an update)"
static var _facade_tiling_mutex := Mutex.new()
var _cold_mutex := Mutex.new()
var _cold_coords: Array[Vector2i] = []
var _cold_done := 0
var _cold_failed := 0

var facade_bounds: Dictionary[Vector2i, Rect2] = {}
var facade_chunks: Dictionary[Vector2i, FacadeChunk] = {}
var facade_entrances: Dictionary[String, FacadeTiler.DoorAssembly] = {}
## A box's six faces as corner indices (bit 1 = +x, 2 = +y, 4 = +z).
const BOX_QUADS := [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]

var facade_cache: FacadeCache
var _facade_buildings: Dictionary[Vector2i, Array] = {}
var _facade_neighbours: Dictionary[Vector2i, Array] = {}
var _facade_openings: Dictionary = {}
var _building_clearance: BuildingRoadClearance
var _facade_cache_mutex := Mutex.new()
var sidewalk_material: Material
var sidewalk_chunks: Dictionary = {}
var _sidewalk_bank_edges: Dictionary = {}
var underpass_chunks: Dictionary = {}
var _garage_aprons: Dictionary = {}
var garage_entrances: Dictionary = {}  # Vector2i -> exposed ramp, mouth and apron footprints
var terrain_holes: Dictionary = {}  # chunk -> strips cut from the terrain under tunnels
var underpass_material: Material = UnderpassBuilder.material()
var barrier_material: Material
var barriers: Array[BarrierBuilder.Barrier] = []
var barrier_chunks: Dictionary = {}
var curb_chunks: Dictionary = {}
var bridges: Array[BridgeBuilder.Bridge] = []
var bridge_chunks: Dictionary = {}
var bridge_material: Material
var garages: Array[GarageBuilder.Garage] = []
var garage_chunks: Dictionary = {}  # chunk -> ChunkTriangles (ramps, doors, garage boxes)
var garage_light_chunks: Dictionary = {}
## chunk -> ChunkTriangles: the lights along road tunnel ceilings (update-tunnel-looks).
var tunnel_light_chunks: Dictionary = {}
var garage_material: Material
var garage_light_material: Material
var vegetation_chunks: Dictionary = {}  # chunk -> {"trees", "bushes"} rows, priority order
var green_areas: Array = []  # for the maps, and never paved
var city_ground: CityGround  # which ground is drawn as pavement (add-paved-city-ground)
var services: Array[Services.Place] = []  # police stations, hospitals, fire stations, helipads
var turfs: Array[Turf] = []  # ground a faction holds (add-hostile-gang)
var storefronts: Array = []  # storefronts.v0.json bays (add-shop-signs); ShopSigns draws them
var parking_lots: Array[ParkingLotBuilder.Lot] = []
var showroom_lots := PackedStringArray()  # lot ids showing every vehicle, in order (add-race-tracks)
var parking_chunks: Dictionary = {}  # Vector2i -> Array of lots overlapping the chunk
var yard_chunks: Dictionary = {}  # Vector2i -> {"yards", "fences"} (YardBuilder.by_chunk)


## The pack ids of the districts played together (add-district-stitching); empty for one.
var districts: PackedStringArray = []
var _district_rects: Array[Rect2i] = []  # a district set's borders, for the extent
var _extent: MapExtent = null
## Why the districts asked for couldn't be played together ("" when they could).
var set_refusal: String = ""
## How many border crossings joined between the districts.
var joined_crossings: int = 0
## How far a load or load_districts has got, 0 to 1, and what it is on: a loading screen reads
## these from the main thread while the load runs on another.
var progress: float = 0.0
var progress_text: String = ""
var _sink: MapPack = null  # a district part reports into the set loading it
var _span := Vector2(0.0, 1.0)  # the part of the set's bar this load fills
var _content_hash: String = ""  # cached per load: the pack files cannot change underneath a loaded pack
var content_hash_runs: int = 0  # how many times the files were hashed, for tests


## Loads manifest, graph, and terrain index from a pack folder. Returns false on failure.
func load(dir: String) -> bool:
	if _sink == null:
		step_times = []
		_step_at_us = 0
	districts = []
	_district_rects = []
	_extent = null
	pack_dir = dir
	_content_hash = ""
	_height_chunks.clear()
	_garage_aprons.clear()
	garage_entrances.clear()
	var manifest_path := dir.path_join("pack.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("MapPack: cannot read %s" % manifest_path)
		return false
	manifest = parsed
	ads = []
	var ads_path := dir.path_join("ads.v0.json")
	if FileAccess.file_exists(ads_path):
		var ads_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ads_path))
		if ads_parsed is Dictionary:
			ads = ads_parsed.get("ads", [])
	if manifest.get("type", "") != "map":
		push_error("MapPack: %s is not a map pack" % manifest.get("id", dir))
		return false
	_step(0.0, "roads")
	# A district of a set reads the data only: the set builds the meshes once, for the whole map.
	var part := _sink != null
	if part:
		var graph_path := dir.path_join("road_graph.v0.json")
		_graph_dict = _read_json(graph_path)
		if _graph_dict.is_empty():
			push_error("MapPack: cannot read %s (missing, or not a JSON object)" % graph_path)
		graph = RoadGraph.from_dict(_graph_dict) if not _graph_dict.is_empty() else null
	else:
		graph = RoadGraph.load_from_file(dir.path_join("road_graph.v0.json"))
	if graph == null:
		return false
	terrain_index = TerrainBuilder.load_index(dir)
	_step(0.15, "junctions")
	junctions = JunctionBuilder.build_all(graph)
	_step(0.3, "water and markings")
	road_material = _road_material()
	terrain_material = _terrain_material()
	water_material = WaterBuilder.material()
	water_polygons = WaterBuilder.load_polygons(dir)
	water_chunks = WaterBuilder.build(water_polygons)
	_step(0.35, "markings")
	if not part:
		SidewalkBuilder.repair_heights(graph)
	_build_markings(part)
	marking_material = MarkingBuilder.material()
	_step(0.45, "buildings")
	building_material = BuildingBuilder.material()
	buildings = BuildingBuilder.load_buildings(dir)
	storefronts = load_storefronts(dir)
	garages = GarageBuilder.load_garages(dir, graph, false)
	_step(0.55, "building meshes")
	if not part:
		GarageBuilder.classify_buried_ramps(garages, graph, ground_height)
		_configure_facade_cache(PackedStringArray([dir]))
		_build_roads_and_buildings()
	_sidewalk_bank_edges.clear()
	_step(0.65, "sidewalks")
	sidewalk_material = SidewalkBuilder.material()
	if not part:
		sidewalk_chunks = SidewalkBuilder.build(graph.pedestrian, _sidewalk_bank_edges)
		_build_passages()
	_step(0.75, "curbs, bridges and lots")
	barrier_material = BarrierBuilder.material()
	# Retaining walls ride along as barriers of kind "wall" (add-retaining-walls); a pack
	# without the file has none.
	var all_barriers := BarrierBuilder.load_barriers(dir)
	all_barriers.append_array(BarrierBuilder.load_walls(dir))
	barriers = BarrierBuilder.clip_curbs(all_barriers, junctions)
	_step(0.78, "curb meshes")
	if not part:
		_build_barriers()
	_step(0.8, "bridges")
	bridge_material = BridgeBuilder.material()
	bridges = BridgeBuilder.load_bridges(dir)
	if not part:
		bridge_chunks = BridgeBuilder.build(bridges)
	_step(0.82, "lots")
	parking_lots = ParkingLotBuilder.load_lots(dir, graph)
	showroom_lots = ParkingLotBuilder.load_showroom(dir)
	parking_chunks = ParkingLotBuilder.by_chunk(parking_lots, RoadGeometry.CHUNK_SIZE_M)
	_step(0.84, "yards")
	yard_chunks = YardBuilder.by_chunk(YardBuilder.load_yards(dir), RoadGeometry.CHUNK_SIZE_M)
	if not part:
		YardBuilder.meet_house_steps(yard_chunks, building_chunks.get("house_steps", {}), RoadGeometry.CHUNK_SIZE_M)
	_step(0.86, "trees and places")
	# Garages after the surface lots' chunks: their stalls join parking_lots (for parked cars)
	# but are drawn by GarageBuilder at floor height, not draped on the terrain.
	vegetation_chunks = VegetationBuilder.load_by_chunk(dir, RoadGeometry.CHUNK_SIZE_M)
	VegetationBuilder.read_preset()
	FacadeTiler.read_preset()
	green_areas = VegetationBuilder.load_areas(dir)
	services = Services.load_places(dir)
	turfs = Turf.load_all(dir)
	for t in turfs:
		# The turf's centre is a place on the maps (kind "turf"), beside the services.
		var p := Services.Place.new()
		p.id = "turf:" + t.id
		p.kind = "turf"
		p.name = t.name
		var hit := graph.nearest_edge(Vector3(t.centre.x, 0.0, t.centre.y), 200.0)
		var y: float = float((hit["point"] as Vector3).y) if hit.has("point") else 0.0
		p.at = Vector3(t.centre.x, y, t.centre.y)
		p.road_node = ""
		p.address = ""
		services.append(p)
	_step(0.9, "garages")
	if not part:
		GarageBuilder.layout_garages(garages)
		_prepare_garage_terrain()
		var built := GarageBuilder.build(garages, ground_height, graph)
		garage_chunks = built["structure"]
		garage_light_chunks = built["lights"]
	garage_material = GarageBuilder.material()
	garage_light_material = GarageBuilder.light_material()
	for g in garages:
		if g.lot != null:
			parking_lots.append(g.lot)
	if not part:
		var garage_holes := GarageBuilder.holes_by_chunk(garages)
		for coord: Vector2i in garage_holes:
			if not terrain_holes.has(coord):
				terrain_holes[coord] = []
			(terrain_holes[coord] as Array).append_array(garage_holes[coord])
		_seat_parking_stalls()
		_find_city_ground()
	_step(1.0, "done")
	return terrain_index.size() > 0


var _label: String = ""  # the district a part's progress text names
var _graph_dict: Dictionary = {}  # a district of a set keeps its parsed road graph for the join


## [text, ms] for each load step, in order: how long the step before it took (the loading bar's
## steps, timed; the testbed prints them).
var step_times: Array = []
var _step_at_us: int = 0


func _step(fraction: float, text: String) -> void:
	var to := _sink if _sink != null else self
	var now := Time.get_ticks_usec()
	if to._step_at_us != 0:
		to.step_times.append([to.progress_text, (now - to._step_at_us) / 1000.0])
	to._step_at_us = now
	to.progress = _span.x + fraction * (_span.y - _span.x)
	to.progress_text = (_label + ": " + text) if _label != "" else text


## The storefront bays in `dir`'s storefronts.v0.json ([] when the pack has none).
static func load_storefronts(dir: String) -> Array:
	var path := dir.path_join("storefronts.v0.json")
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return (parsed as Dictionary).get("bays", []) if parsed is Dictionary else []


## Loads neighbouring districts of one city as one map (add-district-stitching): each loads
## as on its own, then the map takes the joined road graph (DistrictSet.merge_graphs, its
## junctions, markings and footways rebuilt), each terrain chunk from the district owning it,
## and each building, barrier, bridge, lot, garage and place from the district holding its
## centre (each district's files run a little past its border). Roadblocks where crossings
## joined go. One directory loads as `load`. False, with `set_refusal`, when they don't fit.
func load_districts(dirs: PackedStringArray) -> bool:
	set_refusal = ""
	_district_rects = []
	_extent = null
	step_times = []
	_step_at_us = 0
	if dirs.size() == 1:
		return self.load(dirs[0])
	if dirs.is_empty():
		return false
	var parts: Array[MapPack] = []
	var manifests: Array = []
	var share := 0.75 / dirs.size()  # each district's own load; the join takes the rest
	for d in dirs:
		var p := MapPack.new()
		p._sink = self
		p._span = Vector2(parts.size() * share, (parts.size() + 1) * share)
		p._label = d.get_file()
		if not p.load(d):
			set_refusal = "%s did not load" % d
			return false
		parts.append(p)
		manifests.append(p.manifest)
	set_refusal = DistrictSet.refusal(manifests)
	if set_refusal != "":
		push_error("MapPack: districts can't be played together: %s" % set_refusal)
		return false
	var rects: Array[Rect2i] = []
	for m: Dictionary in manifests:
		rects.append(DistrictSet.border_rect(m["map"]["border"]))
	_district_rects = rects
	var graphs: Array = []
	var borders: Array = []
	for k in range(dirs.size()):
		graphs.append(parts[k]._graph_dict)  # read once, by the district's own load
		borders.append(_read_json(dirs[k].path_join("border.v0.json")))
	_step(0.75, "joining the districts")
	var merged := DistrictSet.merge_graphs(graphs, borders, rects)
	joined_crossings = int(merged["pairs"])
	var base: MapPack = parts[0]
	pack_dir = base.pack_dir
	_content_hash = ""
	manifest = base.manifest.duplicate(true)
	districts = PackedStringArray()
	ads = []
	for p in parts:
		districts.append(str(p.manifest.get("id", "")))
		ads.append_array(p.ads)
	manifest["districts"] = Array(districts)
	graph = RoadGraph.from_dict(merged["graph"])
	junctions = JunctionBuilder.build_all(graph)
	road_material = base.road_material
	terrain_material = base.terrain_material
	water_material = base.water_material
	marking_material = base.marking_material
	building_material = base.building_material
	sidewalk_material = base.sidewalk_material
	barrier_material = base.barrier_material
	bridge_material = base.bridge_material
	garage_material = base.garage_material
	garage_light_material = base.garage_light_material
	marking_visible_to_m = base.marking_visible_to_m
	# Terrain: each chunk from its owner, read from that district's folder.
	terrain_index = base.terrain_index.duplicate(true)
	var chunks: Array = []
	for k in range(parts.size()):
		for entry: Dictionary in parts[k].terrain_index.get("chunks", []):
			if DistrictSet.owner_of(Vector2i(int(entry["cx"]), int(entry["cz"])), rects) == k:
				var e := entry.duplicate()
				e["dir"] = parts[k].pack_dir
				chunks.append(e)
	terrain_index["chunks"] = chunks
	_height_chunks.clear()
	_garage_aprons.clear()
	garage_entrances.clear()
	water_polygons = []
	var seen_water := {}
	for p in parts:
		for w in p.water_polygons:
			if not seen_water.has(w.id):
				seen_water[w.id] = true
				water_polygons.append(w)
	water_chunks = _owned_chunks(parts, rects, func(p: MapPack) -> Dictionary: return p.water_chunks)
	vegetation_chunks = _owned_chunks(parts, rects, func(p: MapPack) -> Dictionary: return p.vegetation_chunks)
	yard_chunks = _owned_chunks(parts, rects, func(p: MapPack) -> Dictionary: return p.yard_chunks)
	SidewalkBuilder.repair_heights(graph)
	_build_markings()
	# A building on the border is in both districts' files, and one copy may be cut at that
	# district's import edge: keep one per id, the larger, from the district holding its centre.
	var by_id := {}
	for k in range(parts.size()):
		for b in parts[k].buildings:
			if b.rings.is_empty() or _owner_xz(_centre(b.rings[0]), rects) == -1:
				continue
			var area := absf(_area(b.rings[0]))
			if not by_id.has(b.id) or area > float(by_id[b.id][1]):
				by_id[b.id] = [b, area, k]
	buildings = []
	var building_ids: Array = by_id.keys()
	building_ids.sort()
	for id: String in building_ids:
		buildings.append(by_id[id][0])
	# Storefront bays come with their building: from the district whose copy was kept.
	storefronts = []
	for k in range(parts.size()):
		for bay: Dictionary in parts[k].storefronts:
			var kept: Variant = by_id.get(str(bay.get("building", "")))
			if kept != null and int(kept[2]) == k:
				storefronts.append(bay)
	_sidewalk_bank_edges.clear()
	_step(0.85, "joined buildings and sidewalks")
	sidewalk_chunks = SidewalkBuilder.build(graph.pedestrian, _sidewalk_bank_edges)
	_build_passages()
	barriers = []
	for k in range(parts.size()):
		for bar in parts[k].barriers:
			if bar.points.is_empty() or _owner_xz(Vector2(bar.points[0].x, bar.points[0].z), rects) != k:
				continue
			if bar.kind == "roadblock" and bar.border_side != "" and _at_joined(bar, merged["joined"]):
				continue  # the road carries on into the next district here
			barriers.append(bar)
	_build_barriers()
	bridges = []
	for k in range(parts.size()):
		for br in parts[k].bridges:
			var at := Vector2.ZERO
			if not br.decks.is_empty() and not br.decks[0].points.is_empty():
				at = Vector2(br.decks[0].points[0].x, br.decks[0].points[0].z)
			if _owner_xz(at, rects) == k:
				bridges.append(br)
	bridge_chunks = BridgeBuilder.build(bridges)
	garages = []
	var garage_lots := {}
	for k in range(parts.size()):
		for g in parts[k].garages:
			if g.lot != null:
				garage_lots[g.lot] = true
			var at := _centre(g.outer) if not g.outer.is_empty() else (Vector2(g.ramps[0].start.x, g.ramps[0].start.z) if not g.ramps.is_empty() else Vector2.ZERO)
			if _owner_xz(at, rects) == k:
				garages.append(g)
	parking_lots = []
	showroom_lots = ParkingLotBuilder.join_showrooms(parts.map(func(part: MapPack) -> PackedStringArray: return part.showroom_lots))
	for k in range(parts.size()):
		for lot in parts[k].parking_lots:
			if not garage_lots.has(lot) and _owner_xz(lot.bounds.get_center(), rects) == k:
				parking_lots.append(lot)
	parking_chunks = ParkingLotBuilder.by_chunk(parking_lots, RoadGeometry.CHUNK_SIZE_M)
	GarageBuilder.layout_garages(garages)
	GarageBuilder.classify_buried_ramps(garages, graph, ground_height)
	_configure_facade_cache(dirs, rects)
	_build_roads_and_buildings()
	YardBuilder.meet_house_steps(yard_chunks, building_chunks.get("house_steps", {}), RoadGeometry.CHUNK_SIZE_M)
	_prepare_garage_terrain()
	var built := GarageBuilder.build(garages, ground_height, graph)
	garage_chunks = built["structure"]
	garage_light_chunks = built["lights"]
	for g in garages:
		if g.lot != null:
			parking_lots.append(g.lot)
	var garage_holes := GarageBuilder.holes_by_chunk(garages)
	for coord: Vector2i in garage_holes:
		if not terrain_holes.has(coord):
			terrain_holes[coord] = []
		(terrain_holes[coord] as Array).append_array(garage_holes[coord])
	_seat_parking_stalls()
	green_areas = []
	services = []
	turfs = []
	var seen := {}
	for k in range(parts.size()):
		var p: MapPack = parts[k]
		for a: Variant in p.green_areas:
			green_areas.append(a)
		for place in p.services:
			if not seen.has("s:" + place.id) and _owner_xz(Vector2(place.at.x, place.at.z), rects) == k:
				seen["s:" + place.id] = true
				services.append(place)
		for t in p.turfs:
			if not seen.has("t:" + t.id):
				seen["t:" + t.id] = true
				turfs.append(t)
	_find_city_ground()
	_step(1.0, "done")
	return not chunks.is_empty()


func _find_city_ground() -> void:
	city_ground = CityGround.new()
	# Lots on the ground only: garages' stalls are in parking_lots too, under buildings.
	var lots: Array[ParkingLotBuilder.Lot] = []
	var seen := {}
	for coord: Vector2i in parking_chunks:
		for lot: ParkingLotBuilder.Lot in parking_chunks[coord]:
			if not seen.has(lot):
				seen[lot] = true
				lots.append(lot)
	city_ground.setup(buildings, graph, lots, green_areas, water_polygons, yard_chunks)


func _build_roads_and_buildings() -> void:
	road_meshes = RoadMeshBuilder.build(graph, junctions)
	_building_clearance = BuildingRoadClearance.new(road_meshes) if not buildings.is_empty() else null
	_facade_openings = GarageBuilder.facade_openings(garages, buildings)
	_restore_storefront_spans()
	for building: BuildingBuilder.Building in buildings:
		if HouseBuilder.is_house(building) and building.entrance != null:
			HouseBuilder.grade_entry(building, _facade_openings.get(building.id, []), ground_height)
	# The whole map's extrusions are deterministic for the pack data and code version, so
	# they come from the facade cache after the first launch (Ottawa: 3.1 s to build on the
	# Mac, 0.1 s to read). Streamed facade chunks still read each house's group and grade.
	var cached := facade_cache.read_buildings() if facade_cache != null else {}
	if cached.is_empty():
		if facade_cache != null:
			var to := _sink if _sink != null else self
			to.progress_text += " " + CACHE_BUILD_NOTE
		building_chunks = BuildingBuilder.build(buildings, _facade_openings, _building_clearance, null, true)
		if facade_cache != null:
			facade_cache.write_buildings(BuildingBuilder.pack_chunks(building_chunks))
	else:
		if buildings.size() > 1:
			HouseBuilder.group_attached(buildings)
		building_chunks = BuildingBuilder.unpack_chunks(cached)
	_index_facade_footprints()


func _restore_storefront_spans() -> void:
	var legacy: Dictionary[String, BuildingBuilder.Building] = {}
	for building: BuildingBuilder.Building in buildings:
		if FacadeTiler.can_dress(building) and not building.reserved.any(
				func(span: BuildingBuilder.ReservedSpan) -> bool: return span.kind == "storefront"):
			legacy[building.id] = building
	for bay: Dictionary in storefronts:
		var building: BuildingBuilder.Building = legacy.get(str(bay.get("building", "")))
		if building == null:
			continue
		var face := ShopSigns.bay_face(bay, building)
		if face == null:
			continue
		var origin := face.transform.origin
		var half := face.transform.basis.x * face.width_m * 0.5
		var span := FacadeTiler.mapped_shop_span(building, Vector2(origin.x - half.x, origin.z - half.z),
			Vector2(origin.x + half.x, origin.z + half.z))
		if span != null:
			building.reserved.append(span)


func _index_facade_footprints() -> void:
	facade_bounds.clear()
	facade_chunks.clear()
	facade_entrances.clear()
	_facade_buildings.clear()
	_facade_neighbours.clear()
	for building: BuildingBuilder.Building in buildings:
		var coord := _building_chunk(building.centroid())
		if not _facade_buildings.has(coord):
			_facade_buildings[coord] = []
		_facade_buildings[coord].append(building)
		var bounds := Rect2(building.rings[0][0], Vector2.ZERO)
		for point: Vector2 in building.rings[0]:
			bounds = bounds.expand(point)
		if FacadeTiler.can_dress(building):
			facade_bounds[coord] = facade_bounds[coord].merge(bounds) if facade_bounds.has(coord) else bounds
		var lo := _building_chunk(bounds.position)
		var hi := _building_chunk(bounds.end)
		for x: int in range(lo.x, hi.x + 1):
			for z: int in range(lo.y, hi.y + 1):
				var bucket := Vector2i(x, z)
				if not _facade_neighbours.has(bucket):
					_facade_neighbours[bucket] = []
				_facade_neighbours[bucket].append(building)


static func _building_chunk(at: Vector2) -> Vector2i:
	return RoadGeometry.chunk_of(Vector3(at.x, 0.0, at.y))


func _nearby_buildings(bounds: Rect2) -> Array[BuildingBuilder.Building]:
	var gap := float(FacadeTiler.CONFIG.data["party_gap_m"])
	var lo := _building_chunk(bounds.position - Vector2.ONE * gap)
	var hi := _building_chunk(bounds.end + Vector2.ONE * gap)
	var result: Array[BuildingBuilder.Building] = []
	var seen: Dictionary[BuildingBuilder.Building, bool] = {}
	for x: int in range(lo.x, hi.x + 1):
		for z: int in range(lo.y, hi.y + 1):
			for building: BuildingBuilder.Building in _facade_neighbours.get(Vector2i(x, z), []):
				if not seen.has(building):
					seen[building] = true
					result.append(building)
	return result


func _configure_facade_cache(dirs: PackedStringArray, borders: Array[Rect2i] = []) -> void:
	var inputs := PackedStringArray()
	for i: int in range(dirs.size()):
		inputs.append(GlbChunks.inputs_hash(dirs[i]))
		var shops := dirs[i].path_join("storefronts.v0.json")
		if FileAccess.file_exists(shops):
			inputs.append(FileAccess.get_sha256(shops))
		if not borders.is_empty():
			inputs.append(str(borders[i]))
	facade_cache = FacadeCache.new(str(manifest.get("id", "")), FacadeCache.key_for(inputs))


## Get or build the packed layout used by the chunk's relief and permanent walls.
func facade_layout(coord: Vector2i) -> FacadeChunk:
	return load_facade(coord).layout


## Read a cached layout on the worker. A miss tiles under a process-wide single-job lock.
func load_facade(coord: Vector2i, retain: bool = true) -> FacadeLoad:
	var result := FacadeLoad.new()
	if not facade_bounds.has(coord):
		return result
	var layout := _read_facade(coord, retain)
	if layout != null:
		result.layout = layout
		result.cache_hit = true
		result.stored = true
		return result

	_facade_tiling_mutex.lock()
	# A caller waiting for the tiler may find that the previous job filled this chunk.
	layout = _read_facade(coord, retain)
	if layout == null:
		layout = _tile_facade(coord, retain, result)
	else:
		result.cache_hit = true
		result.stored = true
	_facade_tiling_mutex.unlock()
	result.layout = layout
	return result


# Tile one chunk and write it to the cache. Callers hold the play lock, or run the
# loading-screen build where nothing else tiles (see start_cold_facade_build).
func _tile_facade(coord: Vector2i, retain: bool, result: FacadeLoad) -> FacadeChunk:
	result.tiling_started_usec = Time.get_ticks_usec()
	var tiler := FacadeTiler.new(_nearby_buildings(facade_bounds[coord]), graph)
	var meshes := BuildingBuilder.build_facade_chunk(coord, _facade_buildings[coord],
		_facade_openings, _building_clearance, tiler)
	var layout := FacadeChunk.new()
	layout.cells = FacadeTiler.pack_cells(tiler.chunks.get(coord, {}))
	layout.base = FacadeTiler.pack_walls(meshes[0])
	layout.far = FacadeTiler.pack_walls(meshes[1])
	result.tiling_usec = Time.get_ticks_usec() - result.tiling_started_usec
	result.stored = facade_cache != null and facade_cache.write(coord, {"cells": layout.cells, "base": layout.base, "far": layout.far})
	if retain:
		layout = _remember_facade(coord, layout)
	return layout


## Facade chunks with no cache file yet, sorted. Empty when there is no cache.
func cold_facade_chunks() -> Array[Vector2i]:
	var cold: Array[Vector2i] = []
	if facade_cache == null:
		return cold
	for coord: Vector2i in facade_bounds.keys():
		if not facade_cache.has(coord):
			cold.append(coord)
	cold.sort()
	return cold


## Start tiling `coords` on worker threads (one fewer than the cores, at least one) and return
## the group task id. Only for the loading screen and the headless prewarm: nothing else may
## tile until the task completes. Poll `cold_build_done()` and wait with
## `WorkerThreadPool.wait_for_group_task_completion`.
func start_cold_facade_build(coords: Array[Vector2i]) -> int:
	# Build the shared lazy state now so the workers only read it.
	FacadeTiler.warm_assets()
	if graph != null:
		graph.nearest_edge(Vector3.ZERO, 0.0)
	if _building_clearance != null:
		_building_clearance.prepare()
	_cold_done = 0
	_cold_failed = 0
	_cold_coords = coords.duplicate()
	var workers := maxi(1, OS.get_processor_count() - 1)
	return WorkerThreadPool.add_group_task(_cold_tile, _cold_coords.size(), workers, false, "cold facade cache")


## Chunks finished by the cold build so far.
func cold_build_done() -> int:
	_cold_mutex.lock()
	var done := _cold_done
	_cold_mutex.unlock()
	return done


## Chunks the cold build could not write to the cache.
func cold_build_failed() -> int:
	_cold_mutex.lock()
	var failed := _cold_failed
	_cold_mutex.unlock()
	return failed


func _cold_tile(index: int) -> void:
	var result := FacadeLoad.new()
	_tile_facade(_cold_coords[index], false, result)
	_cold_mutex.lock()
	_cold_done += 1
	if not result.stored:
		_cold_failed += 1
	_cold_mutex.unlock()


func _read_facade(coord: Vector2i, retain: bool) -> FacadeChunk:
	if retain:
		_facade_cache_mutex.lock()
		var memory: FacadeChunk = facade_chunks.get(coord)
		_facade_cache_mutex.unlock()
		if memory != null:
			return memory
	if facade_cache == null:
		return null
	var packed := facade_cache.read(coord)
	if packed.is_empty():
		return null
	var layout := FacadeChunk.new()
	layout.cells = packed["cells"]
	layout.base = packed["base"]
	layout.far = packed["far"]
	return _remember_facade(coord, layout) if retain else layout


func _remember_facade(coord: Vector2i, layout: FacadeChunk) -> FacadeChunk:
	_facade_cache_mutex.lock()
	var saved: FacadeChunk = facade_chunks.get_or_add(coord, layout)
	_facade_cache_mutex.unlock()
	return saved


## Fill every kit chunk's disk cache without instantiating geometry or retaining the layouts.
func prewarm_facades() -> Dictionary:
	var hits := 0
	var misses := 0
	var failed := 0
	var coords := facade_bounds.keys()
	coords.sort()
	for coord: Vector2i in coords:
		var result := load_facade(coord, false)
		if not result.stored:
			failed += 1
		elif result.cache_hit:
			hits += 1
		else:
			misses += 1
	return {"hits": hits, "misses": misses, "failed": failed}


## Get the interior's matching kit door without making or caching a chunk layout.
func facade_entrance(building: BuildingBuilder.Building) -> FacadeTiler.DoorAssembly:
	if facade_entrances.has(building.id):
		return facade_entrances[building.id]
	if building.entrance == null or not FacadeTiler.can_dress(building):
		return null
	var coord := _building_chunk(building.centroid())
	if not facade_bounds.has(coord):
		return null
	var point := building.entrance.point
	var tiler := FacadeTiler.new(_nearby_buildings(Rect2(point, Vector2.ZERO)), graph)
	var door := tiler.entrance_only(building, _facade_openings.get(building.id, []),
		BuildingBuilder.road_cuts(building, _building_clearance))
	facade_entrances[building.id] = door
	return door


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## From each district, its chunk-keyed entries for the chunks it owns.
static func _owned_chunks(parts: Array[MapPack], rects: Array[Rect2i], field: Callable) -> Dictionary:
	var out := {}
	for k in range(parts.size()):
		var d: Dictionary = field.call(parts[k])
		for coord: Variant in d:
			if coord is Vector2i and DistrictSet.owner_of(coord, rects) == k:
				out[coord] = d[coord]
	return out


static func _owner_xz(p: Vector2, rects: Array[Rect2i]) -> int:
	return DistrictSet.owner_of(DistrictSet.chunk_of(p.x, p.y), rects)


static func _area(ring: PackedVector2Array) -> float:
	var a := 0.0
	for i in range(ring.size()):
		var p := ring[i]
		var q := ring[(i + 1) % ring.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


static func _centre(ring: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for v in ring:
		c += v
	return c / maxf(ring.size(), 1)


static func _at_joined(bar: BarrierBuilder.Barrier, joined: Array) -> bool:
	for j: Dictionary in joined:
		if not (bar.edge_id in j["edges"]):
			continue
		var at: Vector3 = j["at"]
		var mid := (bar.points[0] + bar.points[bar.points.size() - 1]) * 0.5
		if Vector2(mid.x, mid.z).distance_to(Vector2(at.x, at.z)) < 6.0:
			return true
	return false


## SHA-256 over pack.json plus every file's relative path and contents, for co-op pack
## checks: two regenerated packs with the same file sizes still differ.
static func content_hash(dir: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(dir.path_join("pack.json")))
	for rel in pack_files(dir):
		var bytes := FileAccess.get_file_as_bytes(dir.path_join(rel))
		ctx.update(("%s:%d\n" % [rel, bytes.size()]).to_utf8_buffer())
		ctx.update(bytes)
	return ctx.finish().hex_encode()


## Every file of a pack folder, relative and sorted, leaving out the GLB chunk cache (generated
## locally, it differs per machine).
static func pack_files(dir: String) -> Array[String]:
	var entries: Array[String] = []
	_collect_files(dir, "", entries)
	entries.sort()
	var out: Array[String] = []
	for rel in entries:
		if not rel.begins_with("chunks/"):
			out.append(rel)
	return out


static func _collect_files(root: String, rel_dir: String, out: Array[String]) -> void:
	var da := DirAccess.open(root.path_join(rel_dir) if rel_dir != "" else root)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if name.begins_with("."):
			name = da.get_next()
			continue
		var rel := rel_dir.path_join(name) if rel_dir != "" else name
		if da.current_is_dir():
			_collect_files(root, rel, out)
		else:
			out.append(rel)
		name = da.get_next()
	da.list_dir_end()


## Manifest summary for co-op pack checks: id, version and content hash.
func manifest_summary() -> Dictionary:
	return {"id": str(manifest.get("id", "")), "version": str(manifest.get("version", "")), "hash": cached_content_hash()}


## The loaded pack's content hash, computed on first use and reused. Hashing 27 MB of pack
## files on the main thread was a visible hitch every time the report form opened.
func cached_content_hash() -> String:
	if _content_hash == "":
		_content_hash = content_hash(pack_dir)
		content_hash_runs += 1
	return _content_hash


## Chunk coordinates present in the terrain index.
func chunk_coords() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for entry in terrain_index.get("chunks", []):
		out.append(Vector2i(int(entry["cx"]), int(entry["cz"])))
	return out


## Builds every chunk as children of `parent`. Returns build statistics.
func build_all_chunks(parent: Node3D, with_collision: bool = true) -> Dictionary:
	var road_result := road_meshes
	var stats := {
		"chunks": 0,
		"edges_built": road_result.edges_built,
		"edges_skipped_inside_junctions": road_result.edges_skipped_inside_junctions,
		"junctions_built": road_result.junctions_built,
		"junctions_fallback": road_result.junctions_fallback,
		"road_triangles": 0,
		"terrain_triangles_lod0": 0,
		"water_polygons": water_polygons.size(),
		"buildings": buildings.size(),
	}
	var use_glb := GlbChunks.chunks_are_current(pack_dir)
	if not use_glb and DirAccess.dir_exists_absolute(pack_dir.path_join("chunks")):
		push_warning("MapPack: %s/chunks is stale or unverified; generating meshes at load" % pack_dir)
	for entry in terrain_index.get("chunks", []):
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		var chunk: Node3D = null
		if use_glb:
			var parts := cached_chunk_parts(coord, entry, Tier.NEAR)
			if not parts.is_empty():
				if with_collision:
					attach_collision(parts)
				chunk = parts["node"]
				stats["chunks_from_glb"] = stats.get("chunks_from_glb", 0) + 1
		if chunk == null:
			var heights := terrain_heights(entry)
			if heights == null:
				continue
			chunk = build_chunk(coord, heights, road_result, with_collision)
			stats["terrain_triangles_lod0"] += (heights.samples - 1) * (heights.samples - 1) * 2
		parent.add_child(chunk)
		stats["chunks"] += 1
		if road_result.roads.has(coord):
			stats["road_triangles"] += road_result.roads[coord].vertices.size() / 3
	return stats


## Restore runtime plants and, if requested for this near chunk, facade batches.
func cached_chunk_parts(coord: Vector2i, entry: Dictionary, tier: int, include_facades: bool = false) -> Dictionary:
	var glb := pack_dir.path_join("chunks").path_join("chunk_%d_%d.glb" % [coord.x, coord.y])
	if not FileAccess.file_exists(glb):
		return {}
	var near := tier >= Tier.NEAR
	var heights: TerrainBuilder.ChunkHeights
	if near and yard_chunks.has(coord):
		heights = terrain_heights(entry)
		if heights == null:
			return {}
	var parts := GlbChunks.import_chunk_parts(glb, materials(), tier)
	if not parts.is_empty():
		var node: Node3D = parts["node"]
		if near:
			parts["collision_boxes"] = building_chunks.get("house_boxes", {}).get(coord, [])
		_add_chunk_plants(node, parts["collision_meshes"], coord, near, heights)
		# Imported GLBs supply collision. Runtime walls come from the same layout as relief.
		parts["facade_load"] = _install_facade_walls(node, coord, near)
		if near and include_facades:
			_attach_requested_facades(node, coord)
	return parts


## Turn the cached relief into upload descriptors without creating MultiMeshes.
static func facade_parts(layout: FacadeChunk) -> Array[FacadeTiler.RenderPart]:
	return [] if layout == null else FacadeTiler.cached_render_parts(layout.cells)


func _install_facade_walls(chunk: Node3D, coord: Vector2i, near: bool) -> FacadeLoad:
	if not facade_bounds.has(coord):
		return null
	var result := load_facade(coord, near)
	for role: String in ["buildings_lod0", "buildings_lod1"]:
		var original := chunk.get_node_or_null(role)
		if original != null:
			original.free()
	if near and not result.layout.base.is_empty():
		_add_facade_wall(chunk, result.layout.base[0], "buildings_lod0", BUILDING_LOD0_END_M)
	if not result.layout.far.is_empty():
		_add_facade_wall(chunk, result.layout.far[0], "buildings_lod1", BUILDING_LOD1_END_M)
	return result


func _add_facade_wall(chunk: Node3D, arrays: Array, role: String, distance: float) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	chunk.add_child(_mesh_instance(role, mesh, building_material, 0.0, distance))


## Build a complete kit node for a non-streamed chunk or a preview.
func build_facade_visuals(coord: Vector2i) -> Node3D:
	var parts := facade_parts(facade_layout(coord))
	if parts.is_empty():
		return null
	var root := Node3D.new()
	root.name = "facade_kit"
	for part: FacadeTiler.RenderPart in parts:
		var instance := part.make_node()
		if instance != null:
			root.add_child(instance)
	return root


func _attach_requested_facades(chunk: Node3D, coord: Vector2i) -> void:
	var root := build_facade_visuals(coord)
	if root != null:
		chunk.add_child(root)
		show_facades(chunk)


## Reveal relief only after all parts have landed. The permanent mesh stays visible.
static func show_facades(chunk: Node3D) -> void:
	(chunk.get_node("facade_kit") as Node3D).show()


## Release relief outside the kit range. The chunk already has its far window surfaces.
static func remove_facades(chunk: Node3D) -> void:
	var facade := chunk.get_node_or_null("facade_kit")
	if facade != null:
		chunk.remove_child(facade)
		facade.queue_free()


func _add_chunk_plants(chunk: Node3D, collisions: Array[Mesh], coord: Vector2i, near: bool, heights: TerrainBuilder.ChunkHeights) -> void:
	if vegetation_chunks.has(coord):
		var trunks := VegetationBuilder.add_to_chunk(chunk, vegetation_chunks[coord], near)
		if trunks != null:
			collisions.append(trunks)
	if near and yard_chunks.has(coord):
		var shrubs := YardBuilder.add_shrubs(chunk, yard_chunks[coord], coord, heights, RoadGeometry.CHUNK_SIZE_M, garage_entrances)
		if shrubs != null:
			collisions.append(shrubs)


## Builds one chunk node (meshes plus optional collision) at the NEAR tier.
var _height_chunks: Dictionary = {}  # Vector2i -> TerrainBuilder.ChunkHeights, decoded on demand for ground_height


func _prepare_garage_terrain() -> void:
	_garage_aprons = GarageBuilder.aprons_by_chunk(garages, ground_height)
	_height_chunks.clear()
	garage_entrances = GarageBuilder.entrance_areas_by_chunk(garages, _garage_aprons)
	GarageBuilder.clear_ramps(parking_lots, garage_entrances)
	VegetationBuilder.clear_entrances(vegetation_chunks, garage_entrances)


func _seat_parking_stalls() -> void:
	for entry: Dictionary in terrain_index.get("chunks", []):
		var coord := Vector2i(int(entry["cx"]), int(entry["cz"]))
		if not parking_chunks.has(coord):
			continue
		var heights: TerrainBuilder.ChunkHeights = _height_chunks.get(coord)
		if heights == null:
			heights = terrain_heights(entry)
		if heights != null:
			var slabs := SidewalkGround.collect(heights, sidewalk_chunks, _sidewalk_bank_edges)
			ParkingLotBuilder.seat_stalls(parking_chunks[coord], heights, RoadGeometry.CHUNK_SIZE_M, terrain_holes.get(coord, []), slabs)
	for lot in parking_lots:
		if ParkingLotBuilder.DRAWN_KINDS.has(lot.kind):
			lot.stalls = lot.stalls.filter(func(stall: ParkingLotBuilder.Stall) -> bool: return is_finite(stall.y))


## Decode the terrain with the same entrance aprons for streaming, collision, and export.
func terrain_heights(entry: Dictionary) -> TerrainBuilder.ChunkHeights:
	var heights := TerrainBuilder.load_chunk(pack_dir, terrain_index, entry)
	if heights != null:
		TerrainBuilder.apply_aprons(heights, _garage_aprons.get(Vector2i(heights.cx, heights.cz), []))
	return heights


## Where the loaded map is (add-map-horizon): a district set's borders, a pack's own border,
## or the chunks its terrain covers. Built once, on first use.
func map_extent() -> MapExtent:
	if _extent != null:
		return _extent
	if not _district_rects.is_empty():
		_extent = MapExtent.from_rects(_district_rects, DistrictSet.CHUNK_M)
	elif (manifest.get("map", {}) as Dictionary).has("border"):
		_extent = MapExtent.from_rects([DistrictSet.border_rect(manifest["map"]["border"])] as Array[Rect2i], DistrictSet.CHUNK_M)
	else:
		var coords: Array = []
		for entry: Dictionary in terrain_index.get("chunks", []):
			coords.append(Vector2i(int(entry["cx"]), int(entry["cz"])))
		_extent = MapExtent.from_cells(coords, _terrain_chunk_m())
	return _extent


func _terrain_chunk_m() -> float:
	return float(int(terrain_index.get("samples_per_chunk", 2)) - 1) * float(terrain_index.get("resolution_m", 1.0))


## Terrain height at a local x, z from the pack's heightmaps, with no physics and no chunk
## loaded: the thing to place something on the ground before its chunk has collision.
## Returns NAN outside the pack's chunks.
func ground_height(x: float, z: float) -> float:
	if terrain_index.is_empty():
		return NAN
	var chunk_m := float(int(terrain_index.get("samples_per_chunk", 2)) - 1) * float(terrain_index.get("resolution_m", 1.0))
	if chunk_m <= 0.0:
		return NAN
	var coord := Vector2i(floori(x / chunk_m), floori(z / chunk_m))
	if not _height_chunks.has(coord):
		var found: TerrainBuilder.ChunkHeights = null
		for entry in terrain_index.get("chunks", []):
			if int(entry["cx"]) == coord.x and int(entry["cz"]) == coord.y:
				found = terrain_heights(entry)
				break
		_height_chunks[coord] = found
	var heights: TerrainBuilder.ChunkHeights = _height_chunks[coord]
	return heights.sample(x, z) if heights != null else NAN


func _build_markings(part: bool = false) -> void:
	marking_chunks = {}
	_crossing_chunks = {}
	var markings := MarkingBuilder.new()
	if not markings.load_rules():
		return
	marking_visible_to_m = float(markings.rules["visible_to_m"])
	if part:
		return
	marking_chunks = markings.build(graph, junctions, false)
	MarkingBuilder.build_crossings(graph, _crossing_chunks, markings.marking_lift(null), markings.color("white"), true)
	_crossing_paint_lift_m = PavementSurface.CLIP_LIP_M + float(markings.rules["lift_above_road_m"])


func _build_barriers() -> void:
	var curbs: Array[BarrierBuilder.Barrier] = []
	var other: Array[BarrierBuilder.Barrier] = []
	for barrier: BarrierBuilder.Barrier in barriers:
		if barrier.kind == "curb":
			curbs.append(barrier)
		else:
			other.append(barrier)
	curb_chunks = BarrierBuilder.build(curbs)
	barrier_chunks = BarrierBuilder.build(other)


class PedestrianDetail:
	var sidewalks: RoadMeshBuilder.ChunkTriangles
	var curbs: RoadMeshBuilder.ChunkTriangles
	var curb_faces := RoadMeshBuilder.ChunkTriangles.new()  # drawn, never collided with
	var paint: RoadMeshBuilder.ChunkTriangles


## Builds a near chunk's pedestrian surfaces and paint from the pavement under that chunk.
func build_pedestrian_detail(coord: Vector2i, roads: RoadMeshBuilder.Result) -> PedestrianDetail:
	var detail := PedestrianDetail.new()
	var walks: RoadMeshBuilder.ChunkTriangles = sidewalk_chunks.get(coord)
	var curbs: RoadMeshBuilder.ChunkTriangles = curb_chunks.get(coord)
	var paint: RoadMeshBuilder.ChunkTriangles = _crossing_chunks.get(coord)
	var bounds := Rect2()
	var has_source := false
	for source: RoadMeshBuilder.ChunkTriangles in [walks, curbs, paint]:
		if source == null or source.is_empty():
			continue
		var footprint := source.xz_bounds()
		bounds = bounds.merge(footprint) if has_source else footprint
		has_source = true
	if not has_source:
		return detail
	var pavement := PavementSurface.new(roads, bounds)
	if walks != null:
		detail.sidewalks = pavement.clear_pedestrian_surface(walks)
		pavement.add_curb_faces(detail.sidewalks, detail.curb_faces)
	if curbs != null:
		detail.curbs = pavement.clear_pedestrian_surface(curbs)
		pavement.add_curb_faces(detail.curbs, detail.curb_faces)
	if paint != null:
		detail.paint = pavement.drape_markings(paint, _crossing_paint_lift_m)
	return detail


static func _combine_plain_chunks(base: RoadMeshBuilder.ChunkTriangles, extra: RoadMeshBuilder.ChunkTriangles) -> RoadMeshBuilder.ChunkTriangles:
	if base == null or base.is_empty():
		return extra
	if extra == null or extra.is_empty():
		return base
	var combined := RoadMeshBuilder.ChunkTriangles.new()
	combined.vertices = base.vertices.duplicate()
	combined.vertices.append_array(extra.vertices)
	combined.colors = base.colors.duplicate()
	combined.colors.append_array(extra.colors)
	return combined


func build_chunk(coord: Vector2i, heights: TerrainBuilder.ChunkHeights, road_result: RoadMeshBuilder.Result,
		with_collision: bool, include_facades: bool = false, runtime_facades: bool = true) -> Node3D:
	var parts := build_chunk_meshes(coord, heights, road_result, Tier.NEAR, include_facades, runtime_facades)
	if with_collision:
		attach_collision(parts)
	return parts["node"]


## Builds a chunk's mesh instances at `tier` without touching the scene tree or the physics
## server, so it may run on a worker thread. Returns {"node", "collision_meshes",
## "water_mesh", "tier"}; attach_collision adds the bodies on the main thread.
func build_chunk_meshes(coord: Vector2i, heights: TerrainBuilder.ChunkHeights,
		road_result: RoadMeshBuilder.Result, tier: int, include_facades: bool = false,
		runtime_facades: bool = true) -> Dictionary:
	var holes: Array = terrain_holes.get(coord, [])
	var near := tier >= Tier.NEAR
	var chunk := Node3D.new()
	chunk.name = "chunk_%d_%d" % [coord.x, coord.y]
	var collision_meshes: Array[Mesh] = []
	var water_mesh: Mesh = null
	if near and road_result.roads.has(coord):
		var m0: ArrayMesh = _pavement_mesh(road_result.roads[coord], holes)
		if m0 != null:
			chunk.add_child(_mesh_instance("roads_lod0", m0, road_material, 0.0, ROAD_LOD0_END_M))
			collision_meshes.append(m0)
	if road_result.roads_lod1.has(coord):
		var m1: ArrayMesh = _pavement_mesh(road_result.roads_lod1[coord], holes)
		if m1 != null:
			chunk.add_child(_mesh_instance("roads_lod1", m1, road_material, ROAD_LOD0_END_M if near else 0.0, ROAD_LOD1_END_M))
	if near and road_result.junctions.has(coord):
		var mj: ArrayMesh = _pavement_mesh(road_result.junctions[coord], holes)
		if mj != null:
			chunk.add_child(_mesh_instance("junctions_lod0", mj, road_material, 0.0, ROAD_LOD1_END_M))
			collision_meshes.append(mj)
	var detail: PedestrianDetail = build_pedestrian_detail(coord, road_result) if near else null
	if near:
		var paint := _combine_plain_chunks(marking_chunks.get(coord), detail.paint)
		var mm := _pavement_mesh(paint, holes)
		if mm != null:
			var markings_mi := _mesh_instance("markings_lod0", mm, marking_material, 0.0, marking_visible_to_m)
			markings_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.add_child(markings_mi)
		var barrier_faces := _combine_plain_chunks(barrier_chunks.get(coord), detail.curbs)
		if barrier_faces != null and not barrier_faces.is_empty():
			var mbar := barrier_faces.to_mesh()
			chunk.add_child(_mesh_instance("barriers_lod0", mbar, barrier_material, 0.0, ROAD_LOD0_END_M))
			collision_meshes.append(mbar)
		if not detail.curb_faces.is_empty():
			# A mesh of its own: cached chunks make every barrier mesh solid.
			var faces_mi := _mesh_instance("curb_faces_lod0", detail.curb_faces.to_mesh(), barrier_material, 0.0, ROAD_LOD0_END_M)
			faces_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.add_child(faces_mi)
	_add_chunk_plants(chunk, collision_meshes, coord, near, heights)
	if near and garage_chunks.has(coord):
		var mg: ArrayMesh = garage_chunks[coord].to_mesh()
		chunk.add_child(_mesh_instance("garages_lod0", mg, garage_material, 0.0, ROAD_LOD0_END_M))
		collision_meshes.append(mg)
	if near and garage_light_chunks.has(coord):
		var ml := _mesh_instance("garage_lights", garage_light_chunks[coord].to_mesh(), garage_light_material, 0.0, ROAD_LOD0_END_M)
		ml.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(ml)
	if near and bridge_chunks.has(coord):
		var mbr: ArrayMesh = bridge_chunks[coord].to_mesh()
		chunk.add_child(_mesh_instance("bridges_lod0", mbr, bridge_material, 0.0, ROAD_LOD1_END_M))
		collision_meshes.append(mbr)
	if near and detail.sidewalks != null:
		var ms := _pavement_mesh(detail.sidewalks, holes)
		if ms != null:
			chunk.add_child(_mesh_instance("sidewalks_lod0", ms, sidewalk_material, 0.0, SidewalkBuilder.VISIBLE_TO_M))
			collision_meshes.append(ms)
	if near and underpass_chunks.has(coord):
		var mu: ArrayMesh = underpass_chunks[coord].to_mesh()
		chunk.add_child(_mesh_instance("underpasses_lod0", mu, underpass_material, 0.0, SidewalkBuilder.VISIBLE_TO_M))
		collision_meshes.append(mu)
	if near and tunnel_light_chunks.has(coord):
		var mtl := _mesh_instance("tunnel_lights", tunnel_light_chunks[coord].to_mesh(), garage_light_material, 0.0, SidewalkBuilder.VISIBLE_TO_M)
		mtl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(mtl)
	var use_facade := runtime_facades and facade_bounds.has(coord)
	if near and building_chunks["lod0"].has(coord):
		var mb0 := BuildingBuilder.to_mesh(building_chunks["lod0"][coord])
		collision_meshes.append(mb0)
		if not use_facade:
			chunk.add_child(_mesh_instance("buildings_lod0", mb0, building_material, 0.0, BUILDING_LOD0_END_M))
	if not use_facade and building_chunks["lod1"].has(coord):
		var mb1 := BuildingBuilder.to_mesh(building_chunks["lod1"][coord])
		chunk.add_child(_mesh_instance("buildings_lod1", mb1, building_material, BUILDING_LOD0_END_M if near else 0.0, BUILDING_LOD1_END_M))
	var facade_load: FacadeLoad
	if use_facade:
		facade_load = _install_facade_walls(chunk, coord, near)
		if near and include_facades:
			_attach_requested_facades(chunk, coord)
	if water_chunks.has(coord):
		var mw: ArrayMesh = water_chunks[coord].to_mesh()
		chunk.add_child(_mesh_instance("water", mw, water_material, 0.0, TERRAIN_LOD2_END_M))
		water_mesh = mw
	var slabs := SidewalkGround.collect(heights, sidewalk_chunks, _sidewalk_bank_edges)
	var labels: Array = []
	if parking_chunks.has(coord):
		var lots := ParkingLotBuilder.build_chunk(parking_chunks[coord], coord, heights, RoadGeometry.CHUNK_SIZE_M, garage_entrances, holes, slabs)
		var surface: RoadMeshBuilder.ChunkTriangles = lots["surface"]
		if not surface.is_empty():
			var mp := surface.to_mesh()
			var lot_mi := _mesh_instance("parking_lod0", mp, road_material, 0.0, TERRAIN_LOD1_END_M)
			lot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.add_child(lot_mi)
		if near:
			var markings: RoadMeshBuilder.ChunkTriangles = lots["markings"]
			if not markings.is_empty():
				var mk := _mesh_instance("parking_markings_lod0", markings.to_mesh(), marking_material, 0.0, marking_visible_to_m)
				mk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				chunk.add_child(mk)
			var props: RoadMeshBuilder.ChunkTriangles = lots["props"]
			if not props.is_empty():
				chunk.add_child(_mesh_instance("parking_props_lod0", props.to_mesh(), road_material, 0.0, ROAD_LOD0_END_M))
			labels = lots["labels"]
	# Yards in plain vertex colour (the barrier material): the asphalt grain streaked the hedges.
	if near and yard_chunks.has(coord):
		var yards := YardBuilder.build_chunk(yard_chunks[coord], coord, heights, RoadGeometry.CHUNK_SIZE_M, garage_entrances)
		var lawn := _pavement_mesh(yards["lawns"], holes)
		if lawn != null:
			var lawn_mi := _mesh_instance("yards_lod0", lawn, barrier_material, 0.0, YardBuilder.VISIBLE_TO_M)
			lawn_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.add_child(lawn_mi)
		if not (yards["props"] as RoadMeshBuilder.ChunkTriangles).is_empty():
			var myp: ArrayMesh = (yards["props"] as RoadMeshBuilder.ChunkTriangles).to_mesh()
			chunk.add_child(_mesh_instance("yards_props_lod0", myp, barrier_material, 0.0, YardBuilder.VISIBLE_TO_M))
			collision_meshes.append(myp)
	var paved := city_ground.for_chunk(heights) if city_ground != null else PackedFloat32Array()
	var t1 := TerrainBuilder.build_mesh(heights, 1, holes, slabs, paved)
	var t2 := TerrainBuilder.build_mesh(heights, 2, holes, slabs, paved)
	if near:
		var t0 := TerrainBuilder.build_mesh(heights, 0, holes, slabs, paved)
		chunk.add_child(_mesh_instance("terrain_lod0", t0, terrain_material, 0.0, TERRAIN_LOD0_END_M))
		# Collide with the terrain that is drawn up close. LOD1 skips every other sample, so it
		# cannot follow the ground pressed down beside a road: under the 417 at Metcalfe it rose
		# up to 1.6 m through the asphalt, an invisible wall that lifted cars onto it (#27).
		collision_meshes.append_array(split_for_collision(t0, 4))  # four LOD1-sized shapes: one per streamed frame
	chunk.add_child(_mesh_instance("terrain_lod1", t1, terrain_material, TERRAIN_LOD0_END_M if near else 0.0, TERRAIN_LOD1_END_M))
	chunk.add_child(_mesh_instance("terrain_lod2", t2, terrain_material, TERRAIN_LOD1_END_M, TERRAIN_LOD2_END_M))
	var boxes: Array = building_chunks.get("house_boxes", {}).get(coord, []) if near else []
	return {"node": chunk, "collision_meshes": collision_meshes, "collision_boxes": boxes,
		"water_mesh": water_mesh, "tier": tier, "labels": labels, "facade_load": facade_load}



static func _pavement_mesh(source: RoadMeshBuilder.ChunkTriangles, holes: Array) -> ArrayMesh:
	if source == null or source.is_empty():
		return null
	var triangles := GarageBuilder.clear_pavement(source, holes)
	return null if triangles.is_empty() else triangles.to_mesh()

## Main thread only: adds the collision body and wading floor described by build_chunk_meshes.
## Uses the triangle lists prepared by prepare_shapes when present.
static func attach_collision(parts: Dictionary) -> void:
	var node: Node3D = parts["node"]
	if parts.has("shape_faces"):
		var body := StaticBody3D.new()
		body.name = "collision"
		for faces: PackedVector3Array in parts["shape_faces"]:
			var shape := shape_from_faces(faces)
			if shape != null:
				body.add_child(shape)
		node.add_child(body)
	else:
		node.add_child(build_collision(parts["collision_meshes"]))
	var collision := node.get_node("collision") as StaticBody3D
	for box: Array in parts.get("collision_boxes", []):
		collision.add_child(shape_from_box(box))
	if parts.get("water_mesh") != null:
		node.add_child(build_water_floor(parts["water_mesh"]))
	# Text (lot signs) is made here, on the main thread: Label3D touches fonts and themes.
	var labels: Array = parts.get("labels", [])
	if not labels.is_empty():
		var signs := Node3D.new()
		signs.name = "parking_signs"
		for l: Array in labels:
			var label := Label3D.new()
			label.text = str(l[2])
			label.font_size = 64 if str(l[2]).length() <= 2 else 28
			label.pixel_size = 0.006
			label.modulate = Color.WHITE
			label.outline_size = 0
			label.width = 140.0
			label.autowrap_mode = TextServer.AUTOWRAP_WORD
			label.transform = Transform3D(l[1], l[0])
			label.visibility_range_end = 120.0
			label.double_sided = false  # from behind, a blank panel rather than the letters backwards
			signs.add_child(label)
		node.add_child(signs)


## Worker-thread step: extracts each collision mesh's triangles into parts["shape_faces"]. The
## shapes themselves are made on the main thread (shape_from_faces): creating a shape
## allocates an id in the physics server, which is not thread-safe, and doing it from worker
## threads raced the main thread's shape work ("Attempting to initialize the wrong RID",
## and the flaky test aborts that came with it).
static func prepare_shapes(parts: Dictionary) -> void:
	var faces: Array[PackedVector3Array] = []
	for m in parts["collision_meshes"]:
		if m != null and m.get_surface_count() > 0:
			var f: PackedVector3Array = m.get_faces()
			if not f.is_empty():
				faces.append(f)
	# Porch decks and stair treads join as one trimesh per chunk. Hundreds of box shapes added
	# to the chunk's road and terrain body made Jolt rebuild that body's compound shape: about
	# 95 ms physics frames and +2.4 ms physics per frame on the Deck in Centretown.
	var boxes: Array = parts.get("collision_boxes", [])
	if not boxes.is_empty():
		faces.append(box_faces(boxes))
		parts["collision_boxes"] = []
	parts["shape_faces"] = faces


## Triangles of oriented boxes ([Transform3D, size] each), wound to face out of each box.
static func box_faces(boxes: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for box: Array in boxes:
		var at: Transform3D = box[0]
		var half: Vector3 = box[1] * 0.5
		var corners: Array[Vector3] = []
		for i: int in range(8):
			corners.append(at * Vector3(half.x if i & 1 else -half.x, half.y if i & 2 else -half.y, half.z if i & 4 else -half.z))
		var centre := at.origin
		for quad: Array in BOX_QUADS:
			for tri: Array in [[quad[0], quad[1], quad[2]], [quad[0], quad[2], quad[3]]]:
				var a: Vector3 = corners[tri[0]]
				var b: Vector3 = corners[tri[1]]
				var c: Vector3 = corners[tri[2]]
				# Outward is (c - a) x (b - a), the convention of the building meshes.
				if (c - a).cross(b - a).dot((a + b + c) / 3.0 - centre) < 0.0:
					var swap := b
					b = c
					c = swap
				out.append_array([a, b, c])
	return out


## Main thread only: build an oriented porch-deck or stair-tread collision box.
static func shape_from_box(box: Array) -> CollisionShape3D:
	var bounds := BoxShape3D.new()
	bounds.size = box[1]
	var shape := CollisionShape3D.new()
	shape.shape = bounds
	shape.transform = box[0]
	return shape


## Main thread only: a trimesh collision shape from a triangle list, or null when empty.
static func shape_from_faces(faces: PackedVector3Array) -> CollisionShape3D:
	if faces.is_empty():
		return null
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.set_faces(faces)
	trimesh.backface_collision = true  # a fast body that gets below a surface is pushed back, not lost
	var shape := CollisionShape3D.new()
	shape.shape = trimesh
	return shape


## Drops the NEAR-only children (LOD0 meshes, collision, wading floor) from a built chunk.
static func downgrade_chunk(node: Node3D) -> void:
	var veg := node.get_node_or_null("vegetation")
	if veg != null:
		downgrade_chunk(veg)  # its LOD0 MultiMeshes go, LOD1 takes over from the chunk's middle
	for child in node.get_children():
		var n := String(child.name)
		if n == "facade_kit" or n in NEAR_ROLES or (n.begins_with("veg_") and n.ends_with("_lod0")):
			node.remove_child(child)
			child.queue_free()
		elif child is GeometryInstance3D and (child as GeometryInstance3D).visibility_range_begin > 0.0 and (child as GeometryInstance3D).visibility_range_begin < TERRAIN_LOD1_END_M:
			(child as GeometryInstance3D).visibility_range_begin = 0.0  # the far mesh now stands in for LOD0
			(child as GeometryInstance3D).visibility_range_begin_margin = 0.0


## Materials keyed by role family, for chunk importers running off the main thread.
func materials() -> Dictionary:
	return {
		"road": road_material, "terrain": terrain_material, "water": water_material,
		"marking": marking_material, "building": building_material, "sidewalk": sidewalk_material,
		"barrier": barrier_material, "garage": garage_material, "garage_light": garage_light_material,
		"underpass": underpass_material,
	}


## Wading floor: the water surface sunk by WADE_DEPTH_M, on the water physics layer so only
## people collide with it (cars and traffic keep their mask on the world layer).
static func build_water_floor(water_mesh: Mesh) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "water_floor"
	body.collision_layer = WATER_LAYER_BIT
	body.collision_mask = 0
	body.add_to_group("water")
	var shape := CollisionShape3D.new()
	var trimesh: ConcavePolygonShape3D = water_mesh.create_trimesh_shape()
	trimesh.backface_collision = true
	shape.shape = trimesh
	shape.position.y = -WADE_DEPTH_M
	body.add_child(shape)
	return body


## StaticBody3D with one trimesh shape per mesh.
static func build_collision(meshes: Array[Mesh]) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "collision"
	for m in meshes:
		var shape := trimesh_shape(m)
		if shape != null:
			body.add_child(shape)
	return body


## `m`'s triangles cut into `parts` plain meshes (positions only) for collision, so a big mesh
## becomes several shapes that the streamer can add on separate frames.
static func split_for_collision(m: Mesh, parts: int) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var faces := m.get_faces()
	var tris := faces.size() / 3
	if tris == 0:
		return out
	var per := int(ceil(float(tris) / parts))
	for start in range(0, tris, per):
		var piece := faces.slice(start * 3, mini(start + per, tris) * 3)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = piece
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.append(mesh)
	return out


## One trimesh collision shape for a mesh (the expensive part of a chunk add), or null for
## a mesh with no triangles.
static func trimesh_shape(m: Mesh) -> CollisionShape3D:
	if m == null or m.get_surface_count() == 0:
		return null
	var trimesh: ConcavePolygonShape3D = m.create_trimesh_shape()
	if trimesh == null:
		return null
	var shape := CollisionShape3D.new()
	trimesh.backface_collision = true  # a fast body that gets below a surface is pushed back, not lost
	shape.shape = trimesh
	return shape


static func _mesh_instance(name: String, mesh: Mesh, material: Material, begin: float, end: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = material
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	mi.visibility_range_begin_margin = LOD_FADE_M if begin > 0.0 else 0.0
	mi.visibility_range_end_margin = LOD_FADE_M if end < TERRAIN_LOD2_END_M else 0.0
	# Dithered cross-fade between LODs. A hard cut measured from each chunk's bounds could hide the
	# near mesh before the far one appeared, which showed as roads blinking out for a moment.
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return mi


static func _road_material() -> Material:
	return SurfaceDetail.material("asphalt", 0.9)  # vertex colours (sRGB) with asphalt grain


static func _terrain_material() -> ShaderMaterial:
	# One colour, with the weather's wetness and snow as uniforms (terrain.gdshader).
	var m := ShaderMaterial.new()
	m.shader = preload("res://world/terrain/terrain.gdshader")
	m.set_shader_parameter("base_color", TerrainBuilder.TERRAIN_COLOR)
	return m


## The manifest's fixed spawn (`map.spawn`: x, z, heading_deg), or empty when the pack leaves
## the start to the game (add-proving-ground: the district's author chose the start line).
func manifest_spawn() -> Dictionary:
	var m: Variant = manifest.get("map", {})
	var spawn: Variant = m.get("spawn", {}) if m is Dictionary else {}
	return spawn if spawn is Dictionary and spawn.has("x") and spawn.has("z") else {}


## The road nearest a fixed spawn, or an empty hit when there is none.
func _fixed_spawn_hit() -> Dictionary:
	var fixed := manifest_spawn()
	if fixed.is_empty():
		return {}
	return graph.nearest_edge(Vector3(float(fixed["x"]), 0.0, float(fixed["z"])), 60.0)


## The edge the spawn sits on: the road under a fixed spawn, else the westernmost eastbound
## motorway edge of at least SPAWN_MIN_EDGE_M whose start is nearest the map origin, so the
## game starts mid-district rather than on a stub cut by the import bbox.
func spawn_edge() -> RoadGraph.RoadEdge:
	var fixed_hit := _fixed_spawn_hit()
	if not fixed_hit.is_empty():
		return fixed_hit["edge"]
	var best: RoadGraph.RoadEdge = null
	var best_d := INF
	for eid in graph.sorted_edge_ids():
		var e: RoadGraph.RoadEdge = graph.edges[eid]
		if e.road_class != "motorway" or e.polyline.size() < 2 or e.length_m < SPAWN_MIN_EDGE_M:
			continue
		var d := e.polyline[e.polyline.size() - 1] - e.polyline[0]
		if d.x <= 0.0:
			continue
		var start := e.polyline[0]
		var dist := Vector2(start.x, start.z).length()
		if dist < best_d:
			best_d = dist
			best = e
	return best


## The manifest's fixed spawn when the pack has one (at road height, facing its heading), else a
## sensible spawn on the highway, 20 m into the spawn edge, in the outer lane, facing along it.
func spawn_transform() -> Transform3D:
	var fixed := manifest_spawn()
	if not fixed.is_empty():
		var hit := _fixed_spawn_hit()
		var y := float(hit["point"].y) if not hit.is_empty() else 0.0
		var heading := deg_to_rad(MapGrid.grid_heading_deg(float(fixed.get("heading_deg", 0.0)), MapGrid.rotation_of(manifest)))
		var forward := Vector3(sin(heading), 0.0, -cos(heading))  # grid: 0 along -z, 90 along +x
		return Transform3D(Basis.looking_at(forward, Vector3.UP), Vector3(float(fixed["x"]), y + 1.0, float(fixed["z"])))
	var best := spawn_edge()
	if best == null:
		return Transform3D(Basis(), Vector3(0, 2, 0))
	var p := RoadGeometry.point_at(best.polyline, 20.0)
	var q := RoadGeometry.point_at(best.polyline, 30.0)
	var forward := (q - p)
	forward.y = 0.0
	forward = forward.normalized()
	var lane_w := best.carriageway_m() / maxf(best.lanes_forward + best.lanes_backward, 1)
	var divider := best.carriageway_offset() + best.carriageway_m() * 0.5 - best.lanes_forward * lane_w
	var right := Vector3(-forward.z, 0.0, forward.x)
	var basis := Basis.looking_at(forward, Vector3.UP)
	# The outer (right-hand) lane, beside the shoulder: the player starts on foot on the shoulder.
	return Transform3D(basis, p + right * (divider + (float(best.lanes_forward) - 0.5) * lane_w) + Vector3(0.0, 1.0, 0.0))


## The dug passages and the terrain strips they cut: pedestrian underpasses and road tunnels
## (add-road-tunnels) share the passage material and mesh.
func _build_passages() -> void:
	underpass_chunks = RoadTunnelBuilder.build(graph.edges, UnderpassBuilder.build(graph.pedestrian))
	terrain_holes = RoadTunnelBuilder.holes_by_chunk(graph.edges, UnderpassBuilder.holes_by_chunk(graph.pedestrian))
	tunnel_light_chunks = RoadTunnelBuilder.lights_by_chunk(graph.edges)
