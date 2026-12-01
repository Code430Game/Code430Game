# Change: World occupancy, one shared grid of who is where

**Status: approved 2026-12-01 (human, after the Deck benchmark found #191 made traffic 3 to 5
times slower: "are we conforming to best practice in this style of gaming for object
detection? ... are we going to have more [issues] as we add more interactivity between
different world elements like pedestrians doing their own thing and trying to avoid each
other", then "I think the add world occupancy (world shared grid), it's a good idea ... Lets do
that.")**

## Why
The Deck benchmark on 2026-12-01 found main's traffic step at 5.6 to 9.2 ms per frame on the
usual Ottawa route. It was 1.74 ms before #188 and 2.03 ms after #189, so #191 is the cause.
Frame time went from 16.0 to 20.7 ms on average, and p99 went from 33 to 94 ms.

#191 made traffic stop for the player's car past junctions, at an angle, and with no body. It
does that by having every traffic car near a player sweep its own footprint along its planned
route against every obstacle, sampling every 0.5 m on curves and lane-change blends
(`_obstacle_gap`, `_path_obstacle_gap`, `_swept_entry`). The behaviour is right, but the cost
is cars × samples × obstacles every frame. Each kind of thing the game adds that reacts to
others multiplies it again: officers and gang members on foot, pedestrians in the road,
knocked-loose cars, co-op players, and later pedestrians avoiding each other.

Each system also keeps its own lists. Traffic has `obstacles` and `obstacle_points` handed in
by the scene. Pedestrians have their own `obstacles`. Police and gang keep their own officer
arrays. A question like "who is within 25 m of this pedestrian" has no cheap answer.

Open-world games usually handle this with one shared spatial index that everything moving
registers into once per frame. Vehicles reason along their lane (1D), with obstacles stamped
onto the lanes they block. People avoid only the few neighbours the grid returns. Each system
has a measured cost budget.

## What Changes
- **New capability `world-occupancy`: a shared grid.** Each physics frame, the moving things
  other systems need to see are registered once into a uniform grid. That covers players (in a
  car or on foot, local and remote) and their parked cars, emergency vehicles, officers, gang
  members, knocked-loose traffic, and the pedestrians that matter now: on a crossing or near a
  player. Traffic driving its lanes and sidewalk walkers away from the players are left out
  until a reader needs them (`grid_traffic`, and foot navigation's pedestrian avoidance). Each entry
  has a footprint, velocity and kind. Any system can ask "what of these kinds is within r of
  here" and visit only nearby cells.
- **Lane occupancy replaces #191's sweep.** When a stepping car queries a lane, reachable
  obstacles are projected onto local lane segments and cached for the frame. Each blocked
  interval has a start and end distance along the lane and a lateral band. A traffic
  car's obstacle check walks its planned route and finds the first interval ahead whose band
  overlaps the car's own band (including a lane-change offset). That is 1D work per car. #191's
  tests stay as the behaviour contract.
- **Pedestrians use the grid.** `PedestrianManager`'s per-pedestrian scan of `obstacles` becomes a
  grid query. Nothing new is added for pedestrians here.
- **A cost check that cannot flake.** The grid and lane occupancy count their work: inserts,
  cells visited, query candidates, lane and segment candidates, intervals stamped, and intervals
  read per route query. Headless scenarios include full traffic and active crossings in Ottawa.
  They fail when a count exceeds its recorded budget, so
  a #191-style regression is caught on the PR, not weeks later on the Deck. The benchmark
  prints a `benchmark: occupancy ...` line.
- **Foot navigation builds on it.** `add-foot-navigation`'s design decisions 3, 6 and 6b now use
  the grid: avoidance neighbours, the set of vehicles pedestrians watch, and "traffic stops for
  people in the road" become an occupancy query and a lane-obstacle kind rather than new
  per-system lists. Its tasks 4.2, 6.1 and 6.3 say so.

## Impact
- Specs: new `world-occupancy`. Traffic's "Traffic Yields To Players" requirement keeps its
  wording; the behaviour must not change.
- Code: a new `game/core/occupancy/` (grid, lane occupancy, config); `traffic_manager.gd`
  (the obstacle check, with #191's sweep code removed); `pedestrian_manager.gd` (obstacle
  scan); `play_testbed.gd` (builds the grid each frame, replacing the hand-built
  `obstacles` / `obstacle_points` wiring); `police_manager.gd` and `faction_manager.gd`
  (register their people); the benchmark line.
- Performance target: the Deck traffic step back to about 2.2 ms or less on the usual route,
  with frame time and p99 back near the after-#189 run (16.0 / 33 ms).
- Co-op: the host builds the grid from what it simulates and from remote players' replicated
  bodies, as today's obstacle list does. Nothing new is replicated.
- No pack, schema or save change.
