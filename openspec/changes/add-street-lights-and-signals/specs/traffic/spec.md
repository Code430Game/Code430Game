## MODIFIED Requirements
### Requirement: Signal Heads
Each signalised approach SHALL show its signal on the far side of the junction, facing the drivers coming in. An approach with two or more incoming lanes, or on a secondary or larger road, SHALL have a mast arm over the road with one head over each incoming lane; a smaller approach SHALL have a head on a post. Each head SHALL have separate red, amber and green lenses, and only the lens of the approach's current light SHALL be lit.

#### Scenario: Visible state
- **WHEN** an approach's phase is green
- **THEN** the green lens of each of its heads is lit and the red and amber lenses are dark, and the crossing approaches' heads show red

#### Scenario: Wide approach
- **WHEN** a driver waits at a red light on an approach with three incoming lanes
- **THEN** a mast arm over the road on the far side of the junction carries three heads, one over each lane, facing them

#### Scenario: Small approach
- **WHEN** an approach has one incoming lane on a residential road
- **THEN** its head stands on a post on the far right corner of the junction

## ADDED Requirements
### Requirement: Pedestrian Signals
Each marked crossing at a signalised junction SHALL have a walk signal at both corners, facing across the crossing: a walking figure while the parallel traffic phase is green, a flashing hand during its amber, and a steady hand otherwise.

#### Scenario: Parallel green
- **WHEN** the traffic phase running alongside a crossing turns green
- **THEN** the crossing's walk signals show the walking figure, and the signals at the crossings over the green road show a steady hand
