## ADDED Requirements
### Requirement: Out Of The Way Of Cars
A pedestrian near a player SHALL step or jump aside when a moving vehicle is about to hit them. The pedestrian moves after a short reaction delay that varies by pedestrian, sideways from the vehicle's line to a walkable spot clear of buildings, and goes back to their way once the vehicle has passed. When there is no safe spot to the side, the pedestrian SHALL run along their way away from the vehicle. Pedestrians far from every player SHALL NOT be checked.

#### Scenario: Car mounts the sidewalk
- **WHEN** a player drives onto the sidewalk at a pedestrian at moderate speed, from far enough away for them to react
- **THEN** the pedestrian jumps aside out of the car's path and then returns to the sidewalk

#### Scenario: Too fast to dodge
- **WHEN** a car reaches a pedestrian sooner than that pedestrian's reaction delay
- **THEN** the pedestrian is hit as before

#### Scenario: Wall beside the sidewalk
- **WHEN** a car comes at a pedestrian and the only side away from it is a building wall
- **THEN** the pedestrian runs along the sidewalk away from the car instead of stepping into the wall
