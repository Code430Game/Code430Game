# Change: Ground dressing: rocks, logs and small plants, placed from OpenStreetMap and by rule

**Status: proposed 2026-12-12.** The human: "we need to do some zesting up of the game world and
rocks along the river edges or idk trail edges have them to prevent cars." On the source: "the
river edges would be good to populate with stuff... rocks are simple. Other plants are basic."
"OSM has boulders and rocks?! Then let's use their positioning then when we add them." And: "we
should add the ground dressing as a new spec and use the simpler models. The older pack's models."

## Why
The ground between roads, buildings and trees is bare. Riverbanks are a slope into the water, and
park paths are open to cars: nothing at a river's edge or a trail's end says "not for cars", so
a car can drive along a footpath or into the river. Real places have rocks, logs, bollards and
low plants there. OpenStreetMap records some of them (around our three Ottawa districts: 75
bollards, 12 concrete blocks, 7 large stones, 15 bare-rock areas, no boulder barriers), so we use
those positions where they exist and place the rest by rule where the data is silent.

## What Changes
- **Models from the pack we already use,** Quaternius's *Ultimate Nature Pack* (CC0; the same
  download as our trees, checked against the receipt's checksums): 7 rocks, each plain, mossy and
  snow-capped (0.5–1.25 m, 70–190 triangles); wood logs and tree stumps (plain, mossy, snowy);
  lily pads; grass, short grass and flowers. They join `art/quaternius/ultimate_nature/` with
  their checksums and go through `tools/nature_kit` like the trees. Bollards and concrete blocks
  are simple shapes made in code, like the existing barriers.
- **A new pack file, `dressing.v0.json`,** written by the importer: one row per item (position,
  model, yaw, scale, kind, source). Sources, in priority order:
  1. **OpenStreetMap items at their mapped positions:** `barrier=bollard`, `barrier=block`,
     `barrier=boulder` and `natural=stone` as single items; `natural=bare_rock` areas scattered
     with rocks.
  2. **Shore rocks:** along water edges where open ground a car could reach meets the water, a
     loose row of rocks and the odd log, spaced so a person can step through and a car can't.
     Not where a wall, parapet, guardrail or bridge already guards the edge.
  3. **Trail ends:** where a footway, path or cycleway leaves a road into a park or open ground,
     a pair or row of rocks (or bollards, by setting) across it, with a walking gap.
  4. **Ground cover:** grass clumps and flowers in parks, gardens and along shores; lily pads on
     still water near the shore; logs and stumps in woods and parks. No collision.
- **The game draws it** per chunk as instanced meshes, near tier only for small items, under
  per-preset caps in the pack's priority order. Rocks, logs, stumps, bollards and blocks are
  solid: a car stops against them; pedestrians walk around them. In snow the snowy versions
  swap in, as the trees do.
- OpenStreetMap wins: a rule never places an item where a mapped one already guards the spot.

## Not in this change
- The *Stylized Nature MegaKit* (textured, newer); it may come later.
- Autumn and dead trees and willows from the same pack (a vegetation change of their own).
- Style variants (dead plants in dystopia, extra flowers in clean).
- Big cliff rocks and rock faces.

## Impact
- Affected specs: a new capability, `ground-dressing` (ADDED Dressing In Map Packs, ADDED Mapped
  Items, ADDED Shore Rocks, ADDED Trail-End Blockers, ADDED Ground Cover, ADDED Instanced
  Dressing).
- Affected code: `tools/osm_import/dressing.py` (new) and its config in `road_classes.json`,
  `pipeline.py` and `export.py`; `docs/pack-format/dressing.schema.v0.json` (new) and README;
  `tools/nature_kit/recipes.json` and `build_nature.py`; `art/quaternius/ultimate_nature/`
  (new models and checksums in `SOURCE.md`); `game/world/dressing/ground_dressing.gd` (new),
  the chunk loader, pedestrian obstacles; `LICENSE-ASSETS` (the same pack, more files).
- Map packs: `Location-OttawaOnCa` re-exported with `dressing.v0.json` (a pack release and a
  `packs.lock.json` bump).
- Performance: small, cheap meshes, instanced and capped; Deck frame time measured against `main`
  on the Ottawa route before merging.
