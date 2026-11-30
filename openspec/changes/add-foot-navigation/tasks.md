Each numbered section is its own PR, merged in order. Merge, then try it on the Deck (project
norm): don't start the next section until the human has run that Deck check, or has said to
go on. Read `design.md` first. The decisions there (one mesh shaped like the player, baked from
the chunk's collision triangles on the worker, avoidance for cars, a straight-line fallback
while not baked) are settled. If one turns out wrong, stop and say so instead of quietly
designing around it.

## 1. Spike: Deck bake cost (stop gate)
- [ ] 1.1 Throwaway branch. Bake one 256 m Ottawa Centretown chunk from `parts["shape_faces"]` on a worker with `NavigationServer3D.bake_from_source_geometry_data`, using the player-shaped parameters, at `cell_size` 0.3, 0.4 and 0.5 (`cell_height` 0.1). Record worker ms, main-thread ms to add the region, polygons and memory.
- [ ] 1.2 Same on the Deck (`scripts/package-linux.sh && scripts/deploy-deck.sh`, run as in the Deck notes): the spawn ring (up to 9 chunks) baking while driving, with the benchmark's CPU/GPU render line before and after.
- [ ] 1.3 Confirm under `--headless` (the CI renderer) that bakes return polygons and `map_get_path` returns real paths. If not, write down what the tests must do instead.
- [ ] 1.4 Post the numbers in the PR or a doc and **stop for the human**. Budget: no main-thread frame over 2 ms from navigation, and the spawn ring baked within 3 s on the Deck. If it's over budget, propose the lever (coarser cells, smaller `nav_radius_m`, baking only occupied chunks, or the offline cache) and wait.

## 2. FootNav: walkable area streams with the chunks
- [ ] 2.1 `game/core/navigation/foot_nav_config.json` (`enabled`, `nav_radius_m`, `cell_size`, `cell_height`, `repath_m`, `repath_s`, `reach_m`, `max_paths_per_frame`, stuck timings) plus per-preset values in `presets.json`. Agent radius, height, climb and slope come from the player at setup (design 1), never from config.
- [ ] 2.2 `MapPack`: build `NavigationMeshSourceGeometryData3D` from `shape_faces` on the worker. `ChunkStreamer`: queue a bake for NEAR chunks within `nav_radius_m`, add the region on the main thread, drop it on downgrade or free, and discard bakes for chunks that are gone or replaced (the `_land_ready` rule).
- [ ] 2.3 `foot_nav.gd`: its own navigation map (cell size and height matched, edge connections on), `path`, `closest_point`, `covers`, `is_reachable`, the per-frame query cap, and stats.
- [ ] 2.4 The benchmark prints a `benchmark: foot nav ...` line. A debug toggle draws the mesh (off by default; follow the existing debug overlays).
- [ ] 2.5 Tests: bake from fixture triangles; a path around a wall; a path up a ramp to a deck; a path across a chunk edge on the Ottawa pack; regions dropped on downgrade; a stale bake discarded; `enabled: false` bakes nothing.
- [ ] 2.6 Deck check: drive and walk around Centretown and the proving ground with the benchmark. Record the foot nav line and the CPU/GPU render line.

