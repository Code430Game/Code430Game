class_name Horizon
extends RefCounted
## Ground past the map's edge, and the invisible walls on it (add-map-horizon).
##
## The horizon is one static, collision-free mesh around the map's extent: a grid whose lines
## are `fine_m` apart over the extent (plus a margin) and double in spacing outward until they
## pass `far_m` beyond it. Cells on the map are left out; the map's own terrain is there. A
## vertex on the edge takes the ground height there; one outside eases from the height at the
## nearest edge sample to the mean edge height over `ease_m`, so hills at the edge roll down
## (or up) to a level. The shader fades it into the sky's horizon colour with distance from the
## camera, so it ends before the camera's far plane without a seam. It doesn't need to follow
## the camera: the walls keep the camera inside the extent, and the mesh reaches `far_m` past
## every edge.
##
## The walls are thin boxes standing just outside every edge run, from well below the lowest
## edge to well above the helicopter's ceiling.

const SHADER := preload("res://world/terrain/horizon.gdshader")
const SINK_M := 0.3  # the horizon sits this far under the edge so it never pokes over the map
const WALL_THICKNESS_M := 4.0
const WALL_BELOW_M := 200.0
const WALL_ABOVE_M := 600.0  # above the highest edge: past the helicopter's ceiling (180 m)

## Tunables, from the graphics preset (core/settings/presets.json) when it has them.
const DEFAULTS := {
	"horizon_far_m": 9000.0, "horizon_ease_m": 2000.0, "horizon_fine_m": 128.0,
	"horizon_fine_margin_m": 512.0, "horizon_fade_start_m": 2500.0, "horizon_fade_end_m": 7600.0,
	"horizon_grass": [0.30, 0.36, 0.26],
}


## The level the horizon eases to: the mean of the edge samples' heights (0 with none).
static func mean_height(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0.0
	for s: Dictionary in samples:
		total += float(s["h"])
	return total / samples.size()


## Height of the horizon at an outside point `p`: the nearest edge sample's height eased to
## `mean` over `ease_m`. Points past `ease_m` from the extent's bounds are at `mean`.
static func height_at(p: Vector2, samples: Array, mean: float, ease_m: float, bounds: Rect2) -> float:
	if samples.is_empty():
		return mean
	if _distance_to_rect(p, bounds) >= ease_m:
		return mean
	var best := INF
	var h := mean
	for s: Dictionary in samples:
		var d := p.distance_squared_to(s["at"])
		if d < best:
			best = d
			h = s["h"]
	return lerpf(h, mean, smoothstep(0.0, 1.0, sqrt(best) / ease_m))


static func _distance_to_rect(p: Vector2, r: Rect2) -> float:
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.y, 0.0), p.y - r.end.y)
	return Vector2(dx, dz).length()


## Grid lines along one axis: `fine_m` apart over [lo, hi] (snapped to the grid), then each
## step outward twice the last, until `far_m` past the fine span.
static func grid_lines(lo: float, hi: float, fine_m: float, far_m: float) -> PackedFloat64Array:
	var a := floorf(lo / fine_m) * fine_m
	var b := ceilf(hi / fine_m) * fine_m
	var inner: Array[float] = []
	var x := a
	while x <= b + 0.001:
		inner.append(x)
		x += fine_m
	var left: Array[float] = []
	var right: Array[float] = []
	var step := fine_m * 2.0
	var l := a
	var r := b
	while l > a - far_m:
		l -= step
		r += step
		left.push_front(l)
		right.append(r)
		step *= 2.0
	var lines := PackedFloat64Array()
	for v in left + inner + right:
		lines.append(v)
	return lines


