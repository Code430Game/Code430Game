## ADDED Requirements
### Requirement: Horizon Past The Map
Past the loaded map's extent the game SHALL draw low-detail ground that starts at the map edge's
height, eases to a level, and reaches past the fog in every direction from the camera, without
collision.

#### Scenario: Looking out from the helicopter
- **WHEN** the camera is above the map near its edge
- **THEN** ground continues past the edge to the fog with no gap or cliff at the edge

#### Scenario: Flying along the map
- **WHEN** the camera moves a chunk or more
- **THEN** the horizon moves with it and still reaches past the fog

### Requirement: Map Edge
The game SHALL stop players, vehicles and the helicopter at the loaded map's extent with
invisible walls, and the map views SHALL show the extent.

#### Scenario: Driving off the map
- **WHEN** a car drives toward the map's extent off-road
- **THEN** it stops at an invisible wall on the extent

#### Scenario: Flying off the map
- **WHEN** the helicopter flies toward the extent at any height below its ceiling
- **THEN** it stops at the wall
