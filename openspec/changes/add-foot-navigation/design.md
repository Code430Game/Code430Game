## Context
- **What walks today:**
  - **Officers** step straight at the player and blend their height toward the player's
    (`police_manager.gd` `_step_officer`, lines ~528-557). Their `OfficerBody` sits on its own
    layer with an empty mask: hittable, never blocking or blocked.
  - **Gang members** do the same (`faction_manager.gd` `_go_to`).
  - **Pedestrians** are plain data on the `WalkGraph` (up to 120, drawn by one MultiMesh). A
    small pool of physics bodies follows the ones nearest the players. They react to a player
    standing ahead (`_player_ahead`) and to weapons, not to cars.
- **#185** added `_approach_patrol_door`: chest-height clearance rays, a ground ray per step, a
  sideways step around the officer's own car, and a 2.5 s "board anyway" safety net.
- **Chunks:** 256 m chunks stream around the players. NEAR chunks (700 m) carry collision built
  from `collision_meshes`: terrain, roads, junctions, barriers, tree trunks, buildings, garages,
  bridges and yards. A worker extracts those meshes' triangles (`MapPack.prepare_shapes` →
  `parts["shape_faces"]`), and the main thread attaches the shapes a few per frame.
- **Budget:** the Steam Deck. 33.3 ms frame floor, 25 ms target, and the benchmark prints
  per-system costs (`benchmark: traffic cost ...`).

## Goals / Non-Goals
- **Goals:**
  - One walkable-area service and one path follower, shared by officers and gang members.
  - Pedestrians step out of the way of cars.
  - Walkers can't pass through walls or float to another level.
  - The same mesh tests the player's own movement: an audit that finds spots the player can't
    step over, and a bot that walks the real player controller in tests.
  - Runtime only, with no pack format change.
  - Measured on the Deck before the system is built out.
- **Non-Goals:**
  - Officers climbing, jumping or using doors and stairs inside buildings (interiors aren't
    walkable today).
  - Pedestrians planning routes (they keep the walk graph).
  - Vehicles (they keep the road graph).
  - Crowds of officers flanking or other squad tactics.

## Decisions

