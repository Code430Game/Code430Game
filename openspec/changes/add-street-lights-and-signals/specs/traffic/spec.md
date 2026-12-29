## MODIFIED Requirements
### Requirement: Signal Heads
Each signalised approach SHALL show its signal on the far side of the junction, facing the drivers coming in. An approach with two or more incoming lanes, or on a secondary or larger road, SHALL have a mast arm over the road with one head over each incoming lane; a smaller approach SHALL have a head on a post. Each head SHALL have separate red, amber and green lenses, and only the lens of the approach's current light SHALL be lit. The active tone SHALL pick the heads' style: round lenses under visors, or modern square heads whose lenses show LED symbols; a tone change SHALL restyle the heads without changing what they show.

#### Scenario: Visible state
- **WHEN** an approach's phase is green
- **THEN** the green lens of each of its heads is lit and the red and amber lenses are dark, and the crossing approaches' heads show red

#### Scenario: Tone style
- **WHEN** the tone changes from gritty to dystopia
- **THEN** the round heads become square LED heads with symbol lenses, each still showing its approach's light

#### Scenario: Started in any tone
- **WHEN** a game starts in a tone with either head style, or the tone changes during play
- **THEN** every head hangs in its place in that tone's style

#### Scenario: Wide approach
- **WHEN** a driver waits at a red light on an approach with three incoming lanes
- **THEN** a mast arm over the road on the far side of the junction carries three heads, one over each lane, facing them

#### Scenario: Small approach
- **WHEN** an approach has one incoming lane on a residential road
- **THEN** its head stands on a post on the far right corner of the junction

## ADDED Requirements
### Requirement: Pedestrian Signals
Each marked crossing at a signalised junction SHALL have a walk signal at both corners, facing across the crossing: a walking figure while the parallel traffic phase is green, a flashing hand during its amber, and a steady hand otherwise. A crossing whose every phase also releases traffic across it SHALL keep a steady hand.

#### Scenario: Shared pole
- **WHEN** a signal mast or another walk signal's post already stands within a few metres of a walk signal
- **THEN** the walk signal hangs on that pole instead of its own

#### Scenario: Parallel green
- **WHEN** the traffic phase running alongside a crossing turns green
- **THEN** the crossing's walk signals show the walking figure, and the signals at the crossings over the green road show a steady hand

#### Scenario: Skewed junction
- **WHEN** the only phase parallel to a crossing also gives green to a road the crossing crosses
- **THEN** the crossing's walk signals keep a steady hand
