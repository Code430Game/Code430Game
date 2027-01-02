# Change: Race track kerbs

## Why
Race tracks have red and white kerbs at their corners: low, sloped strips a driver can clip, that
show where the corner is and rumble when touched. Calabogie has bare asphalt edges. The human
asked for them after driving it (add-race-tracks task 5.1). OpenStreetMap rarely maps kerbs.

## What Changes
- The game places kerbs from the track's own shape: along the inside of each corner at its
  tightest part, and along the outside where cars run wide on the way out.
- A kerb is a strip outside the track's edge, 1.7 m deep inside a corner and 1.15 m at its exit,
  rising gently to 5 cm, striped red and white, with both ends cut at 45 degrees. Cars can drive over it: a rumble, no jolt, no block.
- No kerb crosses a pit lane, a link road or a junction.
- Built when the map loads, so no pack format change and no new export.

## Impact
- Affected specs: road-network
- Affected code: `game/world/roads/track_kerbs.gd` (+ `.json`), `map_pack.gd`, `kerb_feel.gd`, `vehicle_audio.gd`, `chase_camera.gd`
- Deck frame time: no new draw calls. Kerbs join each chunk's barrier mesh (vertex colour, solid,
  drawn to 500 m, the same in `deck` and `high`); one level of detail, as all of Calabogie's kerbs
  are about 7,300 triangles. To be measured there (8.7 ms average before). Building them took 0.1 to 0.2 s.
- Co-op: static, the same for every peer. The rumble is local to the driver.
- Depends on: `add-race-tracks`