### 1. Godot's NavigationServer3D, baked per chunk at runtime from the chunk's collision triangles
- **Source geometry:** on the chunk worker, right after `prepare_shapes`, build a
  `NavigationMeshSourceGeometryData3D` from `parts["shape_faces"]` (`add_faces` with the
  chunk's transform). Bake it with `NavigationServer3D.bake_from_source_geometry_data` on the
  same worker. The worker already owns these triangles, so there's no scene-tree parse and
  nothing on the main thread but `region_create` / `region_set_navigation_mesh`.
- **Map:** foot navigation gets its own navigation map, not the world's default. Map cell size
  and height match the meshes' (`map_set_cell_size`, `map_set_cell_height`). Edge connections
  are on, with `edge_connection_margin` of about one cell, so neighbouring chunks join.
- **Mesh parameters.** One mesh, shaped like the player, so the same mesh can test the player
  (decision 7). Officers (radius 0.32) and gang members fit in it too. The agent values are
  read from the player at setup, never copied, so they can't drift:
  - `agent_radius` 0.35 (the player's capsule, `player.tscn`);
  - `agent_height` 1.8;
  - `agent_max_climb` = `PlayerConfig.step_height_m` (0.35; kerbs are 0.15);
  - `agent_max_slope` = `PlayerConfig.floor_max_angle_deg` (50°);
  - `cell_height` 0.1, so a climb of 0.35 isn't rounded up to a step the player can't take;
  - `cell_size` 0.4 on deck, 0.3 on high (the spike decides);
  - `filter_baking_aabb` = the chunk's bounds plus a `border_size` of one agent radius, so
    seams line up.
- **Which chunks:** only NEAR chunks within `nav_radius_m` of an anchor (deck 300, high 450).
  The spawn ring (`SPAWN_RING_M` 300) is covered right away: its chunks queue their bakes as
  soon as `build_now` adds them.
- **Lifetime:**
  - A chunk downgraded or freed drops its region (`region_set_map(..., RID())` + `free_rid`).
  - A rebuilt chunk replaces its region.
  - A bake still in flight for a chunk that's gone is discarded, by the same rule as
    `_land_ready` in #182.
- **Alternatives considered:**
  - *Offline bake into the pack.* No Recast in the Python tools. It would need a Godot headless
    step in the pack pipeline and a pack format bump. Kept as the fallback if runtime bakes are
    too slow on the Deck (task 1.4). The GLB chunk cache (`GlbChunks`) shows the pattern.
  - *A 2D grid (AStarGrid2D) per chunk from the heightmap and building footprints.* Cheaper,
    but it can't do levels (garages, bridges, the elevated lobe of the proving ground,
    skywalks), and it has no avoidance.
  - *Steering only (rays and whiskers), no mesh.* That's what #185 does for one car. It can't get
    out of a U-shaped courtyard or around a block.

### 2. `FootNav` (service) and `FootMover` (per walker)
- **`FootNav`** (`game/core/navigation/foot_nav.gd`), one per scene, created next to the
  `ChunkStreamer`:
  - `path(from, to) -> PackedVector3Array`;
  - `closest_point(p)`;
  - `covers(p) -> bool` (a baked region under `p`);
  - `is_reachable(from, to, reach_m)`;
  - a per-frame cap on path queries (`max_paths_per_frame`, default 4), queued, so many walkers
    re-planning at once don't spike a frame;
  - stats for the benchmark line: bakes done, bake ms (max, mean), regions, queries per
    second, query ms.
- **`FootMover`** (`foot_mover.gd`), a `RefCounted` held by each walker:
  - `goal`, `speed`, `arrive_m`;
  - `step(delta) -> Vector3` returns the new position and sets `state` to one of `MOVING`,
    `ARRIVED`, `UNREACHABLE`, `STUCK` or `NO_NAV`;
  - re-plans when the goal has moved more than `repath_m` (2 m) or every `repath_s` (0.5 s),
    staggered per walker;
  - follows path corners, taking its height from the path (never from the goal);
  - feeds an avoidance agent (`agent_set_velocity`, using the safe velocity from the avoidance
    callback) so walkers part around each other and around cars.
- **UNREACHABLE:** the path ends more than `reach_m` (1.5 m) from the goal. The mover walks to
  the path's end and holds there.
- **STUCK:** less than 0.2 m of progress in 2 s. The mover re-plans once, and reports `STUCK` if
  it happens again.
- **NO_NAV:** no baked region under the walker (just streamed in, or outside `nav_radius_m`).
  The mover falls back to today's straight-line step, so nothing freezes while a bake is
  pending. This is the only place the old movement survives.

### 3. Cars and other walkers: avoidance, not carving
- Cars move and aren't in chunk collision, so they're never baked.
  - **Moving cars** (traffic near the players, police cars, players' cars) are avoidance
    obstacles with a radius and their velocity.
  - **Stopped and parked cars** are static obstacles with their box outline
    (`obstacle_set_vertices`), switched over when speed falls below 0.5 m/s.
- Officers and gang members are avoidance agents (2D avoidance, radius 0.35).
- Re-carving the mesh around parked cars would mean re-baking a chunk every time a car parks.
  That's too expensive. If avoidance alone doesn't get walkers past a row of parked cars
  convincingly in play, `add_projected_obstruction` on the bake source is the follow-up.

### 4. Officers
- **Chase:** the goal is the player, or the stop point by a stopped car's driver door. Cover
  points and the walk back to the car use the same mover.
- **The height blend (`lerpf` toward `target.global_position.y`) is removed.**
- **The player can't be reached** (`UNREACHABLE`: on a roof, across water): officers hold at the
  path's end. Their firing rule is unchanged: if they can see the player, they shoot or throw
  nets. At three stars the helicopter keeps its current behaviour. Holding there is an escape
  the player can use, and the proving ground was designed around escapes ("four ways on and off
  to escape the police").
- **Boarding:** the goal is the door point (`_patrol_door`). The mover gets the officer there,
  and #185's last-step checks (within 0.5 m, same level, clear at the chest) decide boarding.
  The 2.5 s "board anyway" safety net stays, but only for `UNREACHABLE` and `STUCK`. That
  should now be rare, so the task notes ask for a print when it fires, to count it on the Deck.
  The sideways step around the bumper is removed: paths go around the car.
- **Officer collision:** `OfficerBody` keeps its layer and empty mask. Officers are kept out of
  walls by the mesh, not by physics. That avoids `CharacterBody3D` costs and keeps hits working
  as they do now.

### 5. Gang members
- Patrol waypoints are snapped to the mesh (`closest_point`). Attack, flee and regroup goals go
  through the mover.
- An unreachable player is handled like the officers': members hold and fire if they can see
  the player, and the crew's existing "lose the player" timer (`LOSE_S`) ends the attack.

### 6. Pedestrians dodge the cars that drive badly (no paths)
- **Which vehicles** (human: "realistically who's going to be driving terribly? Maybe key cars?
  And cars those cars hit ... most of the problem vehicles would just be you, the police, the
  ambulance, police officers, etc"):
  - players' cars, local and remote;
  - police cars;
  - ambulances, and fire trucks once `add-fire-response` lands;
  - the gang's car;
  - traffic cars knocked loose: a traffic agent that is `retired` with its hit physics window
    running (`traffic_manager.gd` `_on_body_hit`), sliding where a crash sent it.

  Traffic driving normally on its lane isn't checked. It stays off the sidewalk, crossings
  already hold it (`crossing_open`), and people standing in its lane elsewhere are handled from
  the traffic side (decision 6b). That also keeps the check cheap: a handful of vehicles
  instead of every car near the players.
- **Who checks:** only pedestrians with a physics body (the pool nearest the players, which is
  where a car can hit one), every `dodge_check_every` physics frames (default 3).
- **Danger:** one of those vehicles within 25 m, faster than 2 m/s, whose footprint grown by
  0.8 m will cover the pedestrian within `dodge_horizon_s` (1.2 s), assuming straight-line
  motion.
- **From behind:** the check doesn't care which way the pedestrian faces. A vehicle from
  outside the pedestrian's view (more than 60° from where they're facing) adds
  `heard_delay_s` (0.3 s) to the reaction delay, unless its siren is on, so cars from behind
  catch more people. A siren, or the player's horn if one exists by then, takes the extra
  delay away.
- **The dodge:**
  - after a per-pedestrian reaction delay (0.15-0.45 s, seeded), so a fast car can still hit
    someone;
  - the pedestrian moves 2.5-3.5 m sideways from the car's line, to the side they're already
    on;
  - the spot is checked with `FootNav.closest_point` within 0.5 m where a mesh is baked, else a
    ground ray plus a chest ray (no building in the way);
  - at `dodge_speed_mps` (5), using the existing flee pose;
  - they return to the ribbon once the car has passed.
- **No safe side:** the pedestrian runs along their path away from the car (the existing flee).
- **Unchanged:** crossings keep `crossing_open`, and pedestrians far from the players are never
  checked.

### 6b. Traffic stops for people standing in its lane
- Traffic keeps headway from player bodies, ambulances and pedestrians on crossings
  (`play_testbed.gd` feeds `_traffic.obstacles` and `obstacle_points`). It knows nothing about
  officers or gang members on foot, or pedestrians in the road away from a crossing
  (mid-dodge, knocked down, or on a way with no sidewalk). So traffic drives through an
  officer who got out in the road.
- The fix: each frame the scene adds to `obstacle_points` the positions of officers and gang
  members on foot, and of pedestrians within the road surface, all within the traffic
  lookahead of a player. "Within the road surface" means near a lane's corridor, checked
  against the lane graph, not with a ray. A cap (`max_person_points`, 24) keeps the
  `_obstacle_gap` loop cheap.
- **Not in this change:** traffic sometimes drives into or through the player's *car*. That
  already breaks the existing "Traffic Yields To Players" requirement, so it's a bug fix with a
  reproducing test first, tracked on its own. Suspected cause, unverified: `_obstacle_gap`
  only checks obstacles on the agent's current lane path, so a car just past a junction or on
  the next segment is seen too late.

### 7. Testing the player's movement with the same mesh (human: "can we also use this to test moving like the player? ... some roads have little bumps in them where another object is say 1' above the ground and the player character can not walk over it")
The mesh is baked to the player's own measurements, so it is a map of where the player should
be able to walk. Two tools use it.

- **Walkability audit** (`--walk-audit`, headless, per pack or district):
  - Samples every 2 m along every walk-graph path and every road edge (centre line and both
    edges, where a player crosses or walks along a road).
  - Flags a sample that isn't on the mesh: it stands inside something, or on something steeper
    than the player can walk.
  - Plans a path between each pair of neighbouring samples. A pair is flagged when there's no
    path, or the path is longer than 1.5 × the straight distance + 3 m. That means something
    across the way that the player can't step over: the 1′ lip, a barrier end, a mis-placed
    prop, a retaining wall cap.
  - Each finding gives:
    - the position, in the HUD's x, y, z format so the human can go there;
    - the walk path or road edge id;
    - the height of the obstruction (a ray down from 2 m) and its collider's role (the chunk
      child it belongs to: `barriers`, `junctions`, `walls`, ...).
  - Writes `walk_audit.json` and `walk_audit.md` to the run's output folder and prints the
    count and the worst 20. It's a tool for the human and for agents, not a CI gate, because
    real data will always have some findings. The proving ground gets a fixed expected count
    in a test, so regressions show.
- **Walk bot** (`game/tests/support/walk_bot.gd`, also usable from `--walk-audit --bot`):
  - Drives the real `Player` along a mesh path through a new test hook, `Player.move_override`
    (a `Vector2` that replaces the stick when set). It never fakes `Input`.
  - Reports `ARRIVED`, `STUCK` (less than 0.2 m of progress in 1 s; position and what's in
    front) or `FELL` (more than 2 m below the path).
  - A spot where the mesh says walkable but the bot gets stuck is a controller bug (for
    example `step_up`'s 0.15 m look-ahead missing a thin lip). The audit lists those
    separately from map findings.
- **Fixture tests** (gdUnit, flat test floor):
  - A 0.30 m box across a path: the bot steps over it, and the mesh agrees it's walkable.
  - A 0.45 m box: the mesh routes around it, and the bot follows the detour.
  - A 0.30 m box only 0.05 m deep (a lip): mesh and bot must agree. If they don't, that's the
    first controller bug to fix.
  - Proving-ground routes: over kerbs, up the garage ramp, across the bridge, across a chunk
    edge.

## Risks / Trade-offs
- **Bake cost on the Deck.** A 256 m chunk at 0.4 m cells is about 410k cells.
  → Task 1 measures this first, with a hard stop for the human. Levers: coarser cells, a smaller
  `nav_radius_m`, baking only the chunks walkers are in, or the offline cache.
- **Chunk seams** (a path that won't cross a chunk edge).
  → A test that plans across a seam on the Ottawa pack, and border and edge-margin settings
  matched to the cell size.
- **Headless tests.** NavigationServer3D runs headless, but the spike must confirm bakes and
  queries return real results under the dummy renderer CI uses. If they don't, the tests run the
  bake synchronously from fixture triangles.
- **Mesh and controller disagree at the margin.** Recast rounds climb to `cell_height`, and the
  controller's `step_up` has its own reach.
  → The walk bot exists to find these. The fixture tests pin the 0.30 / 0.45 m cases, and
  disagreements are listed apart from map findings.
- **Avoidance looks odd around long cars** (circles around boxes).
  → Static box outlines when stopped; tune the radius when moving.
- **Officers hold at a wall instead of rushing the player.** That's on purpose and visible, and
  it gives the player a way to escape. If it reads as dumb in play, the follow-up is officers
  aiming and calling backup to the other side.
- **Co-op:** guests don't bake. Mirrored walkers take positions from snapshots, as today.

## Migration Plan
- **Order:** each numbered section of tasks.md is its own PR, merged in order. Each stops at
  its Deck check (project norm: merge, then try it on the Deck).
- **Rollback:** a config flag `foot_nav.enabled` (default true after section 2). With it off,
  every mover reports `NO_NAV` and walks the old straight line.

## Open Questions
- **Unreachable player:** hold at the closest point (proposed), or also start a timer that
  sends the next car to the other side? Proposed: hold only, and revisit after the Deck try.
- ~~Who dodges?~~ Decided by the human: key vehicles (players, police, ambulance, fire, the
  gang car) and traffic cars those knock loose. Normal traffic stops for people instead
  (decisions 6 and 6b).
- **A drive check next?** The human noted that the car already rides over small steps (its
  underside slopes up at the nose and tail, `placeholder_car.gd` `small_bump`) and the player
  already steps up (`step_up`, 0.35 m). The value here is automating the checks the human now
  does by hand on the Deck. A matching check for cars (curbs and lips across drivable roads
  that still stop the car, from the #145 Deck notes, driven by a bot on top of the existing
  `--autodrive`) belongs in its own change. Proposed: a follow-up proposal once section 3 has
  shown the audit's report shape works.
