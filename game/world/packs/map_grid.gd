class_name MapGrid
extends RefCounted
## The map's chunk grid against the real compass (add-rotated-map-grid).
##
## A map pack may turn its grid `map.grid_rotation_deg` degrees clockwise about its origin so a
## row of chunks follows a river. Local x/z then aren't east/south: everything that means the
## real compass (the map's north, the sun, a compass heading in pack data) goes through here.
## Rotation 0 (or absent) is the plain grid, x east and z south.


## The grid rotation in degrees recorded in a map pack's manifest (0 when absent).
static func rotation_of(manifest: Dictionary) -> float:
	return float((manifest.get("map", {}) as Dictionary).get("grid_rotation_deg", 0.0))


## Unit (x, z) direction of true north on a grid turned `rotation_deg` clockwise.
static func north(rotation_deg: float) -> Vector2:
	return Vector2(0.0, -1.0).rotated(-deg_to_rad(rotation_deg))


## A compass heading (0 north, 90 east) as a heading on the grid (0 along -z, 90 along +x).
static func grid_heading_deg(compass_deg: float, rotation_deg: float) -> float:
	return compass_deg - rotation_deg
