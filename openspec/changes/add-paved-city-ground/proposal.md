# Change: City ground is paved, not lawn

**Status: proposed 2026-12-31.** The human, about downtown in the playground: "Theres tons of green
space for downtown non-parkspace", and after sidewalks and denser blocks: "The area still seems like
its missing sidewalks and other city items. And theres a lot of awkward spaces."

## Why
The game draws every piece of ground that nothing covers in one grass green. In a suburb that is
right. Downtown it is not: the gaps between buildings, the yards behind shops and the strips along
walls are asphalt or concrete in a real city, and in the game they are lawn. An audit of the
playground's downtown (2026-12-31) found 25 % of it is such leftover ground, more than its roads.
Ottawa's downtown is drawn the same way. Filling each gap with an object would never finish; the
ground itself has to look like city ground.

## What Changes
- **Ground in a built-up block is drawn as worn asphalt and concrete.** A spot is city ground when
  enough of what surrounds it (within 40 m) is buildings, roads, sidewalks and parking, and the
  nearest building is not a house. Parks, grass and wood areas, house yards and water banks are
  never paved.
- **Worked out by the game when a map loads,** from what the map already holds, and kept with the
  map's cached chunks. The pack format does not change and no map has to be exported again: Ottawa,
  Rive-Nord and the playground all get it at once.
- **Drawn by the terrain's own shader** as a second colour with a little variation, wet and snowy
  like the rest. No new meshes and no extra draw calls.

## Not in this change
- Street furniture (benches, bins, hydrants, bus shelters, bike racks): the next proposal, since each
  needs a model and a placing rule. OpenStreetMap maps many of them in Ottawa.
- Rocks and plants (`add-ground-dressing`).

## Impact
- Affected specs: `city-ground` (new).
- Affected code: `game/world/terrain/terrain_builder.gd` (a value per ground point),
  `terrain.gdshader`, a new `game/world/terrain/city_ground.gd`, `map_pack.gd`, the chunk cache's
  version.
- Performance: work at load, cached after the first; the same triangles and draw calls. Load time and
  Deck frame time measured against `main` before merging.
- Co-op: looks only; every peer works out the same ground from the same map.
