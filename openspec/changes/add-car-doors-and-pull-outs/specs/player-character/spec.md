## MODIFIED Requirements
### Requirement: Vehicle Entry And Exit
The player SHALL enter a nearby vehicle with the interact action and exit it again through the driver's door, with the character opening the door, getting in or out and closing it, and the camera and input following the player.

#### Scenario: Enter
- **WHEN** the character stands within 2.5 m of an empty car and presses interact
- **THEN** the character opens the driver's door, gets in and closes it, and the player is driving the car with the chase camera active once the move ends (about a second)

#### Scenario: Exit while stopped
- **WHEN** the player presses interact in a car moving slower than 5 m/s
- **THEN** the driver's door opens, the character steps out and stands beside it on solid ground, and the on-foot camera is active

#### Scenario: Exit refused at speed
- **WHEN** the player presses interact in a car moving faster than 5 m/s
- **THEN** the player stays in the car

## ADDED Requirements
### Requirement: Pulling A Driver Out
A player on foot SHALL be able to pull the driver out of a stopped or slow car at its driver's door with the interact action and then get in, with the driver's reaction following the tone.

#### Scenario: Steal an occupied car
- **WHEN** the player presses interact at the driver's door of a car with a driver moving slower than the configured pull-out speed
- **THEN** the door opens, the driver is pulled out onto the ground, and the player gets in and is driving

#### Scenario: The car gets away
- **WHEN** the car speeds up past the pull-out speed before the pull finishes
- **THEN** the pull is cancelled and the player stays on foot

#### Scenario: Clean pull-out
- **WHEN** a driver is pulled out in `clean`
- **THEN** they stumble out and run, and are never thrown or hurt
