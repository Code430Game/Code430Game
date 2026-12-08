## ADDED Requirements
### Requirement: Line Of Fire
A police officer or gang member SHALL fire at the player only with a clear line of sight to them and with no other member of their own side within 0.8 m of the line between them.

#### Scenario: Behind a wall
- **WHEN** a wall stands between an officer and the player
- **THEN** the officer does not fire

#### Scenario: Down an alley
- **WHEN** officers chase the player into a narrow alley one behind another
- **THEN** only an officer with no other officer in the line fires

### Requirement: Shots Can Miss
Each shot fired at the player by a police officer or gang member SHALL hit with a chance that falls with distance and with the player's speed across the shooter's view. A missed shot SHALL still flash and sound and SHALL show a puff near the player, and SHALL do no damage.

#### Scenario: Near and far
- **WHEN** a member fires many shots at a standing player at 7 m and then at the fire range
- **THEN** a smaller share of the far shots hit than of the near ones

#### Scenario: Running
- **WHEN** the player runs across a shooter's view
- **THEN** a smaller share of shots hit than when they stand still at the same distance

### Requirement: Stray Shots
A shot fired at the player that misses SHALL carry on past them along its line to the weapon's range and hit the first person, vehicle or wall in its path: a pedestrian is knocked down, a vehicle stops it and takes bullet damage when it carries damage (a drivable car), a wall is marked, a gang member hit by a police stray is hit as by any shot, and a police officer hit by a gang member's stray turns the police on that member.

#### Scenario: A crowd behind the player
- **WHEN** an officer's shot misses a player standing in front of pedestrians
- **THEN** a pedestrian in the shot's line can be hit and knocked down, and the people nearby flee

#### Scenario: Crossfire
- **WHEN** a gang member's stray shot hits a police officer
- **THEN** the police fight the gang member who fired it

### Requirement: Aim Settles
A shooter's aim SHALL start poor when they first get a line on their target and improve while the line holds, and SHALL be set back when the target moves across their view or the line is lost. Shooters SHALL differ in skill. The player's own aim SHALL spread while they move and tighten while they stand still, and a still, settled player SHALL aim as true as an unsettled one would without this rule.

#### Scenario: Holding still under fire
- **WHEN** the player stands still in an officer's view for several seconds
- **THEN** the officer's shots hit a larger share than their first shots did

#### Scenario: The player shooting on the move
- **WHEN** the player fires while running
- **THEN** their shots spread wider than when they stop and fire

