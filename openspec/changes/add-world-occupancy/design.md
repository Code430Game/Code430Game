## Context

The 2026-12-01 Deck bisect (usual Ottawa route, `--benchmark=40 --autodrive --preset=deck`):

| Build | Traffic step | Frame avg | p99 |
|---|---|---|---|
| before #188 (aafb614) | 1.74 ms | 15.7 ms | 30 ms |
| after #189 (b4c8391) | 2.03 ms | 16.0 ms | 33 ms |
| after #191 (a59c0bb) | 5.6 to 9.2 ms | 20.7 ms | 94 ms |

Where #191's time goes, from reading `traffic_manager.gd` at a59c0bb:
- The player's car is always an obstacle, and in the benchmark it drives through traffic. So
  `_obstacle_gap` finds a nearby obstacle for nearly every car within `lookahead_m` (60 m) of
  it.
- Those cars walk their planned route up to the stopping reach. On curved connectors and inside
  lane-change blends, `_path_obstacle_gap` samples every `SHIFT_SWEEP_STEP_M` (0.5 m). Each
  sample calls `position_at` and `direction_at`, then a 4-axis SAT sweep per obstacle.
- `LanePath.position_at` and `direction_at` find their segment by a linear walk over
  `cumulative` from index 0. Each sample therefore costs O(points on the lane).
- `_path_obstacle_gap` loops over every segment of each lane from index 0 even when the window
  is near the end. It looks the car's width up from the catalogue on every call.
  `_obstacle_standoff` (a loop over the edge's lanes) runs before the "anything nearby?" test.

What exists to build on:
- Traffic keeps `_lane_cells` (64 m cells to lane path ids) and `_agents_by_path` (lane to cars
  on it), and steps distant cars at a reduced rate.
- The scene (`play_testbed.gd`, about line 1525) builds `obstacles` (the local player's body,
  remote players, ambulances) and hands the same list to traffic and pedestrians. It also hands
  pedestrians' `crossing_positions()` to traffic as `obstacle_points`.
- `PedestrianManager._player_ahead` scans `obstacles` per pedestrian. Police keep `officers`,
  and the gang keeps its members, in their own arrays.

## Goals / Non-Goals

Goals:
- One grid that any system queries for "what is near here", rebuilt once per physics frame.
- Traffic's obstacle check costs about the same as the lane leader check: 1D along the route.
- Behaviour unchanged. Every #191 test and the rest of `test_traffic.gd` pass as they are. Any
  test that must change says why in the PR.
- A deterministic cost check in CI.
- Traffic step on the Deck back to about 2.2 ms or less on the usual route.

Non-goals:
- New behaviour. Traffic doesn't start stopping for officers or pedestrians in the road here;
  that is `add-foot-navigation` 6.3, which becomes a one-line kind mask on top of this.
- Pedestrian-to-pedestrian avoidance (foot navigation).
- Moving traffic-to-traffic following off `_agents_by_path`. It is already 1D and cheap.
- Threading. Everything stays on the main thread; the point is to do less.

## Decisions

### 1. `WorldOccupancy`: a uniform grid rebuilt each physics frame
- `game/core/occupancy/world_occupancy.gd` (`class_name WorldOccupancy`, a `RefCounted` owned by
  the scene and handed to the managers, so tests can build one directly).
  `occupancy_config.json` holds `cell_m` (default 8), budgets and the debug flag.
- An entry has: `kind` (a bit flag: `PLAYER_CAR`, `PLAYER_FOOT`, `TRAFFIC`, `TRAFFIC_LOOSE` for a
  retired car in its hit window, `PEDESTRIAN`, `OFFICER`, `GANG`, `EMERGENCY`), the 2D
  footprint (centre, right, forward, half size) plus a height band, velocity, and the node or
  agent it stands for.
  - #191's `ObstacleFootprint` and `_vehicle_footprint` (the collision box or convex hull,
    projected when tilted) move here and are reused, not rewritten.
  - People are circles: radius from config, as `person_radius_m` today.