## The horizon mesh for `extent`, with heights from `samples` (MapExtent.samples) and `ground`
## (x, z -> height or NAN) for vertices on the edge. `cfg` overrides DEFAULTS.
static func build_mesh(extent: MapExtent, samples: Array, ground: Callable, cfg: Dictionary = {}) -> ArrayMesh:
	var c := DEFAULTS.duplicate()
	c.merge(cfg, true)
	var far_m := float(c["horizon_far_m"])
	var ease_m := float(c["horizon_ease_m"])
	var fine_m := float(c["horizon_fine_m"])
	var margin := float(c["horizon_fine_margin_m"])
	var bounds := extent.bounds()
	var xs := grid_lines(bounds.position.x - margin, bounds.end.x + margin, fine_m, far_m)
	var zs := grid_lines(bounds.position.y - margin, bounds.end.y + margin, fine_m, far_m)
	var mean := mean_height(samples)
	var heights := PackedFloat32Array()
	heights.resize(xs.size() * zs.size())
	for j in range(zs.size()):
		for i in range(xs.size()):
			var p := Vector2(xs[i], zs[j])
			var h := NAN
			if _touches_map(extent, p, fine_m):
				h = ground.call(p.x, p.y)
			if is_nan(h):
				h = height_at(p, samples, mean, ease_m, bounds)
			heights[j * xs.size() + i] = h - SINK_M
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(zs.size() - 1):
		for i in range(xs.size() - 1):
			var centre := Vector2((xs[i] + xs[i + 1]) * 0.5, (zs[j] + zs[j + 1]) * 0.5)
			if extent.covers(centre):
				continue
			var v00 := Vector3(xs[i], heights[j * xs.size() + i], zs[j])
			var v10 := Vector3(xs[i + 1], heights[j * xs.size() + i + 1], zs[j])
			var v01 := Vector3(xs[i], heights[(j + 1) * xs.size() + i], zs[j + 1])
			var v11 := Vector3(xs[i + 1], heights[(j + 1) * xs.size() + i + 1], zs[j + 1])
			for v in [v00, v10, v11, v00, v11, v01]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## Whether a grid point lies on (or at a corner of) a covered chunk: then it is on the edge and
## takes the ground height.
static func _touches_map(extent: MapExtent, p: Vector2, fine_m: float) -> bool:
	var e := fine_m * 0.25
	for d: Vector2 in [Vector2(-e, -e), Vector2(e, -e), Vector2(-e, e), Vector2(e, e)]:
		if extent.covers(p + d):
			return true
	return false


## The horizon node: the mesh with its material (register the material with DayNight as a sky
## shader so it fades into the current sky).
static func build(extent: MapExtent, samples: Array, ground: Callable, cfg: Dictionary = {}) -> MeshInstance3D:
	var c := DEFAULTS.duplicate()
	c.merge(cfg, true)
	var node := MeshInstance3D.new()
	node.name = "Horizon"
	node.mesh = build_mesh(extent, samples, ground, c)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	var g: Array = c["horizon_grass"]
	mat.set_shader_parameter("grass", Color(float(g[0]), float(g[1]), float(g[2])))
	mat.set_shader_parameter("fade_start", float(c["horizon_fade_start_m"]))
	mat.set_shader_parameter("fade_end", float(c["horizon_fade_end_m"]))
	node.material_override = mat
	return node


## Invisible walls on every edge run of `extent`, from WALL_BELOW_M under `low` to WALL_ABOVE_M
## over `high` (the lowest and highest edge heights). One static body, a box per run.
static func build_walls(extent: MapExtent, low: float, high: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "MapEdge"
	body.collision_mask = 0
	var bottom := low - WALL_BELOW_M
	var top := high + WALL_ABOVE_M
	for e: Dictionary in extent.edges():
		var a: Vector2 = e["a"]
		var b: Vector2 = e["b"]
		var out: Vector2 = e["out"]
		var along := a.distance_to(b) + 2.0 * WALL_THICKNESS_M  # overlap the corners
		var mid := (a + b) * 0.5 + out * WALL_THICKNESS_M * 0.5
		var box := BoxShape3D.new()
		box.size = Vector3(along if out.x == 0.0 else WALL_THICKNESS_M, top - bottom, WALL_THICKNESS_M if out.x == 0.0 else along)
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.position = Vector3(mid.x, (top + bottom) * 0.5, mid.y)
		body.add_child(shape)
	return body
