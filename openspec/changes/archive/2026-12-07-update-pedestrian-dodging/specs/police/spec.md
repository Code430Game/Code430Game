## ADDED Requirements

### Requirement: Running Someone Down
A player vehicle striking a pedestrian SHALL be the crime `run_down`, worth one star when witnessed, and every change of the wanted level SHALL be logged with the crime that caused it.

#### Scenario: Brushing a walker
- **WHEN** the player's car knocks down a pedestrian with a walker within the witness distance and no stars
- **THEN** the wanted level rises to one star and the play log's `wanted_level` event names `run_down`