- Each frame: `begin_frame()` clears the cells, keeping the arrays to avoid churn. Sources then
  `add()` their entries, and queries follow. An entry goes into every cell its footprint's
  bounding box touches. Cells are a `Dictionary` from `Vector2i` to `PackedInt32Array` of entry
  indices.
- Who adds:
  - the scene: the local player's body, remote players' bodies, ambulances, and players' parked
    cars that are still in the world;
  - `TrafficManager`: its active agents within `distant_rate_m` of a player, plus loose cars;
  - `PedestrianManager`: its active agents;
  - `PoliceManager`: officers on foot and patrol cars;
  - `FactionManager`: members on foot and the gang car.
- **Order.** The scene calls `begin_frame()` and adds the players at the top of its
  `_physics_process`. Each manager adds its own people at the start of its own step, before it
  queries. A manager that steps earlier in the frame sees the previous frame's positions for
  managers stepping after it. One frame (16 ms) is acceptable, and is how the hand-built lists
  behave today. If the existing physics priorities don't give this order, set them and say so.
- Queries: `query_circle(centre, radius, kinds) -> PackedInt32Array` (entry indices in insertion
  order, so results are deterministic) and `entry(i)`. No allocation per query beyond the
  result array.

### 2. Lane occupancy: obstacles stamped onto lanes once per frame
- `game/core/occupancy/lane_occupancy.gd`, owned by `TrafficManager` (it needs `lanes` and
  `_lane_cells`), rebuilt right after the grid has its players and before traffic steps.
- The lane obstacles are the kinds traffic stops for today: `PLAYER_CAR`, `PLAYER_FOOT`,
  `EMERGENCY`, plus crossing people. Crossing people are today's `obstacle_points`, kept as
  `PEDESTRIAN` entries flagged `on_crossing`, or a separate point list if that's simpler. The
  mask lives in `traffic_config.json` (`lane_obstacle_kinds`). Only obstacles within
  `lookahead_m` plus the stopping reach of a player are stamped.
- **Stamping.** For each obstacle, take the lanes in the `_lane_cells` near its footprint. For
  each lane, project the footprint's four corners (people: centre ± radius) with
  `LanePath.closest`:
  - the stations give the interval `[s0, s1]` (min and max);
  - the signed lateral offsets give the band `[l0, l1]`.
  - Skip the lane when the band is entirely outside the widest car's half width plus the
    lane-change reach (`LANE_BAND_M`, from the catalogue's widest vehicle), or when the height
    band misses the lane's height there (decks and bridges: the existing
    `OBSTACLE_VERTICAL_REACH_M` rule).
  - Footprints are much smaller than lane curve radii, so corner projection matches the swept
    test closely. The #191 tests are the proof. If a curved-connector case fails, add the
    footprint's edge midpoints as extra projected points rather than going back to sweeping.
- Each lane's intervals are kept sorted by `s0`: lane id to a small array of
  `{s0, s1, l0, l1, entry}`.
- **The car's query** replaces `_obstacle_gap`:
  - Walk the same planned route as today (`_next_on_route`, `planned_paths`), up to the same
    reach (`maxf(lookahead_m, stopping reach)`).
  - On each lane, take the intervals ahead of the car's front.
  - Keep the first whose band overlaps the car's band: its lateral offset ± half its width,
    where the offset includes `_lane_change_offset` blended along the route as
    `_blend_offset` does today.
  - Return the distance to `s0` minus half the car's length.
  - The car's width is stored on the agent at spawn (`TrafficAgent.width_m`), not looked up per
    query.
- `_obstacle_standoff` keeps its rule but runs only when an interval was found.
  `_sidestep`'s two clearance checks query the target lane's intervals the same way.
- **Removed:** `_path_obstacle_gap`, `_swept_entry`, `_clip_sweep`, `SHIFT_SWEEP_STEP_M` and the
  per-frame `_refresh_obstacles` footprint list. `_vehicle_footprint` moves to the occupancy
  code (decision 1).

