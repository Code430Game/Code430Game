## ADDED Requirements
### Requirement: Skills Grow With Use
The player SHALL have shooting, driving, stamina, toughness, stealing and lockpicking skills, each with a level from 0 to 10 earned by doing that thing, and each level SHALL improve the tunables that skill governs. Skills SHALL be saved with the player's profile.

#### Scenario: Practice pays
- **WHEN** the player lands enough hits to gain a shooting level
- **THEN** their aim spreads less while moving and settles faster than before

### Requirement: Locked Cars
Parked cars SHALL be locked. The player SHALL get in by breaking in, which is noisy, may set off an alarm and is a crime if witnessed, or by picking the lock, which is quiet and slower. Both times SHALL shorten with the stealing and lockpicking skills.

#### Scenario: Breaking in
- **WHEN** the player breaks into a parked car in view of a pedestrian
- **THEN** it takes the break-in time and the theft is reported

### Requirement: Perks
The player SHALL earn perk points as their skills level and SHALL assign them to perks listed per skill in pack data, on a skills page in the pause menu usable with a controller.

#### Scenario: Assigning a perk
- **WHEN** the player has a perk point and picks a perk on the skills page
- **THEN** the perk's effect applies at once and stays after a restart
