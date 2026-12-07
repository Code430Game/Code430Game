## ADDED Requirements

### Requirement: Dodging Vehicles
A walking pedestrian SHALL dodge a moving player vehicle that will pass within a configured distance of them within a look-ahead time that varies per walker: they move sideways, away from the vehicle's line of travel, at a run, leaving their path if need be, then turn to look at the vehicle briefly and walk back to their path. A vehicle moving faster than the walker can react to SHALL still be able to hit them.

#### Scenario: Car heading for a walker
- **WHEN** the player drives at 30 km/h straight at a walker on a sidewalk
- **THEN** the walker moves out of the car's line before it arrives and the car passes without hitting them

#### Scenario: Car passing by
- **WHEN** the player drives along the road past walkers on the sidewalk
- **THEN** the walkers keep walking

#### Scenario: Too fast to dodge
- **WHEN** the player drives at 100 km/h at a walker who first sees the car inside their look-ahead
- **THEN** the walker can be hit
