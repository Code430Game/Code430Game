## MODIFIED Requirements
### Requirement: On-Foot Movement
The game SHALL provide a player character that walks, runs, and jumps on road and terrain meshes using a gamepad alone, with camera-relative movement; pushing the left stick past the configured run tilt, or holding sprint, SHALL run.

#### Scenario: Walk up a shoulder
- **WHEN** the player pushes the left stick toward a 20 degree slope
- **THEN** the character walks up it without sliding back

#### Scenario: Run
- **WHEN** the player holds sprint while moving
- **THEN** the character moves at the run speed from the config resource

#### Scenario: Run at full tilt
- **WHEN** the player pushes the left stick past the run tilt without holding sprint
- **THEN** the character moves at the run speed, and below the run tilt it walks

#### Scenario: Keyboard walks unless sprinting
- **WHEN** the player moves with the keyboard without holding sprint
- **THEN** the character walks
