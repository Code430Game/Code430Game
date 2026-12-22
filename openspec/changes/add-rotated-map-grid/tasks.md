## 1. Importer
- [x] 1.1 `grid_rotation_deg` in regions; `Projector` rotates after UTM (to_local, to_latlon, bbox_local); refused with no pinned origin
- [x] 1.2 The DEM grid and every layer go through the turned frame; `map.grid_rotation_deg` in pack.json
- [x] 1.3 Tests: rotation 0 is byte-identical (goldens unchanged); a 90° turn maps east to south; round trip lat/lon → local → lat/lon within 1 mm; the border box contains the turned chunks

## 2. Game
- [x] 2.1 Read the rotation; joined districts with different rotations are refused
- [x] 2.2 Map and minimap north, the sun's azimuth
- [x] 2.3 Tests: a rotated pack's map shows north at the rotation; the sun rises in the east of the real world

## 3. Tools and docs
- [x] 3.1 The district planner (`tools/region_picker/districts.html`) with the rotation; region and pack format docs
- [x] 3.2 `scripts/ci-local.sh`
