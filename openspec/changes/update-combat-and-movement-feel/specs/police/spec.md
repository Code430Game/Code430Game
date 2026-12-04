## ADDED Requirements

### Requirement: Visible Arrest Reach
The local pursuit SHALL show a blended two-arm reach and a slight forward lean on eligible officers during the arrest countdown in both graphics presets. Proximity, outcomes and HUD SHALL follow the existing rules.

#### Scenario: Officers reach during an arrest
Maintainer, 2026-12-04: officers looked frozen while netted; the arrest had no visible action. Reach pose added; no arrest bar wanted.

- **WHEN** the existing countdown runs for a still or netted player and an officer on foot is within arrest range
- **THEN** eligible officers reach toward the player's upper body and holster a held net gun during the pose
- **AND** a staggered officer, an officer in cover or an airborne officer does not play the reach
- **AND** an officer arresting a stopped driver reaches toward the driver's door when the vehicle provides a door point

#### Scenario: A nearby officer arrests an untapped netted player
- **WHEN** the player is netted and an on-foot officer remains within `busted_m`
- **THEN** the arrest completes once the countdown reaches `busted_netted_s`, which defaults to 1.0 second and is shorter than the 1.6-second net hold

#### Scenario: The player is free of the net
- **WHEN** an unnetted player stands still within arrest range or a stopped driver meets the existing proximity rules
- **THEN** the arrest completes at `busted_s`, which defaults to 1.5 seconds in every tone
- **AND** if the net breaks before an arrest, the same elapsed countdown uses the 1.5-second threshold while the player stays still and resets if the player moves away or starts moving

#### Scenario: The countdown ends
- **WHEN** the countdown resets, officers start blending out of the reach on that tick
- **THEN** a completed `busted` event records `reach_s`, the time at least one officer spent reaching during the countdown
- **AND** a countdown that resets after at least 0.5 seconds without an arrest records `arrest_escaped` with `reach_s` and whether the player was netted during the countdown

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
