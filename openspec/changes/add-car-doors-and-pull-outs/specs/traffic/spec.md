## MODIFIED Requirements
### Requirement: Taking A Traffic Car
A player SHALL be able to take a traffic car by pulling its driver out at the driver's door when no player vehicle is nearer; the traffic car becomes a drivable vehicle in its colour, its driver becomes a pedestrian beside it, and the player is placed in it.

#### Scenario: Take a car
- **WHEN** the player on foot presses interact at the driver's door of a stopped or slow traffic car
- **THEN** a drivable car replaces the traffic car at its position and colour, the traffic agent is removed, its driver is pulled out as a pedestrian, and the player gets in and is driving it

## ADDED Requirements
### Requirement: Visible Drivers
Traffic, police and gang cars within the walkers' range of a player SHALL show their driver seated at the wheel.

#### Scenario: Someone at the wheel
- **WHEN** a traffic car drives past a player on foot
- **THEN** a driver is visible seated in it

### Requirement: Passengers
Some traffic cars SHALL carry a front-seat passenger, drawn seated within the walkers' range of a player, and taking such a car SHALL also put its passenger out, through the passenger door, to react as the tone allows.

#### Scenario: Taking a car with a passenger
- **WHEN** the player takes a traffic car that has a passenger
- **THEN** the driver is pulled out at the driver's door, and the passenger gets out at the passenger door and reacts as the tone allows (flees in gritty)
