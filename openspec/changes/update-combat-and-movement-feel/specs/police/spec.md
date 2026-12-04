## ADDED Requirements

### Requirement: Grounded Foot Pursuit
Officers and gang members SHALL follow the static world surface under their own feet with staggered, cached height probes. They SHALL retain their height when there is no surface hit. Vehicles and characters SHALL never supply a ground or landing height.

#### Scenario: A target jumps or is on a different level
- **WHEN** an officer or gang member pursues a target on foot or in a vehicle, including a helicopter
- **THEN** the pursuer follows its own surface independently of the target's height

#### Scenario: An officer reaches a low step
- **WHEN** an officer chasing the player on foot finds a step ahead within the configured jump range and the jump is ready
- **THEN** the officer takes off, follows a gravity arc and lands on the step
- **AND** the jump has a per-officer cooldown
