# world-occupancy Specification

## Purpose
One spatial grid of the moving things in the world (players, their cars, emergency vehicles, officers, gang members, loose traffic cars and pedestrians), rebuilt each physics frame so traffic, pedestrians and police can find what is near them without scanning everything, the lane occupancy traffic queues on, and the budget that bounds what this costs per frame.
## Requirements
### Requirement: Shared Occupancy Grid
The game SHALL keep one spatial grid of the moving things other systems need to find, rebuilt once per physics frame. It SHALL hold players in a car or on foot (local and remote) and their parked cars, emergency vehicles, officers, gang members, knocked-loose traffic cars, and pedestrians on a crossing or near a player. Traffic cars driving their lanes and other pedestrians SHALL be added when a system that reads them is enabled. Each entry SHALL carry its kind, ground footprint, height band and velocity. Systems that need nearby actors SHALL query the grid by position, radius and kind, and SHALL NOT keep their own lists of other systems' actors.

#### Scenario: Nearby query
- **WHEN** a pedestrian asks for player cars within 25 m
- **THEN** the grid returns the player cars whose footprints are within 25 m, visiting only the cells within that radius

#### Scenario: Pedestrian relevance
- **WHEN** pedestrians are snapshotted for the current frame
- **THEN** the grid retains pedestrians near a player and pedestrians eligible for a traffic obstacle query within a car's conservative reach
- **AND** the grid makes players and emergency vehicles available to pedestrian stop queries

#### Scenario: Rebuilt each frame
- **WHEN** a car moves from one cell to another between physics frames
- **THEN** a query in the next frame finds it in its new cell and not in the old one

### Requirement: Lane Occupancy For Traffic
Each physics frame, traffic SHALL project reachable obstacles onto queried lanes they overlap as intervals of distance along the lane and lateral bands. Projection SHALL use only local lane segments and be cached for that frame. A traffic car SHALL find the first obstacle on its planned route by reading those intervals, comparing the band against its own width and lane-change offset, rather than by testing its footprint against each obstacle.

#### Scenario: Player car across two lanes past a junction
- **WHEN** the player's car stands at an angle across both lanes of the road beyond a junction
- **THEN** traffic approaching on either lane, through the junction, stops short of it without its footprint ever overlapping the player car's

#### Scenario: Obstacle beside the lane
- **WHEN** the player's car is parked fully in the next lane over
- **THEN** a traffic car in its own lane passes it without slowing

### Requirement: Simulation Cost Budget
The occupancy grid and lane occupancy SHALL count their work per frame (entries, cells, query candidates, lanes and segments considered during stamping, stamped intervals, intervals read). Deterministic headless tests SHALL fail when a fixed scenario's mean count per frame, for any counter, exceeds its recorded budget. The scenarios SHALL include active Ottawa crossings with traffic and pedestrians at their Deck caps. The benchmark SHALL print the counts and the time spent.

#### Scenario: A regression is caught on the pull request
- **WHEN** a change makes each traffic car test every obstacle along its whole route again
- **THEN** the budget test fails in CI with the count that went over and its budget

