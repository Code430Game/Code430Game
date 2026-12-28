# Change: The playground as the place to see and test everything

**Status: approved 2026-12-28, road plan version 4 (human: "Sure lets build it"; human: "The playground is then a nice easy place we can both use to see a bunch of changes and test a lot of the generic features -- without needing to drive across entire maps either.")**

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
- **Every road stays inside and loops back** (human: "keep the roads internal and looping back on
  each other ... so that traffic needs to return to the internal network instead of getting stuck
  at edges"). No road leaves the map or stops at its edge; a short suburban street may end only in
  a turning circle. The dead end at the east edge goes.
- **Interchanges for both directions** (`interchanges.png`): a trumpet west to Oak Road and Cross
  Park, a cloverleaf on Cross Boulevard beside the gang turf (the ramps and the raised highway are
  why the turf is cut off), and a diamond into the city on Tenth Street.
- **A waterfront.** Top right, the highway moves one block inland, raised, and comes back down to
  the bank road through an S-turn. Five blocks of riverfront apartments take its old place.
- **Downtown reaches further:** a top road (Terrace Avenue) across the whole map, blocks west of
  the roundabout down to the water, and one riverside street (River Lane) to Eighth Street.
- **A one-way ring round Cross Park:** four sides, two lanes, counterclockwise, right turns in and
  out, no lights.
- **The lap stays one loop** with its crossover, river bridges and street-level roundabout. The
  roundabout grows so a ramp piece can later stand on its island and a car can jump through the
  middle as a shortcut (human, 2026-12-28); the piece itself is a later change.
- **A slightly bigger map:** 200 m more to the south (2400 x 1600 m to 2400 x 1800 m), with the
  terrain still 80 chunks.
- **One of everything again:** garages of each kind the game builds, a car tunnel under downtown,
  a pedestrian underpass, and signals on wide, skewed and one-way approaches.
- **Room for a train:** a strip for one closed 7 km loop of two tracks, along the southern suburbs
  and up the west side over the river to a raised downtown station. Two suburban station sites, a
  level crossing and a road bridge over it. The rail stub along the top goes. Tracks and trains
  stay in `add-rail`, which can build its simple surface line here first.
- **Level ground.** Today the river stands above its banks west of about x -450, where nothing is
  built; the waterfront needs it below them.
- **Tests in two sets.** Generic behaviour runs on the playground in every CI run. Checks of the
  real maps' data keep loading the real maps, and run when packs, the importer or world
  generation change, on main nightly, and before a release.

## Authority model (co-op)
Map data and tests only: no new state. Every peer loads the same pack.

## Performance
Streets grow from 50 to 64 km and the blocks fill up, so the pack loads slower and draws more. The
loop benchmark runs on the Deck before and after each map stage and has to stay in the budget
(33.3 ms floor, 25 ms target); vegetation and building counts per chunk keep their caps.

## Impact
- Affected specs: proving-ground (MODIFIED: One Of Everything; ADDED: Area Types; ADDED: Roads Stay Inside;
  ADDED: Interchanges Both Ways; ADDED: Rail Corridor; ADDED: Tests On The Playground).
- Affected code: `tools/proving_ground/` (layout, dressing, emit), the committed pack,
  `scripts/run-game-tests.py`, `scripts/ci-local.sh`, `.github/workflows/`, and the tests that move.
- Kept in place, because tests and habits rely on them: the lap's route and start line, the spawn,
  the roundabout's centre, the river, the turf block, and the emergency services within 600 m of the spawn.
- No pack format change.
- Four PRs, one per stage in `tasks.md`; each leaves a playable map.
