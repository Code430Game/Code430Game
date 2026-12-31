## ADDED Requirements
### Requirement: Filled city blocks
The proving ground's city blocks SHALL have no large hollow middle: the middle holds buildings, a lane
or inlet street with buildings along it, or a parking lot with a way in from a street.

#### Scenario: Inlet street of shops
- **WHEN** a player turns off Alder Street into Weaver Court
- **THEN** shops stand along both sides, inside a block whose outside is also built up

#### Scenario: Parking behind the shops
- **WHEN** a car drives into a city lot from its street
- **THEN** it reaches the lot by a driveway, and no building stands on the lot

#### Scenario: Facing the station
- **WHEN** a player stands on Harbour Street beside the downtown station
- **THEN** shops and a parking lot are across the street

#### Scenario: Walking to a shop
- **WHEN** a player walks along a downtown main road
- **THEN** there is a sidewalk from the curb to the shopfronts, not grass

### Requirement: One downtown building line
Downtown, buildings SHALL stand on one line the same distance from the middle of every street, the
sidewalk SHALL run from the curb to that line, and every inlet street SHALL have a sidewalk on both
sides and room for any car or truck in the catalogue to turn round.

#### Scenario: A corner building
- **WHEN** a player walks past the corner of a downtown block
- **THEN** no building stands on the sidewalk and no strip of grass lies between it and the shopfronts

#### Scenario: Turning round in a dead end
- **WHEN** a car or truck reaches the end of an inlet street
- **THEN** it can turn round without touching a building, a car in at most three moves
