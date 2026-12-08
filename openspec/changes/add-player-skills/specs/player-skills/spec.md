## ADDED Requirements
### Requirement: Skills Grow With Use
The player SHALL have shooting, driving, stamina, toughness, stealing and lockpicking skills, each with a level from 0 to 10 earned by doing that thing, and each level SHALL improve the tunables that skill governs. Skills SHALL be saved with the player's profile.

#### Scenario: Practice pays
- **WHEN** the player lands enough hits to gain a shooting level
- **THEN** their aim spreads less while moving and settles faster than before

### Requirement: Break-In And Picking Times
Breaking into a locked car SHALL be noisy, MAY set off an alarm and SHALL be a crime if witnessed; picking its lock SHALL be quiet and slower. Both times SHALL shorten with the stealing and lockpicking skills.

#### Scenario: Breaking in
- **WHEN** the player breaks into a parked car in view of a pedestrian
- **THEN** it takes the break-in time and the theft is reported

### Requirement: Perks
The player SHALL earn perk points as their skills level and SHALL assign them to perks listed per skill in pack data, on a skills page in the pause menu usable with a controller.

#### Scenario: Assigning a perk
- **WHEN** the player has a perk point and picks a perk on the skills page
- **THEN** the perk's effect applies at once and stays after a restart

### Requirement: Stamina
The player SHALL have a stamina bar shown on the HUD that sprinting drains and resting refills, and SHALL not sprint while it is empty. Its size and refill rate SHALL grow with the stamina skill.

#### Scenario: Out of breath
- **WHEN** the player sprints until the stamina bar is empty
- **THEN** they slow to a run until it refills

#### Scenario: Fitter with practice
- **WHEN** the player gains a stamina level
- **THEN** the bar is larger and refills faster than before

### Requirement: Skills In Co-op
Each peer SHALL keep their own skills and perks, which SHALL apply only to their own actions. The host SHALL own car and door lock state and SHALL time a guest's break-in or pick with that guest's skill.

#### Scenario: A guest picks a lock
- **WHEN** a guest picks a parked car's lock in co-op
- **THEN** the host times the pick with the guest's lockpicking skill and the car is unlocked on every peer
