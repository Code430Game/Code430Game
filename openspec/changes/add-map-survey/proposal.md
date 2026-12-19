# Change: Survey a map for places a car or a walker gets hurt or stuck

**Status: proposed 2026-12-19 (human: "a claudeless way … to drive the streets in a map, without
pedestrians and traffic, to see where they get stuck or take damage … highlight in our game
where sidewalks are created that don't meet … check bumps in terrain or gaps in sidewalks …
a low token method of identifying issues"; then "Some of the bike lanes on the road side, if
you drive them the car will take damage. I think its the intersections, so a pass on them …
A method to see in game would be good, i wonder if we include them in warp locations on the
map?")**

## Why
Map problems are found by playing: a car takes damage on a bike lane at a junction, a walker
drops through a gap, the player falls through the ground (#330–332). Each one costs a playtest
and a report, and nothing tells us whether a pack update fixed it or added new ones. The road
graph and the sidewalk network already say where every surface is, so plain game logic can
drive and walk all of them and record where things go wrong, with no model in the loop. Claude
(or a person) then reads a short ranked list of spots instead of hours of play.

Parts exist already: `--autodrive` follows the road graph (Deck benchmark), `--bumps` prints
hard vertical jolts, `--junction-report` prints bulging and gapped junctions, and
`EdgeDropReport` finds wheel traps beside roads. They print to the console, cover one route or
one kind of fault, and can't be seen in the game.

## What Changes
- **A survey run** (`scripts/map-survey.sh <pack> [--passes geometry,drive,walk]`), headless on
  the Mac, faster than real time where physics allows, with no traffic and no pedestrians. It
  writes `build/survey/<pack>/<date>/`:
  - `hits.jsonl`: one line per hit (type, x, y, z, road or path id and name, value, time);
  - `summary.json` and `summary.md`: hits within 5 m merged into one spot, worst first, with
    type, count, worst value, position and street name; a few KB for a district;
  - `diff.md`: spots new and gone since the last run of that pack.
- **Geometry pass** (no physics, seconds per district), from the built pack:
  - **sidewalk ends that don't meet** another sidewalk, a crossing or a path within 0.5 m;
  - **joins with a step**: where two walkable or drivable surfaces meet more than
    `small_bump_m` (0.3 m, vehicle_damage.json) apart in height, or 0.15 m for walkers;
  - **bike lanes at junctions**: each cycle-lane strip's end against the junction surface and
    the roadway beside it, for a step or an edge a wheel catches on;
  - **terrain bumps**: the ground sampled every 0.5 m along every road, lane and sidewalk; a
    jump between neighbours over a threshold is a bump;
  - **holes**: a downward ray from above a road or sidewalk that hits nothing (the fall-through
    spots);
  - the existing junction report and wheel traps, folded into the same output.
- **Drive pass**: a car (no traffic) drives every road edge once, and every cycle lane edge
  along its length, crossing each junction it touches. A hit is logged when the car is **stuck**
  (throttle on, under 1 km/h for 3 s), **takes damage** (with the amount and what it struck),
  **jolts** (the existing bump test), **flips**, **leaves the road**, or **falls below the
  ground**. After a stuck, flip or fall it is placed on the next edge and goes on.
- **Walk pass**: the player walks the sidewalk and path network; logs drops, steps too high to
  climb, stuck and falls.
- **Seen in the game** (Tester options): `--survey=<summary.json>` or the newest run for the
  loaded pack adds a **Map problems** kind to the map legend, one place per spot (its type,
  street and count), with the legend's existing Go to (Y) to warp there. The spots show as
  coloured markers in the world and on the map: red stuck or hole, orange damage or step,
  yellow sidewalk gap or bump.

## Impact
- Affected specs: a new capability, map-survey. Uses wayfinding's legend Go to (add-world-menu)
  without changing it for players.
- Affected code: new `game/world/survey/` (geometry checks, drive and walk runners, hit writer),
  `game/scenes/play_testbed.gd` (`--survey-run`, `--survey`), `game/ui/map/map_legend.gd` (the
  Map problems kind), `scripts/map-survey.sh`, `tools/survey/` (merge, rank, diff), tests.
- Not in this change: fixing what the survey finds (each fix is its own PR, map pack or game),
  CI runs of it, and the Deck.
