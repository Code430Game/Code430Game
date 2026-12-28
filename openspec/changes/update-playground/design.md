# Design: update-playground

Coordinates are the generator's local metres (x east, z south). `layout.png` is the whole map,
`interchanges.png` the close-ups.

The road plan (version 4) was drawn as data and checked by script before any of it was built:
connectivity in legal directions, every ramp movement, radii, grades, spacing and block sizes. The
checks test the drawing, not the imported map. The generator reads its streets from that data
(`tools/proving_ground/roads.json`), so the map cannot drift from the drawing; sites, dressing and
paths stay in code.

## Traffic always gets back
| Edge | What turns it round |
|---|---|
| North | Terrace Avenue, and the end loops of the residential streets |
| East | Bridge Street, curving into Terrace Avenue; Edge Road goes |
| South | South Parade, which every southern street ends on |
| South of the railway | Railway Crescent: over the train by bridge, back by the level crossing |
| West | Harbour Street into River Lane; 1 Lane into South Parade |

Outer circuit on ordinary streets, about 5.6 km, both directions: Terrace Avenue, Harbour Street,
River Lane, Eighth Street, Riverside Avenue, Bridge Street.

The importer's report must show no dead ends other than parking and no one-way traps, and a test
walks the road graph from every node to every other. The spec's "dead end at the map edge" is
removed; road closures keep their own tests on fixtures.

## Interchanges
| Name | Kind | Where |
|---|---|---|
| Trumpet | One loop (35 m radius) as the northbound exit with a slowing lane, three ramps | West side, x 0, z 475, onto Oak Road |
| Cloverleaf | Four loops (35 m), four outer ramps | Cross Boulevard, x 460; its south end is a roundabout with two slip lanes on South Parade |
| City | Diamond, two sets of lights | Tenth Street, x 500, under the raised highway |

- The cloverleaf is as far east as it fits: closer, its north-east ramp cuts into the turf block.
- The highway runs at z -150 in the top right, 6.5 m up, and descends at 2.7% (limit 4%). At ground
  level the waterfront streets would stop there.
- East corner and S-turn: 134 m and 129 m radius, limit 60 km/h.
- Import after each interchange, not once at the end.

## Cross Park ring
Counterclockwise, all four sides one way, two lanes; every entrance gives way to it. The human
ruled out clockwise (entering and leaving paths cross, since traffic drives on the right) and any
two-way side. Park Road (east) and 2 Lane (south) join 25 m before their corners, so no two streets
meet the ring at one point. Northbound on 1 Lane goes round: 850 m instead of 450 m.

## The lap and the jump
- Same route, start line and direction: 5,082 m today, 5,215 m after. The highway's split and merge
  become 45 m tapers instead of square 6 m steps, and a kink near (906, 470) goes.
- The roundabout's ring grows from 25 to 34 m radius. The lap runs straight through its centre: 82 m
  of run-up, a 61 m island, 122 m straight after. With a 12 degree ramp, a flat landing and no drag,
  jumps at 60 to 100 km/h land on the island. A strip 12 m wide and 8 m high stays clear of trees,
  poles, signs and wires, and no street crosses the lap there.
- The lap timer resets more than 20 m from a loop road (`lap_timer.gd`), and the island's centre is
  34 m from the ring. The jump's own change makes the island part of the lap, so going round and
  jumping both count.

## Areas
- What stands along each road is the `frontage` list in `roads.json`: riverfront apartments, no
  driveways on Oak Road, a scrapyard, storage units, a tyre shop and a motel beside the ramps.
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
- One closed loop about 7 km round: along the south, up the west side, over the river on its own
  bridge to a raised station on Harbour Street. Two tracks side by side, joined by a turning loop at
  each end; climbs of 1.9% at most. A train never reverses or meets an end, the same rule as the roads.
- One road bridge over it, one level crossing, three station sites. Nothing else stands in the strip.
- The human asked for the downtown station ("up and over ... that gives it some purpose") and leaves
  the tunnels to Ottawa.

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
  through the roundabout. In the top right it moves one block inland for the waterfront.
- Roads stay internal and loop back.
- Areas: downtown top left, downtown residential top right, suburbs and interchanges at the bottom.
- The train runs along the suburban bottom and up to downtown, in a simple form.
- The whole layout is built in one go, not one area at a time.
- Houses may move; roads come first.

## Alternatives
- Copying Centretown's block measurements: dropped, the human wants a caricature.
- A second test map: two maps to keep up, and neither would be the place to look.
