## 1. Grid
- [ ] 1.1 `game/core/occupancy/world_occupancy.gd` and `occupancy_config.json` (design 1): kinds, entries with footprint, height band, velocity and source, `begin_frame`, `add`, `query_circle`, `entry`, and the work counters. Move `ObstacleFootprint` and `_vehicle_footprint` here from `traffic_manager.gd`.
- [ ] 1.2 Tests: an entry spanning four cells is found from each; kind masks filter; results are in insertion order; `begin_frame` empties the grid but keeps its storage; a tilted car's footprint matches #191's projection; counters count.

## 2. Faster lane lookups
- [ ] 2.1 `LanePath.position_at`, `direction_at` and any other walk over `cumulative` from 0 use `bsearch` (design 3). Tests compare against the linear result at many distances on a straight lane, a curved connector and an Ottawa lane.

## 3. Lane occupancy and traffic
- [ ] 3.1 `game/core/occupancy/lane_occupancy.gd` (design 2): stamping by corner projection with the band and height filters; per-lane sorted intervals; a route query that walks `planned_paths` and applies the lane-change offset as `_blend_offset` does. `TrafficAgent.width_m` set at spawn. `lane_obstacle_kinds` and `lane_occupancy` (migration flag) in `traffic_config.json`.
- [ ] 3.2 The scene builds the grid each physics frame and adds the players, remote players, ambulances and parked player cars. `TrafficManager`, `PedestrianManager`, `PoliceManager` and `FactionManager` add their own people and cars (design 1, including the order). Crossing pedestrians replace `obstacle_points`.
- [ ] 3.3 `TrafficManager`'s obstacle gap, standoff and `_sidestep` clearances use lane occupancy behind the flag. A test runs old and new on every #191 scenario and asserts stop distances within 0.25 m.
- [ ] 3.4 Switch to lane occupancy. Delete `_path_obstacle_gap`, `_swept_entry`, `_clip_sweep`, `SHIFT_SWEEP_STEP_M`, `_refresh_obstacles`, the `obstacles` / `obstacle_points` inputs and the flag. All of `test_traffic.gd` passes unchanged, or the PR says which test changed and why.

## 4. Pedestrians
- [ ] 4.1 `_player_ahead` queries the grid (design 4) and the `obstacles` input goes away. The pedestrian tests pass.

## 5. Cost
- [ ] 5.1 The `benchmark: occupancy ...` line (design 5).
- [ ] 5.2 `test_occupancy_budget.gd` with `game/tests/data/occupancy_budget.json`: the lap scenario and the parked-across-two-lanes scenario, budgets from the first passing run plus 25%.
- [ ] 5.3 Mac benchmark on the usual route, before (main) and after: the traffic cost line and the occupancy line, in the PR.

## 6. Foot navigation plan
- [ ] 6.1 Edit `openspec/changes/add-foot-navigation/design.md` (decisions 3, 6, 6b) and `tasks.md` (4.2, 6.1, 6.3) as in design 7. `openspec validate add-foot-navigation --strict`.

## 7. Check
- [ ] 7.1 `scripts/ci-local.sh` exits 0. `openspec validate add-world-occupancy --strict`.
- [ ] 7.2 Deck benchmark on the usual route against main (the reviewer runs `scripts/deck-bench.sh`). Target: traffic step about 2.2 ms or less, and frame avg / p99 near 16.0 / 33 ms.
- [ ] 7.3 Re-run the Deck benchmarks left open on 2026-12-01: `add-flyable-helicopter` 4.2, `update-police-pursuit` 4.2, `update-traffic-headlights` 2.1, `add-unarmed-combat` 2.1.
