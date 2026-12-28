# Design: update-playground

Coordinates are the generator's local metres (x east, z south). `layout.png` is the whole map,
`interchanges.png` the close-ups.

The road plan was drawn as data and checked by script before any of it was built: connectivity in
legal directions, every ramp movement, radii, grades, spacing and block sizes. The checks test the
drawing, not the imported map.

## Traffic always gets back
| Edge | What turns it round |
|---|---|
| North | The three U-turn arcs, now with streets through them |
| East | Bridge Street, curving into Terrace Avenue; Edge Road goes |
| South | South Parade, a ring road every southern street ends on |
| South of the railway | Railway Crescent: over the train by bridge, back by the level crossing |
| West | West Bend, and 1 Lane into South Parade |

The importer's report must show no dead ends other than parking and no one-way traps, and a test
walks the road graph from every node to every other. The spec's "dead end at the map edge" is
removed; road closures keep their own tests on fixtures.

## Interchanges
| Name | Kind | Size | Tightest curve |
|---|---|---|---|
| City | Split diamond: lap side to Riverside Avenue, other side to River Lane | 477 x 110 m | 36 m |
| Park Road | Diamond, two sets of lights | 60 x 290 m | 60 m |
| Cross Boulevard | Cloverleaf: four loops, four outer ramps | 326 x 324 m | 35 m loops |
| East side | Trumpet, one loop and three ramps, to Bridge Street | 212 x 272 m | 35 m loop |

- The highway is already raised in the bottom lobe, so the cross roads pass under it at grade.
- River Lane reaches the city under the highway's raised corner to Eighth Street. A bridge over the
  highway has 48 m to climb 6 m and the limit is 8%.
- Ramp grades reach 5.9% of the 6% allowed for links; Park Exit is the one to watch at import.
- Import after each interchange, not once at the end.

## The lap and the jump
- Same route, start line and direction: 5,082 m today, 5,092 m after. The highway's split and merge
  become 45 m tapers instead of square 6 m steps, and a kink near (906, 470) goes.
- The roundabout's ring grows from 25 to 34 m radius. The lap runs straight through its centre: 82 m
  of run-up, a 61 m island, 122 m straight after. With a 12 degree ramp, a flat landing and no drag,
  jumps at 60 to 100 km/h land on the island. A strip 12 m wide and 8 m high stays clear of trees,
  poles, signs and wires, and no street crosses the lap there.
- The lap timer resets more than 20 m from a loop road (`lap_timer.gd`), and the island's centre is
  34 m from the ring. The jump's own change makes the island part of the lap, so going round and
  jumping both count.

## Areas
- Blocks average at most 90 m a side downtown and 110 m elsewhere. A block with a reserved site (hospital,
  garage, park) fills the rest of its frontage instead of leaving it empty.
- "Gaps" gets a number the tests hold: the share of each block's street frontage with a building,
  a yard or a named open space. Target: downtown 85%, downtown residential 75%. The current
  figures are measured first and recorded in the task.
- The suburbs' southern extension uses curving streets and bulbs from the generator's own arcs.

## Features
- Car tunnel: a street under the downtown blocks using the shipped `tunnel` edge profile
  (add-road-tunnels), with both portals on normal streets.
- Garages: one of each kind the builder supports (multi-storey, underground, door garage).
- Signals: a four-lane two-way approach, a one-way pair, a junction skewed by 30 degrees or more,
  and a wide road meeting a narrower one.

## Rail corridor
- One closed loop about 4.5 km round along the south: two tracks side by side, joined by a turning
  loop of 45 m radius at each end. A train never reverses or meets an end, the same rule as the roads.
- One road bridge over it, one level crossing, two station sites. Nothing else stands in the strip.
- The human suggested the suburban bottom for the train and leaves the tunnels to Ottawa.

## Tests in two sets
- A suite that needs a real map says so with a comment (`# ci: real map`), as `# ci: fast clock`
  does now. `run-game-tests.py` leaves those out unless asked (`--maps`).
- `ci-local.sh` and GitHub ask for them when the change touches `packs.lock.json`,
  `tools/osm_import/`, `game/world/` or a marked suite. A nightly run on main and the release
  workflow always do. When in doubt they run.
- A moved test keeps its assertions. A test only moves when the playground has what it checks;
  a test of real data ("no building stands on a road in Centretown") never moves.

## Decided with the human (2026-12-28)
- One lap stays, with its crossover and a bridge over the river, dropping to street level downtown
  through the roundabout. Its position may change; the road plan found no reason to move it.
- Roads stay internal and loop back.
- Areas: downtown top left, downtown residential top right, suburbs and interchanges at the bottom.
- The train goes in the suburban bottom, in a simple form.

## Alternatives
- Copying Centretown's block measurements: dropped, the human wants a caricature.
- A second test map: two maps to keep up, and neither would be the place to look.
