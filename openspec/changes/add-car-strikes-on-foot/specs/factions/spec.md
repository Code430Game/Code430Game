## ADDED Requirements
### Requirement: Gang Members Struck By A Vehicle
A vehicle closing on a gang member on foot faster than a configured speed SHALL strike them as it strikes a pedestrian, with the tone's gang outcome: knocked down and thrown in gritty and dystopia, tagged out and never thrown in clean. A slower nudge SHALL only stagger them, stopping at walls. The vehicle SHALL be bumped back. When the player drives, a strike SHALL count as an attack on the crew.

#### Scenario: Driving into a gang in gritty
- **WHEN** the player drives at 40 km/h into a gang member in gritty
- **THEN** the member is thrown as a ragdoll, leaves the fight, the car is bumped back and the crew attacks

#### Scenario: Clean
- **WHEN** the player drives into a gang member in clean
- **THEN** the member is tagged out, sitting with hands up, and is never thrown

#### Scenario: A slow nudge
- **WHEN** a car rolls into a gang member at walking pace
- **THEN** the member staggers aside and is not knocked down