## 3. Player walkability audit and walk bot
- [ ] 3.1 `Player.move_override: Vector2` (tests and bot only; when set it replaces the stick in `_move`). One test shows it moves the player with no `Input`.
- [ ] 3.2 `game/tests/support/walk_bot.gd`: follow a `FootNav` path with the real `Player`. Report `ARRIVED`, `STUCK` (position, and the collider and its height in front) or `FELL`.
- [ ] 3.3 Fixture tests on a flat floor: 0.30 m box (bot steps over, mesh agrees), 0.45 m box (mesh routes around, bot follows), 0.30 m tall by 0.05 m deep lip (mesh and bot must agree; if they don't, file it with both results and fix `step_up` or the mesh settings as a separate commit).
- [ ] 3.4 `--walk-audit` (with `--pack=` / `--district=`): samples every 2 m along walk paths and road edges, flags samples off the mesh and neighbours with no path or a detour over 1.5 × straight + 3 m. Writes `walk_audit.json` and `walk_audit.md` (HUD-style x, y, z, path or edge id, obstruction height, geometry kind) and prints the count and worst 20. `--bot` also walks each flagged pair, plus a sample of clean pairs, with the walk bot and lists mesh-vs-controller disagreements separately.
- [ ] 3.5 Proving-ground test: walk-bot routes over kerbs, up the garage ramp, across the bridge and across a chunk edge, plus the audit's finding count against a recorded baseline (update the baseline in the same commit as any change that moves it, and say why).
- [ ] 3.6 Run the audit on Centretown, Glebe and Hintonburg. Put the counts and the worst findings in the PR for the human. Don't fix map data in this PR.

## 4. Officers find their way
- [ ] 4.1 `foot_mover.gd`: path following, re-plan rules, `MOVING` / `ARRIVED` / `UNREACHABLE` / `STUCK` / `NO_NAV`, an avoidance agent (2D, radius 0.35), and a straight-line step for `NO_NAV`.
- [ ] 4.2 Vehicles as avoidance obstacles: moving cars with radius and velocity; stopped or parked cars (below 0.5 m/s) with their box outline. Cover police cars, traffic near the players and players' cars.
- [ ] 4.3 `police_manager.gd`: chase, cover and walk back through the mover. Remove the height `lerpf` toward the target. Unreachable player: hold at the path's end with the firing rule unchanged. Boarding: mover to `_patrol_door`, then #185's last-step checks. Remove the bumper side-step. Keep the 2.5 s fallback for `UNREACHABLE` / `STUCK` only, and print when it fires.
- [ ] 4.4 Tests: building between officer and player (goes around); player on a roof (holds at the closest point, never rises onto it); parked car between officer and door (walks around, boards without the fallback); the existing police combat and pursuit tests still pass. Update any that relied on officers passing through things, and say which in the PR.
- [ ] 4.5 Deck check: a 2- and 3-star chase on foot around buildings in Centretown and on the proving ground. Note how often the boarding fallback printed.

## 5. Gang members find their way
- [ ] 5.1 `faction_manager.gd`: `_go_to` through the mover. Patrol waypoints snapped with `closest_point`. Unreachable player: hold and fire if seen, and `LOSE_S` ends the attack.
- [ ] 5.2 Tests: attack around a building; a waypoint inside a footprint snapped to walkable ground; the existing gang tests still pass.
- [ ] 5.3 Deck check on the proving ground's turf.

## 6. Pedestrians get out of the way of cars; traffic stops for people in the road
- [ ] 6.1 The set of vehicles pedestrians watch (design 6): players' cars, police cars, ambulances, fire trucks (if `add-fire-response` has landed), the gang car, and traffic agents that are `retired` with their hit window running. Build it once per frame in the scene and hand it to `PedestrianManager`, alongside the existing `obstacles` and `emergency`.
- [ ] 6.2 `pedestrian_manager.gd`: for pedestrians with a body, every `dodge_check_every` frames, predict those vehicles over `dodge_horizon_s`. After a seeded reaction delay (0.15-0.45 s, plus `heard_delay_s` for a vehicle from behind without its siren on), dodge 2.5-3.5 m sideways to a spot checked with `FootNav.closest_point` (or a ground ray plus chest ray), then return to the ribbon. With no safe side, flee along the way. Config in `pedestrian_config.json`.
- [ ] 6.3 Traffic stops for people in the road (design 6b): add officers and gang members on foot, and pedestrians within a lane corridor, to `_traffic.obstacle_points` (capped at `max_person_points`).
- [ ] 6.4 Tests: player car onto the sidewalk at 30 km/h from 20 m (dodges, returns); a knocked-loose traffic car sliding at a pedestrian (dodges); a normal traffic car on its lane is not watched; a car arriving sooner than the reaction delay (hit as before); a police car from behind without a siren (reacts later than from the front); wall on the only side (flees along the way); a pedestrian far from the players is never checked; an officer standing in a lane stops the next traffic car; a pedestrian who dodged into the road stops traffic.
- [ ] 6.5 The benchmark's pedestrian cost line includes the dodge checks. Deck check: drive along a busy Centretown sidewalk, ram a traffic car toward the sidewalk, and get out of a patrol car's way in traffic at two stars.

## 7. Wrap up
- [ ] 7.1 `openspec validate add-foot-navigation --strict`. Tick only the tasks whose tests pass, and leave every Deck check for the human to tick.
