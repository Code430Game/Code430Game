## ADDED Requirements
### Requirement: Out Of The Way Of Cars
A pedestrian near a player SHALL step or jump aside when one of the vehicles that can leave the road is about to hit them. Those vehicles are players' cars, police cars, ambulances, fire trucks, the gang's car, and traffic cars that a collision has knocked out of their lane. The pedestrian moves after a short reaction delay that varies by pedestrian and is longer for a vehicle coming from behind without a siren. They move sideways from the vehicle's line to a walkable spot clear of buildings, and go back to their way once the vehicle has passed. When there is no safe spot to the side, the pedestrian SHALL run along their way away from the vehicle. Traffic driving in its lane and pedestrians far from every player SHALL NOT be checked.

#### Scenario: Car mounts the sidewalk
- **WHEN** a player drives onto the sidewalk at a pedestrian at moderate speed, from far enough away for them to react
- **THEN** the pedestrian jumps aside out of the car's path and then returns to the sidewalk

#### Scenario: Too fast to dodge
- **WHEN** a car reaches a pedestrian sooner than that pedestrian's reaction delay
- **THEN** the pedestrian is hit as before

#### Scenario: Knocked-loose traffic car
- **WHEN** the player rams a traffic car and it slides toward a pedestrian on the sidewalk
- **THEN** the pedestrian jumps aside if their reaction delay allows

#### Scenario: From behind
- **WHEN** a police car without its siren comes at a pedestrian from behind
- **THEN** the pedestrian reacts later than they would to one they can see, and may be hit

#### Scenario: Wall beside the sidewalk
- **WHEN** a car comes at a pedestrian and the only side away from it is a building wall
- **THEN** the pedestrian runs along the sidewalk away from the car instead of stepping into the wall
