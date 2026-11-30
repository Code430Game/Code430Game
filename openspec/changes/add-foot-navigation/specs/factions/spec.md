## ADDED Requirements
### Requirement: Gang Members Find Their Way
Gang members SHALL use foot navigation to patrol, attack, flee and regroup. Patrol waypoints SHALL be snapped to the walkable area. Members SHALL NOT pass through walls, buildings or vehicles, or rise or drop to the player's height off the walkable surface. When the player can't be reached, members SHALL hold at the closest point they can reach and keep firing at a player they can see, and the crew's existing lose-the-player timer SHALL end the attack.

#### Scenario: Attack around a corner
- **WHEN** the crew attacks and the player is behind a building in the turf
- **THEN** the members close in around the building instead of through it

#### Scenario: Patrol stays walkable
- **WHEN** a turf's patrol picks a waypoint inside a building's footprint
- **THEN** the waypoint is moved to the closest walkable point and members walk there
