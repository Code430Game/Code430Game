extends SceneTree
## Samples built terrain across pedestrian ribbons. Use -- --baseline for the
## released elevations and original terrain, or -- --load-only to time MapPack.load.
## Run with the same Godot and packs for both reports.
## godot --headless --path game -s res://world/build/sidewalk_ground_report.gd

const PACKS := ["ottawa-centretown", "ottawa-glebe", "ottawa-hintonburg"]
const BURIED_M := 0.05
const SAMPLE_SPACING_M := 2.0
const CROSS_FRACTIONS := [0.05, 0.5, 0.95]
# Y values in PackedVector3Array are floats; allow for rounding on short segments.
const RISE_TOLERANCE_M := 0.00002
const TRIANGLE_EPSILON := 0.000001


class TerrainSamples:
	static func _xz(p: Vector3) -> Vector2:
		return Vector2(p.x, p.z)

	var faces: PackedVector3Array
	var cells: Dictionary = {}
	var origin: Vector2
	var cell_m: float

	func _init(ch: TerrainBuilder.ChunkHeights, mesh: Mesh) -> void:
		faces = mesh.get_faces()
		cell_m = ch.resolution_m
		origin = Vector2(ch.cx, ch.cz) * (ch.samples - 1) * cell_m
		for i in range(0, faces.size(), 3):
			var a := _xz(faces[i])
			var b := _xz(faces[i + 1])
			var c := _xz(faces[i + 2])
			if absf((b - a).cross(c - a)) < TRIANGLE_EPSILON:
				continue
			var bounds := Rect2(a, Vector2.ZERO).expand(b).expand(c)
			var lo := Vector2i(((bounds.position - origin) / cell_m).floor())
			var hi := Vector2i(((bounds.end - origin) / cell_m).floor())
			for z in range(lo.y, hi.y + 1):
				for x in range(lo.x, hi.x + 1):
					var key := Vector2i(x, z)
					if not cells.has(key):
						cells[key] = []
					cells[key].append(i)

	## Highest terrain triangle at the supplied horizontal position.
	func top_at(q: Vector2) -> float:
		var top := -INF
		var key := Vector2i(((q - origin) / cell_m).floor())
		for i: int in cells.get(key, []):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			var ab := _xz(b - a)
			var ac := _xz(c - a)
			var aq := q - _xz(a)
			var det := ab.cross(ac)
			var u := aq.cross(ac) / det
			var v := ab.cross(aq) / det
			if u >= -TRIANGLE_EPSILON and v >= -TRIANGLE_EPSILON and u + v <= 1.0 + TRIANGLE_EPSILON:
				top = maxf(top, a.y + (b.y - a.y) * u + (c.y - a.y) * v)
		return top


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var passed := true
	for name: String in PACKS:
		if args.has("--load-only") and name != PACKS[0]:
			continue
		var dir := "res://../packs".path_join(name)
		var pack := MapPack.new()
		var start := Time.get_ticks_usec()
		if not pack.load(dir):
			quit(1)
			return
		print("%s load_ms=%.3f" % [name, (Time.get_ticks_usec() - start) / 1000.0])
		if not args.has("--load-only"):
			var baseline := args.has("--baseline")
			var raw := RoadGraph.load_from_file(dir.path_join("road_graph.v0.json")) if baseline else pack.graph
			passed = _report(pack, raw.pedestrian, baseline) and passed
	quit(0 if passed else 1)


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _report(pack: MapPack, ways: Array[RoadGraph.PedestrianWay], baseline: bool) -> bool:
	var samples := {}
	for entry: Dictionary in pack.terrain_index["chunks"]:
		var heights := pack.terrain_heights(entry)
		var key := Vector2i(heights.cx, heights.cz)
		var slabs: Array[SidewalkGround.Slab] = []
		if not baseline:
			slabs = SidewalkGround.collect(heights, pack.sidewalk_chunks, pack._sidewalk_bank_edges)
		var ground := TerrainBuilder.build_mesh(heights, 0, pack.terrain_holes.get(key, []), slabs)
		samples[key] = TerrainSamples.new(heights, ground)
	var counts := {}
	var buried_ids := {}
	for w in ways:
		var category := w.profile if not w.profile.is_empty() else ("covered" if w.covered else "surface")
		if category == "surface" and w.layer != 0:
			category = "other level"
		if category == "surface" and w.kind == "steps":
			category = "steps"
		if not counts.has(category):
			counts[category] = [0, 0, 0, 0]
		var tally: Array = counts[category]
		if _sample_way(w, samples, tally) and category in ["surface", "steps"]:
			buried_ids[w.id] = true
	for category: String in counts:
		var tally: Array = counts[category]
		print("  %s: buried %d/%d, over-grade %d/%d" % [category, tally[1], tally[0], tally[3], tally[2]])
	if baseline:
		return true
	if not buried_ids.is_empty():
		print("  surface ways with buried samples: ", buried_ids.keys().slice(0, 20))
	var surface: Array = counts.get("surface", [0, 0, 0, 0])
	return surface[0] > 0 and surface[3] == 0 and buried_ids.is_empty()


func _sample_way(w: RoadGraph.PedestrianWay, samples: Dictionary, tally: Array) -> bool:
	var initial: int = tally[1]
	for i in range(w.polyline.size() - 1):
		var a := w.polyline[i]
		var b := w.polyline[i + 1]
		var run := _xz(a).distance_to(_xz(b))
		tally[2] += 1
		if absf(b.y - a.y) > run * SidewalkBuilder.MAX_WALK_GRADE + RISE_TOLERANCE_M:
			tally[3] += 1
	var pl := RoadGeometry.split_at_chunk_bounds(w.polyline)
	var normals := RoadGeometry.miter_normals(pl)
	for i in range(pl.size() - 1):
		var a := pl[i] + Vector3.UP * SidewalkBuilder.SURFACE_LIFT_M
		var b := pl[i + 1] + Vector3.UP * SidewalkBuilder.SURFACE_LIFT_M
		var half := w.width_m * 0.5
		var n0 := Vector3(normals[i].x, 0.0, normals[i].y) * half
		var n1 := Vector3(normals[i + 1].x, 0.0, normals[i + 1].y) * half
		var stations := ceili(_xz(a).distance_to(_xz(b)) / SAMPLE_SPACING_M)
		for j in range(stations):
			var along := (j + 0.5) / stations
			for across: float in CROSS_FRACTIONS:
				# Barycentric interpolation on the two triangles used by SidewalkBuilder.
				var q := a + n0 * (2.0 * across - 1.0) + (b - a + n0 - n1) * along
				if along + across > 1.0:
					q += (n1 - n0) * (2.0 * (along + across - 1.0))
				var ground: TerrainSamples = samples.get(RoadGeometry.chunk_of(q))
				if ground != null:
					tally[0] += 1
					if ground.top_at(_xz(q)) - q.y > BURIED_M:
						tally[1] += 1
	return tally[1] != initial
