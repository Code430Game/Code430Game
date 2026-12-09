## ADDED Requirements
### Requirement: Officers Struck By A Vehicle
A vehicle closing on an officer on foot faster than a configured strike speed SHALL strike them with the tone's officer outcome: knocked down and thrown in gritty and dystopia, tagged out in clean. A slower nudge SHALL only stagger them, and the stagger SHALL stop at walls and vehicles. The vehicle SHALL be bumped back. When the player drives, striking an officer SHALL be `assault_officer`, which the police always know of, with or without another witness. A strike by a police or traffic car SHALL be no crime of the player's.

#### Scenario: Running down an officer
- **WHEN** the player drives into an officer on foot at 40 km/h in dystopia
- **THEN** the officer is thrown as a ragdoll, the car is bumped back and the player's wanted level rises for assaulting an officer

#### Scenario: No other witness
- **WHEN** the player strikes the only officer on a street with nobody else in sight
- **THEN** the wanted level still rises for `assault_officer`

#### Scenario: A police car's own officer
- **WHEN** a police car driven by the police touches its own officer on foot
- **THEN** no crime is reported against the player
