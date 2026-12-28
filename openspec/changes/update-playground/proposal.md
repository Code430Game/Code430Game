# Change: The playground as the place to see and test everything

**Status: proposed 2026-12-28 (human: "The playground is then a nice easy place we can both use to see a bunch of changes and test a lot of the generic features -- without needing to drive across entire maps either.")**

## Why
Double Cross (the proving ground) loads in seconds and never drifts, but it isn't good enough to
carry most tests:
- **The highway only works one way.** All six ramps are on the lap carriageway; the other one
  runs 2.2 km with no way on or off (human: "Theres one direction in some places so we should
  upgrade those so most directions are accessible").
- **Large blocks and gaps** around the reserved sites (human: "a lot of oddly large blocks with a
  lot of gaps").
- **Features the game has since gained are missing or thin:** one garage, no road tunnel, three
  signalised junctions, no wide or skewed ones. The bare signal arms on 2026-12-28 were found on
  the Deck, not here.

So 41 of the 149 game test files name the Centretown pack, and four of the five slowest load real
Ottawa districts.

## What Changes
The layout is `layout.png`: every kind of area on one small map, a little exaggerated (human: "I
dont think the playground should be too realistic its almost a comical all area types in one map").
- **Four areas.** Downtown top left (towers, continuous shops, small blocks, the lap at street
  level through the roundabout); downtown residential top right (apartments, terraces, corner
  shops); suburbs at the bottom (yards, driveways, curving streets, a strip mall).
- **Interchanges for both directions.** The lap keeps its route. Its city and west exits gain the
  missing ramps (the west one a diamond), the east exit becomes a trumpet with a road to the east
  edge, and a cloverleaf joins the south straight to a new boulevard.
- **A bigger map:** 400 m more to the south and 300 m to the east (2400 x 1600 m to 2700 x 2000 m).
- **One of everything again:** garages of each kind the game builds, a car tunnel under downtown,
  a pedestrian underpass, and signals on wide, skewed and one-way approaches.
- **Room for a train** through the southern suburbs: a clear corridor for two tracks, two station
  sites, a level crossing and two road bridges over it. The rail stub along the top moves there.
  Tracks and trains stay in `add-rail`, which can build its simple surface line here first.
- **Tests in two sets.** Generic behaviour runs on the playground in every CI run. Checks of the
  real maps' data keep loading the real maps, and run when packs, the importer or world
  generation change, on main nightly, and before a release.

## Authority model (co-op)
Map data and tests only: no new state. Every peer loads the same pack.

## Performance
The area grows by about 40% and the blocks fill up, so the pack loads slower and draws more. The
loop benchmark runs on the Deck before and after each map stage and has to stay in the budget
(33.3 ms floor, 25 ms target); vegetation and building counts per chunk keep their caps.

## Impact
- Affected specs: proving-ground (MODIFIED: One Of Everything; ADDED: Area Types; ADDED:
  Interchanges Both Ways; ADDED: Rail Corridor; ADDED: Tests On The Playground).
- Affected code: `tools/proving_ground/` (layout, dressing, emit), the committed pack,
  `scripts/run-game-tests.py`, `scripts/ci-local.sh`, `.github/workflows/`, and the tests that move.
- Kept in place, because tests and habits rely on them: the lap and its start line, the spawn, the
  roundabout, the river, the turf block, and the emergency services within 600 m of the spawn.
- No pack format change.
- Four PRs, one per stage in `tasks.md`; each leaves a playable map.
