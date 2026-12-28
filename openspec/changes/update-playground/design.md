# Design: update-playground

Coordinates are the generator's local metres (x east, z south). `layout.png` draws the new parts
over today's roads.

## Interchanges
The bottom lobe is already a viaduct, so roads pass under it at grade and no new highway bridge is
needed except the trumpet's.

| Where | Kind | Joins |
|---|---|---|
| South straight, (450, 620) | Cloverleaf: four 45-50 m loops, four outer ramps, about 370 m across | New four-lane Cross Boulevard, z 250 to the south edge |
| East straight, (900, 300) | Trumpet: one loop, one ramp over the highway | East Road to the east edge |
| Centre straight, (0, 300) | Diamond with two signalised ramp ends | A cross street in the suburbs |
| Bank straight, x 250 to 700 | Ramps on both sides | Riverside Avenue; River Lane, with a bridge between them |

- Every ramp is a one-lane `motorway_link` with a gore, like today's, and gets its grade from the
  importer. Ramp grades stay within what the importer allows for links.
- The lap carriageway keeps its points: ramps join by `insert_vertex`, as today, so the lap timer
  and loop benchmark don't change.
- Streets that run through an interchange stop short of it. The south-west entrance and the east
  pair are replaced.
- A test walks the lane graph: from each carriageway, every interchange can be left and joined.

## Areas
- Blocks are 60 to 90 m downtown and 80 to 110 m elsewhere. A block with a reserved site (hospital,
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
- A 14 m wide strip at z = 900 from the west edge, curving north past x = 900 and leaving at the
  east edge: two tracks and room for walls or fences, at grade.
- Nothing is built on it except the crossings. Station sites are 110 x 30 m.
- Cross Boulevard and East Road bridge it; one suburban street crosses it at grade.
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
- The highway stays one lap, dropping to street level downtown through the roundabout.
- Areas: downtown top left, downtown residential top right, suburbs and interchanges at the bottom.
- The train goes in the suburban bottom, in a simple form.

## Alternatives
- Copying Centretown's block measurements: dropped, the human wants a caricature.
- A second test map: two maps to keep up, and neither would be the place to look.
