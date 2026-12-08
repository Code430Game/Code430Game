## MODIFIED Requirements
### Requirement: Parked Cars
Stalls SHALL be filled with parked cars from the vehicle catalogue at a seeded occupancy that varies by lot type and hour, identical on every peer, drawn per chunk with LODs under a per-preset cap, with physics bodies only for the few nearest a player. Parked cars SHALL be locked, and the player SHALL be able to take one by breaking in or picking its lock (add-player-skills) rather than by an interact press alone.

#### Scenario: Deterministic fill
- **WHEN** two peers load the same pack at the same hour
- **THEN** every lot shows the same cars in the same stalls

#### Scenario: Take a parked car
- **WHEN** the player breaks into or picks the lock of a parked car and gets in
- **THEN** the player drives away in it and the stall stays empty for the session

#### Scenario: Deck cap
- **WHEN** a chunk holds more parked cars than the preset cap
- **THEN** the farthest stalls from any player stay empty and frame time stays within budget
