## ADDED Requirements

### Requirement: Race Track Kerbs
The game SHALL place red and white kerbs beside a raceway's corners, found from the raceway's curvature: along the inside of the corner around its tightest part, and along the outside of its exit. Kerbs on the inside SHALL be deeper than those at the exit, and both ends of a kerb SHALL narrow to the track's edge at 45 degrees. A kerb SHALL lie outside the track's surface, rise no more than 5 cm, and be drivable without stopping or launching a car. A kerb SHALL NOT cross a pit lane, a link or a junction.

#### Scenario: Clipping a corner
- **WHEN** the player drives two wheels over a kerb at 100 km/h
- **THEN** the car rumbles, keeps its speed and stays in the player's control

#### Scenario: A straight
- **WHEN** the track runs straight
- **THEN** it has no kerbs

#### Scenario: The pit lane's entrance
- **WHEN** a corner's kerb would run across the mouth of the pit lane
- **THEN** the kerb stops short of it on both sides
