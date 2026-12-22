# Change: A horizon past the map's edge, and an invisible wall where the map ends

**Status: proposed 2026-12-22 (human: "fill out the horizon outside of the packs area dynamically so it can just mainly stay at the level its at at the edge and continue forever to give a sense of horizon in the helicopter and elsewhere. I think we should include an invisible edge where the maps actual regions end.")**

## Why
The terrain stops where the loaded districts stop. From the helicopter, or from a hill or bridge,
the world ends in a cliff into the sky colour. Nothing stops a car, walker or helicopter from
leaving the map either.

## What Changes
- **A horizon skirt.** Outside the loaded map's extent (the union of its districts' borders, or
  the terrain's extent for a pack without a border), a low-detail ground mesh carries on: each
  outer vertex takes the height of the nearest map edge, eases to a level (the mean edge height)
  over `horizon_ease_m` (2 km), and runs on to `horizon_far_m` (12 km). It follows the camera
  in steps of a chunk, so it never runs out, and the sky's distance fog hides where it stops. It
  has no collision, roads, buildings or water; its colour is the terrain's grass, darkened with
  distance. Deck: one mesh, a few thousand triangles, one draw; High: the same mesh, further.
- **An invisible edge.** Collision walls stand on the map's extent, from below the lowest ground
  to above the helicopter's ceiling, so cars, walkers, thrown or shot bodies and the helicopter
  stop there. Traffic and pedestrians already stay on the graph. The full map and minimap draw
  the edge as a line.
- **A rotated grid follows the same rules.** The extent is the districts' chunk rectangles in the
  map's own frame (see add-rotated-map-grid), so a tilted map has tilted walls.

## Impact
- Affected specs: world-streaming (ADDED Horizon Past The Map; ADDED Map Edge).
- Affected code: a new `game/world/terrain/horizon.gd` (mesh from the edge heights),
  `map_pack.gd` (the extent, edge heights), `play_testbed.gd` (mounting it, moving it with the
  camera), the edge walls and the map/minimap line; tests.
- Co-op: the horizon and walls are static and local; every peer builds the same from the pack.
- Deck: one extra draw and a few thousand triangles; to be measured on the Deck.
