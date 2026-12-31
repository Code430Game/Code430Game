## MODIFIED Requirements

### Requirement: Drivable Loop With A Lap Timer
The proving ground's main route SHALL be a closed two-lane ring road with a start line, with the town grid inside it joined to the ring by side streets at signalled and stop-controlled junctions, and the game SHALL time laps across that line, showing the current and best lap on the HUD while the player is on the loop or has been off it for no more than 10 seconds. A crossing SHALL count in any direction traffic may run on the road under the player, and a lap SHALL end only when the line is crossed in the direction it was started. The timer SHALL follow the player, whichever vehicles they use.

#### Scenario: Into town off the ring
- **WHEN** the player turns off the ring at an avenue
- **THEN** they pass a signalled junction into the grid and can rejoin the ring on the far side

#### Scenario: A lap
- **WHEN** the player drives the loop, either way round, and crosses the start line twice in the same direction
- **THEN** the HUD shows the lap time and keeps the best of the session

#### Scenario: Against traffic
- **WHEN** the player crosses the line the wrong way along a one-way road
- **THEN** no lap starts or ends

#### Scenario: Off the loop
- **WHEN** the player is away from the loop for more than 10 seconds
- **THEN** the lap readout hides and a later crossing starts a fresh lap
