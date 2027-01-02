## ADDED Requirements
### Requirement: Paved City Ground
The game SHALL draw uncovered ground as pavement where buildings, roads, sidewalks and parking lots
cover enough of its surroundings and the nearest building is not a house, and as grass elsewhere.
Parks, grass and wood areas, house yards and water banks SHALL never be drawn as pavement. The game
SHALL work this out from the map pack as it is, with no change to the pack format, and SHALL give the
same result for the same map on every machine.

#### Scenario: Behind the shops
- **WHEN** a player walks between the backs of two downtown rows
- **THEN** the ground is asphalt or concrete, not lawn

#### Scenario: A downtown park
- **WHEN** a mapped park lies between downtown blocks
- **THEN** the park is green right up to its edge

#### Scenario: A suburban street
- **WHEN** a player drives past houses
- **THEN** their lawns and yards are green

#### Scenario: Rain and snow
- **WHEN** it rains or snow lies
- **THEN** city ground darkens or whitens with the ground beside it
