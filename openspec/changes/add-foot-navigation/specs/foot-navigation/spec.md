## ADDED Requirements
### Requirement: Walkable Area Streams With The Chunks
Every chunk that carries collision and lies within the preset's navigation radius of a player SHALL have a navigation mesh built from that chunk's collision geometry. The mesh SHALL be baked off the main thread and joined to its neighbours' meshes at the chunk edges. It SHALL be removed when the chunk drops its collision or is freed, and a bake that finishes after its chunk has gone SHALL be discarded.

#### Scenario: Spawn ring
- **WHEN** a player spawns and the spawn ring is built
- **THEN** the spawn ring's chunks get navigation meshes within a few seconds, without a main-thread frame over the streaming budget

#### Scenario: Across a chunk edge
- **WHEN** a path is planned between two points on either side of a chunk boundary, on open ground
- **THEN** the path crosses the boundary instead of ending at it

#### Scenario: Driving away
- **WHEN** a player drives more than the near radius from a chunk
- **THEN** that chunk's navigation mesh is removed with its collision

### Requirement: Walkers Follow Paths
A walker using foot navigation SHALL move along a planned path that goes around walls, buildings and barriers. It SHALL take its height from the path, never from its goal. It SHALL re-plan when the goal moves more than the configured distance or on the configured interval, and the number of path queries per frame SHALL be capped.

#### Scenario: Wall in the way
- **WHEN** a walker's goal is on the far side of a building
- **THEN** the walker walks around the building and never passes through it

#### Scenario: Different level
- **WHEN** a walker's goal is on a garage deck above them that a ramp connects
- **THEN** the walker takes the ramp instead of rising straight up to the goal

### Requirement: Unreachable, Stuck And Not Yet Baked
A walker SHALL report its goal as unreachable when the best path ends more than the configured reach from it, walk to the path's end and hold there. A walker that makes no progress for the configured time SHALL re-plan once, then report itself stuck. A walker with no baked navigation under it SHALL move as it did before foot navigation (a straight line), so no walker freezes while a bake is pending.

#### Scenario: Goal on a roof
- **WHEN** a walker's goal is on a roof no walkable surface reaches
- **THEN** the walker reports it unreachable and stops at the closest point it can reach

#### Scenario: Chunk not baked yet
- **WHEN** a walker stands on a chunk whose navigation mesh hasn't finished baking
- **THEN** the walker keeps moving toward its goal in a straight line until the mesh is there

### Requirement: Moving Obstacles Are Avoided
Walkers using foot navigation SHALL steer around moving vehicles, stopped and parked vehicles, and each other, without those obstacles being baked into the navigation mesh.

#### Scenario: Parked car on the path
- **WHEN** a parked car stands across a walker's path
- **THEN** the walker passes around the car instead of through it

#### Scenario: Two walkers meet
- **WHEN** two walkers walk straight at each other
- **THEN** they pass side by side without overlapping

### Requirement: Shaped Like The Player
The navigation mesh SHALL be baked to the player's measurements, read from the player at setup: capsule radius and height, step height as the maximum climb, and floor angle as the maximum slope. A change to the player's movement settings SHALL change the mesh with no second copy to keep in step.

#### Scenario: Step height changes
- **WHEN** the player's step height is changed in its configuration
- **THEN** the next bake allows climbs up to the new step height

### Requirement: Walkability Audit
A headless audit SHALL check a pack or district for places on its walk paths and roads where a player can't walk: a sample point that isn't on the walkable area, or neighbouring sample points with no path between them or only a long detour. Each finding SHALL give its position in the HUD's x, y, z format, the walk path or road edge, the height of the obstruction and the kind of geometry it belongs to. The audit SHALL write a JSON and a Markdown report and print a summary.

#### Scenario: A lip across the sidewalk
- **WHEN** a sidewalk is crossed by geometry taller than the player's step height
- **THEN** the audit reports that spot with its position, height and geometry kind

#### Scenario: Proving ground baseline
- **WHEN** the audit runs on the proving ground in the tests
- **THEN** its finding count matches the recorded baseline, so new obstructions show up as a test failure

### Requirement: Walk Bot
A test walk bot SHALL drive the real player controller along a planned path through a test input hook (not simulated device input) and report whether the player arrived, got stuck (with position and what is in front) or fell below the path. Where the navigation mesh says a route is walkable but the bot gets stuck, the audit SHALL report it as a movement disagreement, apart from map findings.

#### Scenario: A step the player can take
- **WHEN** the bot walks the player across a 0.30 m tall box on a flat floor
- **THEN** the player steps over it and arrives

#### Scenario: A step the player can't take
- **WHEN** the bot walks the player toward a goal behind a 0.45 m tall box
- **THEN** the planned path goes around the box and the player arrives without getting stuck

### Requirement: Navigation Cost Is Measured
The benchmark SHALL print foot navigation's cost (bakes done, worst and mean bake time, regions, path queries per second, worst and mean query time) next to the other per-system costs. Foot navigation SHALL have a configuration switch that turns it off, so every walker moves as it did before.

#### Scenario: Benchmark run
- **WHEN** the benchmark runs on the Deck
- **THEN** its output includes a foot navigation line with bake and query times

#### Scenario: Switched off
- **WHEN** foot navigation is turned off in its configuration
- **THEN** no navigation meshes are baked and walkers move in straight lines as before
