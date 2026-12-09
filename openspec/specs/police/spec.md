# police Specification

## Purpose
Police patrol the city, raise a wanted level when the player commits crimes, and chase, block and arrest the player, with the police helicopter joining at higher levels.
## Requirements
### Requirement: Wanted Level
Witnessed crimes SHALL raise a wanted level of 0 to 3 stars shown on the HUD, and the level SHALL drop a star each time no officer has seen the player for the losing time, ending the chase at zero.

#### Scenario: Shooting near a bystander
- **WHEN** the player fires a gun in `gritty` within the witness distance of a walker
- **THEN** the wanted level rises to at least one star

#### Scenario: Losing the police
- **WHEN** no officer sees the player for the losing time at one star
- **THEN** the wanted level drops to zero and the police cars leave

### Requirement: Pursuit
With a wanted level the game SHALL spawn police cars out of view that chase the player, and officers SHALL get out to chase a player on foot.

#### Scenario: Chase
- **WHEN** the player has two stars
- **THEN** police cars with flashing light bars and sirens drive toward the player

### Requirement: Busted And Wasted
A player held still beside an officer SHALL be busted, and in modes with lethal weapons a player whose health reaches zero SHALL be wasted; both clear the wanted level and respawn the player. In `clean` officers carry a net gun that only holds the player in place.

#### Scenario: Net gun in clean
- **WHEN** an officer's net hits the player in `clean`
- **THEN** the player cannot move or shoot for the net time and loses no health

### Requirement: Helicopter At Three Stars
At three stars a police helicopter SHALL take off from the nearest helipad, circle the player and count as police sight unless the player is under cover, with a searchlight at night, and SHALL return when the level drops.

#### Scenario: Hiding under a bridge
- **WHEN** the helicopter is circling and the player drives under a bridge deck
- **THEN** the helicopter loses sight and the losing timer runs

### Requirement: Readable Pursuit
While wanted, the HUD SHALL show whether police can see the player and, while hidden, how close the player is to losing them. The helicopter SHALL be escapable by speed or by cover, including dense tree canopy, and a patrol car whose officer has got out SHALL stay parked.

#### Scenario: Hidden under a deck
- **WHEN** a wanted player drives under a bridge deck and no unit sees them
- **THEN** the badge turns to the blinking hidden eye and its ring fills toward the time the current stars need, and the stars drop when it is full

#### Scenario: Spotted again
- **WHEN** a hidden player is seen by the helicopter
- **THEN** the badge turns solid with the helicopter mark and the ring empties

#### Scenario: Outrunning the helicopter
- **WHEN** a wanted player drives away in the open faster than the helicopter flies and stays beyond its sight range for its lost time
- **THEN** the helicopter loses them and goes to search where it last saw them

#### Scenario: Hiding under trees
- **WHEN** a wanted player stops under dense tree canopy in a park
- **THEN** the helicopter does not see them through the canopy

#### Scenario: An empty patrol car stays put
- **WHEN** an officer gets out of a patrol car and the player drives off
- **THEN** the empty patrol car does not move

### Requirement: Running Someone Down
A player vehicle striking a pedestrian SHALL be the crime `run_down`, worth one star when witnessed, and every change of the wanted level SHALL be logged with the crime that caused it.

#### Scenario: Brushing a walker
- **WHEN** the player's car knocks down a pedestrian with a walker within the witness distance and no stars
- **THEN** the wanted level rises to one star and the play log's `wanted_level` event names `run_down`

### Requirement: Officers And The Gang
Gunfire by a faction member SHALL be reported as that member's crime so officers respond to it, and officers SHALL fight members when the faction config says so, while the player stays wanted only for the player's own crimes.

#### Scenario: Officers join a gang fight
- **WHEN** a member fires at the player in `gritty` within an officer's sight
- **THEN** a patrol car comes to the member's position, officers engage the member, and the player's wanted level does not rise from the member's shot

### Requirement: Fighting The Police
The player's weapons and fists SHALL reach officers. Officers SHALL react by tone from mode data, never by mode id: they are knocked down in gritty and dystopia, and tagged out without a knock-down in clean. Hitting or downing an officer SHALL raise the wanted level and bring backup.

#### Scenario: Shooting an officer in gritty
- **WHEN** the player shoots an officer with the pistol until their toughness is spent
- **THEN** the officer is knocked down, the wanted level rises by a star for the assault and another for the officer down, and a patrol car heads for that spot

#### Scenario: Painting an officer in clean
- **WHEN** the player hits an officer with the paintball gun until their toughness is spent
- **THEN** the officer sits with their hands up for a while and walks back to their car, and is never knocked down

#### Scenario: A downed officer stops watching
- **WHEN** the only officer who could see the player is knocked down
- **THEN** that officer no longer counts as seeing the player

