## ADDED Requirements
### Requirement: Hit Locations
Every shot that lands SHALL have a place on the body (head, torso or legs): where the player's shot hit, or for a non-player shooter a place picked by configured weights, and its damage SHALL be scaled by that place's configured multiplier, with tone outcomes (such as tagging out in clean) unchanged.

#### Scenario: Headshot in gritty
- **WHEN** the player shoots an ordinary gang member in the head in `gritty`
- **THEN** one shot downs them, where body shots take three

#### Scenario: Headshot in clean
- **WHEN** the player hits a gang member in the head in `clean`
- **THEN** they are tagged out as by any other hit, with no gore

### Requirement: Cover Stops Shots
A shot that lands SHALL travel from the muzzle to its place on the body, and anything solid in the way (a car's body, a wall) SHALL take the shot instead of the person.

#### Scenario: Shot in the legs through a car door
- **WHEN** a gang member's shot at a player sitting in a car lands on the player's legs
- **THEN** the car's body takes the shot and the player is not hurt

#### Scenario: Head above the door
- **WHEN** a shot at a player sitting in a car lands on their head
- **THEN** the player is hurt, as glass does not stop shots
