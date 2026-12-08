## ADDED Requirements
### Requirement: Back Rooms Behind For Lease Fronts
A seeded share of each pack's vacant storefront bays, and at least one when the pack has any, SHALL have a door on the bay's street face that shows an enter prompt to a player on foot. Entering SHALL fade to a back room interior loaded out of sight of the street, only one interior SHALL be loaded at a time, and leaving by the room's exit SHALL return the player to the street outside that door. The same pack SHALL give the same doors on every load.

#### Scenario: In and out
- **WHEN** the player presses enter at the For Lease door on the proving ground and then presses leave at the room's exit
- **THEN** they stand inside the back room after the first fade and on the street outside that door after the second

#### Scenario: Visible door and indoor HUD
- **WHEN** the player approaches a For Lease front with a back room, enters, and then returns to the street
- **THEN** a framed door is visible below the sign, with a matching exit inside
- **AND** the minimap and position readout are hidden while inside and return on the street

#### Scenario: Not from a car
- **WHEN** the player drives up to the door
- **THEN** no enter prompt shows until they are on foot

#### Scenario: A pack with no empty shops
- **WHEN** a pack has no vacant bay
- **THEN** it has no back room door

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

### Requirement: People Inside
An entered interior SHALL have people placed when it loads, at least a clerk or resident and up to a few customers or visitors suited to the kit, and they SHALL flee and report crimes as pedestrians outside do.

#### Scenario: Robbing the shop
- **WHEN** the player draws a weapon inside a convenience store
- **THEN** the customers flee and the clerk reports it to the police

### Requirement: Locked Doors
Doors named locked by a pack override or a mission, and covert or after-hours doors, SHALL refuse entry until unlocked. The player SHALL be able to pick a locked door, taking a time that shortens with the lockpicking skill, or a mission SHALL unlock it.

#### Scenario: Picking a door
- **WHEN** the player picks a locked door
- **THEN** after the picking time the door opens, and a player with a higher lockpicking skill opens it sooner

#### Scenario: A mission opens the way
- **WHEN** a mission step unlocks a named door
- **THEN** the door opens to the player without picking

### Requirement: Interiors In Co-op
The host SHALL own the one loaded interior: peers entering the same building SHALL join it, a peer at a different building's door SHALL be refused while another interior is occupied, and lock state and the people inside SHALL be the same on every peer.

#### Scenario: Two buildings at once
- **WHEN** a guest tries to enter a bar while the host is inside a shop
- **THEN** the guest's door shows it is unavailable until everyone has left the shop

### Requirement: Interiors With Levels
An interior SHALL have at most three levels, all built when the interior loads and joined by stairs that the player, officers, gang and the people inside walk without a fade. A level SHALL be a basement, a full floor, or a part floor open to the level below. Sight and shots SHALL cross an open void between levels and SHALL stop at a floor slab. The aim camera SHALL stay below the slab above the player. The levels of a building taller than the interior SHALL be its lowest, counted from the basement or the ground floor upward.

#### Scenario: Basement to top floor
- **WHEN** the player enters a house with a basement and an upper floor
- **THEN** they can walk down the stairs to the basement and up the stairs to the upper floor with no fade

#### Scenario: A balcony over the dance floor
- **WHEN** the player stands on a club's balcony and an officer stands on the dance floor below in the open
- **THEN** each can see and shoot the other

#### Scenario: Followed upstairs
- **WHEN** an officer who followed the player inside sees them climb to the next level
- **THEN** the officer climbs the stairs after them

#### Scenario: A tall building
- **WHEN** the player enters a building of more than three storeys
- **THEN** the interior has no more than three levels, they are the building's lowest (a basement if the kit has one, then the ground floor upward), and there is no way up beyond the highest
