## ADDED Requirements
### Requirement: Entering Buildings
Storefronts with a mapped shop or food place, apartment buildings' main doors and doors named in pack overrides SHALL show an enter prompt. Entering SHALL fade to an interior suited to the building's category and leaving SHALL return the player to the street outside that door.

#### Scenario: Into a shop
- **WHEN** the player presses enter at a convenience store's door
- **THEN** they are inside a convenience store interior, and leaving puts them back on the street at that door

### Requirement: Walk-In Buildings
Buildings chosen by a pack override or a story pack SHALL have an open ground floor the player can walk into from the street without a fade.

#### Scenario: A mission location
- **WHEN** a mission sends the player to a walk-in building
- **THEN** the player can walk through its doorway into the ground floor

### Requirement: Hiding Indoors
A wanted player who enters a building where no officer saw them SHALL be out of the police's sight, and officers who saw them enter SHALL follow them in.

#### Scenario: Ducking into a bar
- **WHEN** the player, wanted, enters a bar out of every officer's view
- **THEN** the police lose sight of them

### Requirement: Interiors For Missions
Each interior SHALL have an id that a mission can name as a place to go, meet someone, search or defend.

#### Scenario: Meet inside
- **WHEN** a mission's step is to meet someone in a named interior
- **THEN** the person is inside that interior when the player enters it
