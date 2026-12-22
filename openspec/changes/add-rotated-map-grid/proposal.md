# Change: A map grid turned to fit its land

**Status: proposed 2026-12-22 (human, planning the Sainte-Thérèse / Laval map in the district planner: "Can that map selector rotate? A 45° tilt would be perfect to align with the river." Chosen: -45°.)**

## Why
Districts are whole 256 m chunks on a grid whose x runs east and z south. The Rivière des Mille
Îles runs diagonally past Sainte-Thérèse, so a north-up grid can only split the two districts
along a staircase. Turning the whole map's grid lets one straight chunk row follow the river,
and districts fit the land with fewer wasted chunks.

## What Changes
- **Regions may give `grid_rotation_deg`** (clockwise, about the pinned origin; default 0). The
  importer's projection rotates local x/z after UTM, so every layer, the DEM grid and the border
  are in the turned frame. The import box is the lat/lon box around the turned border.
- **Packs record it** as optional `map.grid_rotation_deg` in `pack.json` (additive; absent = 0).
  Districts that join must share origin and rotation; the loader refuses a mix.
- **The game keeps north north.** The full map and minimap turn their north arrow and labels by
  the rotation; the sun's azimuth (day/night) and anything else that means compass north reads
  the rotation from the pack. Driving and the grid are unchanged.
- Existing packs (rotation 0) are byte-identical on re-export.

## Impact
- Affected specs: road-network (ADDED Rotated Map Grid).
- Affected code: `tools/osm_import/projection.py`, `region.py`, `pack.py`, the DEM sampling if it
  bypasses the projector; `docs/pack-format/pack.schema.v1.json` and README; `game/world/packs/
  map_pack.gd` and `pack_loader` (read, refuse mixed rotations), `game/ui/map/minimap.gd`,
  `overview_map.gd`, `game/world/sky/day_night.gd`; `tools/region_picker/districts.html` (the
  planner that writes it); tests and goldens.
- Pack format: an optional field in a shipped manifest schema (additive, like `facade`).
- Co-op: static pack data; every peer reads the same rotation.
