## ADDED Requirements
### Requirement: Suburb Streets
The proving ground's suburbs SHALL be a few main roads that carry through traffic, with residential streets between them that bend and lead back into the network at both ends, except a few short ones ending in a turning circle. Neighbouring areas SHALL differ in street pattern, lot width or house type.

#### Scenario: Off the main road and back
- **WHEN** the player turns into a crescent and keeps driving
- **THEN** they come out on a main road or another street without turning round

#### Scenario: Rows back to back
- **WHEN** a residential block has houses
- **THEN** they stand along its two long sides with their back yards meeting in the middle, and none stands on its short ends

### Requirement: River Crossings
The proving ground SHALL have at least three road bridges over the river besides the highway: one in the west, one in the middle joining Tenth Street to Cross Boulevard, and one in the east.

#### Scenario: Downtown without the highway
- **WHEN** the player leaves the cloverleaf northward on Cross Boulevard
- **THEN** they reach downtown over the middle bridge without using the highway

### Requirement: Gang Turf Downtown
The proving ground's gang turf SHALL lie among downtown's small blocks, with buildings along its streets, a way out on every side, and a building that can serve as the gang's hideout.

#### Scenario: Cover and ways out
- **WHEN** a fight starts anywhere in the turf
- **THEN** a building corner is within 30 m and at least two streets lead out