### 3. `LanePath` lookups by binary search
`position_at`, `direction_at` and anything else that walks `cumulative` from 0 use
`cumulative.bsearch(d)`. This is a pure speed-up with the same results (tests compare against
the linear version on a few lanes), and it helps every caller.

### 4. Pedestrians
`_player_ahead` asks the grid for `PLAYER_CAR | PLAYER_FOOT | EMERGENCY` within
`stop_for_player_m` and keeps its along/side test. Its `obstacles` input goes away.

### 5. Counting work, and a budget check that can't flake
- `WorldOccupancy` and `LaneOccupancy` count, per frame: entries added, cells touched, query
  calls, candidates tested, lanes stamped, intervals stamped, route queries and intervals read.
  `TrafficManager` counts route lanes walked. Counters reset in `begin_frame()`; running totals
  feed the benchmark line.
- `benchmark: occupancy entries N cells N queries N candidates N stamped N route lanes N
  intervals read N (per frame, mean) cost grid X ms lanes Y ms`.
- `game/tests/test_occupancy_budget.gd`:
  - a fixed, seeded headless scenario on the proving ground pack (no physics bodies needed);
  - full traffic around a scripted player car driving the lap for 600 steps;
  - a second run with the player's car parked across two lanes;
  - it asserts each per-frame mean count is at most its budget in
    `game/tests/data/occupancy_budget.json`.
- Budgets are recorded from the first passing run plus 25% headroom. They are updated only in
  the commit that changes the cost, with the reason in the commit message.
- Counting operations, not milliseconds, keeps CI deterministic on any machine.

### 6. Co-op
The host builds the grid from what it simulates plus remote players' bodies, exactly the set
today's `obstacles` list covers. Guests don't run traffic and need no grid. Nothing is
replicated.

### 7. Foot navigation
Edit `add-foot-navigation`'s design and tasks (no code here):
- **Decision 3 / task 4.2:** avoidance neighbours and vehicle obstacles come from
  `query_circle`.
- **Decision 6 / task 6.1:** the vehicles pedestrians watch are a kind mask on the grid
  (`PLAYER_CAR | EMERGENCY | TRAFFIC_LOOSE`, plus police and gang cars), not a list built by the
  scene.
- **Decision 6b / task 6.3:** traffic stops for officers, gang members and pedestrians in the
  road by adding `OFFICER | GANG | PEDESTRIAN` (pedestrians only when off the sidewalk) to
  `lane_obstacle_kinds`. `max_person_points` becomes a cap on stamped person entries.

## Risks / Trade-offs
- **Corner projection vs a true sweep on tight curves.** Covered by #191's tests, and edge
  midpoints are the fallback (decision 2).
- **One frame of staleness between managers.** Same as today's lists. A car at 100 km/h moves
  0.46 m in a frame, inside `min_gap_m`.
- **Stamping cost grows with obstacles × nearby lanes.** It is per obstacle, not per car, and
  only within reach of a player. The budget test covers a busy case. If 6b's people make it
  grow, cap stamped people by distance (as `max_person_points` does).
- **Cell size.** 8 m suits cars and people. Large queries (25 m dodge checks) touch about 49
  cells, which is still cheap. It's configurable.

## Migration Plan
- Build the grid and lane occupancy alongside the old path behind a flag
  (`traffic_config.json` `lane_occupancy`).
- A test runs both on the #191 scenarios and asserts the same stop distances, within 0.25 m.
- Switch to the new path, then delete the old path and the flag in the same PR.
- Deck: I run `scripts/deck-bench.sh` against main (from a worktree at each ref).
- Then re-run the four benchmark tasks left open on 2026-12-01: `add-flyable-helicopter` 4.2,
  `update-police-pursuit` 4.2, `update-traffic-headlights` 2.1 and `add-unarmed-combat` 2.1.

## Open Questions
- None for the human. The behaviour is #191's; the target is the after-#189 cost.
