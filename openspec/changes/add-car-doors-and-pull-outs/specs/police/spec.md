## ADDED Requirements
### Requirement: Officers Pull The Player Out
Officers on foot SHALL keep chasing a player who is driving while the player is within a configured range, and an officer who reaches the driver's door of the player's stopped or slow car SHALL pull the player out, which starts the arrest countdown (the net in `clean`).

#### Scenario: Pulled out at a stop
- **WHEN** the player's car is stopped beside an officer on foot
- **THEN** the officer opens the driver's door and pulls the player out, and the arrest countdown starts

#### Scenario: Driving off first
- **WHEN** the player drives faster than the pull-out speed before the officer finishes the pull
- **THEN** the pull is cancelled and the player keeps driving

#### Scenario: Still chasing a car
- **WHEN** the player drives faster than 8 km/h within the chase range of an officer on foot
- **THEN** the officer keeps running after the player instead of returning to their car

### Requirement: Officers Return Through The Door
An officer returning to their car SHALL open its door, get in and close it before the car drives off; an officer SHALL be removed without boarding only while no player can see them and they are farther than a configured distance.

#### Scenario: Back in the car
- **WHEN** the player drives out of chase range and an officer reaches their car's door
- **THEN** the officer opens the door, gets in, closes it, and the car drives on

#### Scenario: No blinking
- **WHEN** an officer's way to their door is blocked while the player can see them
- **THEN** the officer stays on foot (going around or waiting) and is not removed

### Requirement: Police Driving Follows The Tone
A police car closing on a player on foot SHALL, in `clean` and `gritty`, slow with distance and stop short of the player, beside them rather than on them, and let its officers out; in `dystopia` it SHALL keep driving at the player. A police car chasing a player who is driving SHALL ram and box them in in every tone.

#### Scenario: Gritty stop short
- **WHEN** a police car closes on a player on foot in `gritty`
- **THEN** it slows and stops several metres from the player, beside them, and an officer gets out

#### Scenario: Dystopia runs you down
- **WHEN** a police car closes on a player on foot in `dystopia`
- **THEN** it drives at the player without slowing to stop short

#### Scenario: Boxing in a driver
- **WHEN** a police car closes on a player who is driving, in any tone
- **THEN** it drives at the player's car to ram and box it in
