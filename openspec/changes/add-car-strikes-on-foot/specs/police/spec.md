## ADDED Requirements
### Requirement: Officers Struck By A Vehicle
A vehicle closing on an officer on foot faster than a configured speed SHALL strike them with the tone's officer outcome: knocked down and thrown in gritty and dystopia, tagged out in clean. A slower nudge SHALL only stagger them. When the player drives, striking an officer SHALL be `assault_officer`.

#### Scenario: Running down an officer
- **WHEN** the player drives into an officer on foot at 40 km/h in dystopia
- **THEN** the officer is thrown as a ragdoll and the player's wanted level rises for assaulting an officer

#### Scenario: A police car's own officer
- **WHEN** a police car driven by the police touches its own officer on foot
- **THEN** no crime is reported against the player
