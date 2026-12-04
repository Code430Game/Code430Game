## ADDED Requirements

### Requirement: Grounded Foot Pursuit
Officers and gang members SHALL follow the static world surface under their own feet with staggered, cached height probes. They SHALL retain their height when there is no surface hit. Vehicles and characters SHALL never supply a ground or landing height.

#### Scenario: A target jumps or is on a different level
- **WHEN** an officer or gang member pursues a target on foot or in a vehicle, including a helicopter
- **THEN** the pursuer follows its own surface independently of the target's height

#### Scenario: An officer reaches a low step
- **WHEN** an officer chasing the player on foot finds a riser ahead within the configured jump range, the jump is ready, and the arc has room for the officer's body
- **THEN** the officer takes off, follows a gravity arc and lands on the step
- **AND** the jump has a per-officer cooldown

#### Scenario: The jump path has low headroom
- **WHEN** an officer finds a riser but the body would hit overhead geometry during the jump
- **THEN** the officer stays on the ground

#### Scenario: A walkable ramp levels out
- **WHEN** the look-ahead probe finds a flat top reached by a walkable ramp
- **THEN** the officer walks up the ramp without jumping
