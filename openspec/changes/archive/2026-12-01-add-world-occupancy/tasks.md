## 1. Grid
- [x] 1.1 `game/core/occupancy/world_occupancy.gd` and `occupancy_config.json` (design 1): kinds, entries with footprint, height band, velocity and source, `begin_frame`, `add`, `query_circle`, `entry`, and the work counters. Move `ObstacleFootprint` and `_vehicle_footprint` here from `traffic_manager.gd`.
- [x] 1.2 Tests: an entry spanning four cells is found from each; kind masks filter; results are in insertion order; `begin_frame` empties the grid but keeps its storage; a tilted car's footprint matches #191's projection; counters count.

## 2. Faster lane lookups
- [x] 2.1 `LanePath.position_at`, `direction_at` and any other walk over `cumulative` from 0 use `bsearch` (design 3). Tests compare against the linear result at many distances on a straight lane, a curved connector and an Ottawa lane.

## 3. Lane occupancy and traffic
- [x] 3.1 `game/core/occupancy/lane_occupancy.gd` (design 2): stamping by corner projection with the band and height filters; per-lane sorted intervals; a route query that walks `planned_paths` and applies the lane-change offset as `_blend_offset` does. `TrafficAgent.width_m` set at spawn. `lane_obstacle_kinds` and `lane_occupancy` (migration flag) in `traffic_config.json`.
  Turning connectors use piece-local projections to match junction stops.
- [x] 3.2 The scene builds the grid each physics frame and adds the players, remote players, ambulances and parked player cars. `TrafficManager`, `PedestrianManager`, `PoliceManager` and `FactionManager` add their own people and cars (design 1, including the order). Crossing pedestrians replace `obstacle_points`.
  The scene snapshots crossings before traffic runs and keeps the existing physics priorities.
- [x] 3.3 `TrafficManager`'s obstacle gap, standoff and `_sidestep` clearances use lane occupancy behind the flag. A test runs old and new on every #191 scenario and asserts stop distances within 0.25 m.
  All five stop measurements passed, with a maximum absolute difference of 0.000008 m.
- [x] 3.4 Switch to lane occupancy. Delete `_path_obstacle_gap`, `_swept_entry`, `_clip_sweep`, `SHIFT_SWEEP_STEP_M`, `_refresh_obstacles`, the `obstacles` / `obstacle_points` inputs and the flag. All of `test_traffic.gd` passes unchanged, or the PR says which test changed and why.

## 4. Pedestrians
- [x] 4.1 `_player_ahead` queries the grid (design 4) and the `obstacles` input goes away. The pedestrian tests pass.

## 5. Cost
- [x] 5.1 The `benchmark: occupancy ...` line (design 5).
- [x] 5.2 `test_occupancy_budget.gd` with `game/tests/data/occupancy_budget.json`: the lap scenario and the parked-across-two-lanes scenario, budgets from the first passing run plus 25%.
  The lap and parked runs averaged 2.87 and 5.57 interval reads per frame; the budgets are 3.5875 and 6.9625.
- [x] 5.3 Mac benchmark on the usual route, before (main) and after: the traffic cost line and the occupancy line, in the PR.
  - Not possible in Codex's sandbox; run by the reviewer on 2026-12-01 (M4 Pro, `godot --path game -- --benchmark=40 --autodrive --preset=deck --mute`, no debugger). Before the profile fixes: traffic step 1.22 / 1.54 ms, grid 0.37, lanes 0.55 to 0.57 ms. After (461db13): traffic step 0.90 ms, grid 0.13, lanes 0.53 ms. The Deck runs this logic about 2.5 to 3x slower; gdUnit timings (`-d`) are about 2.5 to 3x slower than this run, so never compare those to the Deck.

## 6. Foot navigation plan
- [x] 6.1 Edit `openspec/changes/add-foot-navigation/design.md` (decisions 3, 6, 6b) and `tasks.md` (4.2, 6.1, 6.3) as in design 7. `openspec validate add-foot-navigation --strict`.

## 7. Check
- [x] 7.1 `scripts/ci-local.sh` exits 0. `openspec validate add-world-occupancy --strict`.
- [x] 7.2 Deck benchmark on the usual route against main (the reviewer runs `scripts/deck-bench.sh`). Target: traffic step about 2.2 ms or less, and frame avg / p99 near 16.0 / 33 ms.
  - Round 1, 2026-12-01 Deck benchmark (scripts/deck-bench.sh, median of 2, `--benchmark=40 --autodrive --preset=deck`): working-tree 4dbb343: render cpu 0.59 / gpu 5.62 ms measured, physics mean 8.75 ms (max 1159.38), frame avg 26.27 / p99 141.08 ms (paced), first playable 2082 ms.
  - Round 2 (lazy stamping, local segments, narrow band), median of 2: traffic step 2.97 / 3.71 ms, frame avg 17.43 / p99 44.34 ms; occupancy grid 1.03 to 1.07 ms, lanes 1.18 to 1.54 ms.
  - Round 3 (pooled grid, pedestrians registered only when reachable, segment lookups), median of 2: traffic step 2.80 / 4.01 ms, frame avg 17.08 / p99 38.56 ms (main a59c0bb: step 5.6 to 9.2, 20.71 / 93.94). Grid 0.93 to 0.98 ms, lanes 1.37 to 1.71 ms. Not ticked: about 1 ms short of the after-#189 target (2.03 ms, 16.0 / 33). Review found the "grid" cost is mostly `PedestrianManager.register_occupancy`'s per-pedestrian reach filter, which it charges to `grid.cost_usec`; the follow-up profiles a release build there first.
  - After the profile (461db13, merged in #195), median of 2: traffic step 3.10 / 3.31 ms, frame avg 17.20 / p99 36.74 ms; grid 0.38 ms, lanes 1.35 to 1.65 ms (main before #195: 5.6 to 9.2, 20.71 / 93.94). Ticked on the human merging #195 at this result (2026-12-01): about 1 ms over the after-#189 traffic step, which had none of #191's stops. The rest is lane queries near busy crossings; `docs/backlog.md` 2026-12-01 has the profile.
- [x] 7.3 Re-run the Deck benchmarks left open on 2026-12-01: `add-flyable-helicopter` 4.2, `update-police-pursuit` 4.2, `update-traffic-headlights` 2.1, `add-unarmed-combat` 2.1.
  - 2026-12-01 on main 2905998: unarmed combat 2.1, police pursuit 4.2, traffic headlights 2.1 and helicopter 4.2 run and ticked (notes under each).
