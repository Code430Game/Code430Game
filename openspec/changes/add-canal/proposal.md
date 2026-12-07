# Change: The Rideau Canal

**Status: proposed 2026-12-07 (human: "we also have a canal in ottawa which is really just a walled river through the center of town"; "the canal edges are also… walkable. So they're like retaining walls with sidewalk tops (railings downtown but none past dows lake). There are docks and boats on one side… mainly. Also we have locks… which are at the end and explain the water steps").**

## Why
The Rideau Canal runs through the middle of the map, and today it is a river. The importer
treats it like any other water polygon: one flat surface at one height, with the terrain
lowered to a natural, sloping shoreline. The real canal downtown is a stone-walled channel:
vertical walls from the water to a walkable paved top, railings along the downtown stretch
(none south of Dow's Lake), docks with boats moored mostly along one side, and locks where
the water steps down: the flight of eight Ottawa Locks between the Château Laurier and
Parliament Hill down to the Ottawa River, and Hartwells Locks by Carleton. With one surface
height per polygon, the water cannot step at all.

The OSM cache has almost none of the detail: three `man_made=pier` ways and two slipways, no
`waterway=lock_gate` nodes, no lock chambers, no railings on the canal edge. The importer
never asks for them.

## What Changes
- **Importer, fetch:** a canal query alongside the water one: `waterway=canal` and `water=canal`
  ways and relations, `waterway=lock_gate` nodes, `lock=yes` ways, `man_made=pier`,
  `leisure=marina`, `mooring=*`, `leisure=slipway`, and `barrier=fence|handrail|railing` ways
  within 3 m of canal water.
- **Importer, levels:** a canal polygon is split at its lock gates into reaches, each with its
  own water height from the DEM at the reach's banks; lock chambers between gate pairs are their
  own reaches. `water.v0.json` gains `reaches[]` per canal (polygon, height, `lock` id or none)
  and `locks[]` (gate positions, chamber polygon, upper and lower height).
- **Importer, walls:** canal edges become vertical stone walls from the water's floor to the
  bank top (the terrain cut back to the wall's line instead of sloped), reusing the retaining
  wall output (`walls.py`) with a `canal` style. The bank top is a walkable paved strip at least
  2 m wide wherever no path or road already runs there; the existing canal pathways
  (`highway=footway|cycleway` beside the water) sit on it.
- **Importer, railings:** railings from OSM where tagged; where not, a pack rule puts railings
  on the canal walls north of a configured line (Dow's Lake for Ottawa) and none south of it,
  set in `overrides.json` so other packs can choose.
- **Importer, docks:** piers and moorings from OSM as floating docks at the reach's water height;
  where the canal has few tagged, a pack rule places dock runs along a configured side and
  stretch (the east side downtown for Ottawa).
- **Game:** `CanalBuilder` draws each reach at its own height, the walls with a stone material
  and a coping stone, the paved top, railings (a post-and-rail MultiMesh), docks, and lock
  chambers with gates at each end. Moored boats are static props from the base pack (two or
  three hull sizes) placed along docks, a few per dock run. Water steps happen at the gates.
  The bank tops are on the pedestrian walk graph so walkers use them.
- **Not in this change:** working locks (gates opening, water filling), boats that move, the
  winter Skateway, swimming. The canal is not drivable.

## Impact
- Affected specs: `map-water` (canal reaches, walls, railings, docks, locks).
- Affected code: `tools/osm_import/fetch.py`, `water.py`, `walls.py`, a new `canal.py`,
  `pack.py`, `docs/pack-format/water.schema.v0.json`, `tools/tests/test_osm_canal.py` (new);
  `game/world/water/` (a new `canal_builder.gd`), the walk graph, the base pack's boat props.
- Packs: the Ottawa Centretown and Glebe packs are re-exported and re-locked (the canal runs
  through both).
