## ADDED Requirements
### Requirement: Clearing A Turf
A mission objective of type `clear_turf` SHALL complete when every member of the named turf is
down or scattered at once. While it is active, and after it completes, that turf's crew SHALL NOT
respawn or call backup for the rest of the story. The HUD SHALL show how many members are left.

#### Scenario: Clearing a park
- **WHEN** the player downs the last standing member of the objective's turf
- **THEN** the objective completes and the mission moves to its next step

#### Scenario: No respawns while clearing
- **WHEN** a member of the objective's turf goes down while the step is active
- **THEN** no replacement spawns after the faction's respawn time

#### Scenario: Clean tone
- **WHEN** the tone has no violence and the crew's members are scattered
- **THEN** scattered members count as down for the objective
