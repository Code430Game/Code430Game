## ADDED Requirements
### Requirement: Officers Find Their Way On Foot
Officers on foot SHALL use foot navigation to chase the player, reach cover and walk back to their patrol car. They SHALL NOT pass through walls, buildings or vehicles, or rise or drop to the player's height off the walkable surface. When the player can't be reached, officers SHALL hold at the closest point they can reach and keep their usual rule for firing at a player they can see. An officer boards only by walking to the patrol car's door. The board-anyway fallback after being blocked SHALL apply only when the door is unreachable or the officer is stuck.

#### Scenario: Building between officer and player
- **WHEN** an officer gets out of their car and the player is on foot on the other side of a building
- **THEN** the officer runs around the building to the player

#### Scenario: Player on a roof
- **WHEN** the player stands on a roof no walkable surface reaches
- **THEN** officers stop at the closest point they can reach, fire or throw nets if they can see the player, and don't float up onto the roof

#### Scenario: Back to the car past a parked car
- **WHEN** the player drives off and a parked car stands between an officer and their patrol car's door
- **THEN** the officer walks around the parked car to the door and gets in, without waiting out the blocked fallback
