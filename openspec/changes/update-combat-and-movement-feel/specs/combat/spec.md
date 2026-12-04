## ADDED Requirements

### Requirement: Readable Held-Gun Aim
While aiming, the local player's visible gun SHALL converge on the unspread aim ray's contact or its far endpoint. The arm SHALL cover the camera pitch range and the body's transient yaw lag within configured pose limits. The body SHALL follow the camera while aiming, including when moving, and the head SHALL follow with a modest turn. The lowered pose, swing, recoil, unarmed moves and existing shot and reticle calculations SHALL remain available. The pose SHALL work in both graphics presets.

#### Scenario: Track the reticle with a held gun

- **WHEN** the local player aims up, down or across the body's facing with a gun equipped
- **THEN** the arm and visible barrel track the reticle target within the pose limits as the body turns, with shot recoil layered over that pose

#### Scenario: Fire during a pose change

- **WHEN** the local player fires during directional aim or recoil
- **THEN** the shot ray, projectile launch and reticle retain their existing gameplay calculations

### Requirement: Readable Incoming Hits
An accepted hit on the on-foot player SHALL produce a reaction pose scaled by severity and incoming direction, a bounded camera kick, a directional HUD cue, a victim impact sound, and a body mark when the impact variant defines one. The HUD cue SHALL be readable on a 7-inch display at 1280×800 by placement and outline alone. Camera feedback SHALL preserve the logical aim direction and movement input. Hits SHALL retain their existing damage and respawn outcomes.

#### Scenario: A hit from behind on Deck

- **WHEN** a surviving player takes a hit from behind while sprinting or aiming, with audio muted
- **THEN** the HUD indicates a rear hit, the body reacts away from it, and the player retains movement and aim control

#### Scenario: Repeated hits and respawn

- **WHEN** several hits land close together and the last one wastes the player
- **THEN** each accepted hit applies its effect on health once, the camera kick stays within its configured limit, and the respawn uses the existing flow and clears the previous body's reaction and marks

#### Scenario: Clean net

- **WHEN** a clean-mode police net lands on the player
- **THEN** the player shows a stylized snag with temporary restraint and receives no lethal damage or blood effect

### Requirement: Readable and Escapable Police Net
A clean-mode officer's net SHALL open visibly in flight from the held weapon muzzle. On arrival it SHALL hold the local on-foot player in a visible wrap and show the remaining time and the Jump binding in the HUD. The base hold SHALL outlast the netted arrest threshold. Each Jump press SHALL subtract configured time, so the player can break the net before that threshold, and movement SHALL resume on the tick the net ends. The game SHALL reject duplicate nets during the hold and configured immunity period. Police proximity SHALL still be able to complete an arrest during restraint.

#### Scenario: Taking a net on the Deck
- **WHEN** an eligible on-foot player is targeted by a police net
- **THEN** a weighted mesh opens in flight and, on arrival, the wrap follows the player while the prompt and time bar stay visible
- **AND** the play log records one `player_netted` event with `net_s`, `refreshed: false`, the number of on-foot officers in twice the arrest radius, the number on an active cover timer, and the nearest on-foot officer's distance rounded to 0.1 m or -1 when absent

#### Scenario: Officers approach a netted player
- **WHEN** the player is netted and an officer on foot is outside their pursuit stop distance
- **THEN** the officer continues closing in and can complete the arrest while the hold lasts
- **AND** an officer who was hit still staggers and takes cover as usual

#### Scenario: Struggling or waiting
- **WHEN** the player taps Jump until the net breaks or waits for the time to run out
- **THEN** the wrap and HUD clear and movement is restored on the same physics tick
- **AND** the play log records `held_s` and `taps` on either `net_escaped` or `net_expired`
- **AND** further nets during the hold or immunity produce no impact or restraint events

#### Scenario: A tap leaves less than one physics tick
- **WHEN** a Jump press shortens the remaining hold to less than one physics tick
- **THEN** the net breaks that tick and the play log records `net_escaped`

#### Scenario: The player is netted during an arrest countdown
- **WHEN** an arrest finishes and the player was held by a net at any point in the continuous countdown
- **THEN** the game logs `busted` with `netted: true` and removes the wrap and HUD on respawn
- **AND** wasted also clears the wrap and HUD

### Requirement: Character Impact Variants
The game SHALL select a presentation from tagged data using the active tone and impact kind. Clean SHALL use paint stains and a comic recoil for paint, with dry dust for shoves or nets. Gritty SHALL use small blood puffs and stains for eligible lethal bullets and blades where gore is allowed, with directional flinches or staggers. Dystopia SHALL use sparks, brief pale smoke and scorch marks for energy impacts, with a braced stagger. A missing or disallowed variant SHALL fall back to a dry impact and plain flinch. Clean SHALL exclude blood, gore and scorch in every preset, including during a tone change.

#### Scenario: The same target across tones

- **WHEN** a target takes a paint hit in clean, a heavy bullet hit in gritty, and an energy hit in dystopia in three sessions
- **THEN** the clean target reacts with paint and a comic recoil, the gritty target staggers with a small blood mark, and the dystopia target jolts with sparks, pale smoke and a scorch mark

#### Scenario: Tone switches with visible marks

- **WHEN** a session switches to clean while a previously allowed blood or scorch mark or burst is visible or queued
- **THEN** the existing mark or burst is cleared on the switch and the queued hit cannot recreate it

### Requirement: Readable Outgoing Hits
Accepted hits on officers, gang members and pedestrians SHALL show a severity-scaled reaction and eligible contact effects, including a body mark attached to the moving target and a mark on a nearby unobstructed surface behind the target when the variant calls for it. A knock-down SHALL show a short stagger into the existing fall while committing the gameplay outcome on the original hit tick. The shooter SHALL get a brief reticle confirmation and distinct sound on an accepted person hit. Confirmation SHALL follow current hit authority for shared targets.

#### Scenario: A finishing hit by a wall

- **WHEN** an accepted finishing hit takes an officer down in gritty with an eligible wall immediately behind them
- **THEN** the officer reacts before the fall, the body and wall show the eligible marks, the shooter receives one confirmation, and the existing wanted and backup outcomes take effect

#### Scenario: Clean tag-out

- **WHEN** a clean-mode shooter tags an officer or gang member enough times to take them out of the fight
- **THEN** the target shows paint and the existing tag-out pose, and stays clear of knock-down and blood effects

#### Scenario: Miss, blocked splat or rejected hit

- **WHEN** the shooter misses, hits a target already out of the fight, or hits a person with a second actor between the contact and the wall
- **THEN** misses and rejected hits produce no person-hit confirmation, and the character impact probe stops at the intervening actor without marking the wall or applying gameplay damage

### Requirement: Pooled Character Impact Effects
Character-hit paint splat, blood, sparks, smoke and dust SHALL reuse bounded pools with preset-specific limits. At 1280×800, the Deck preset SHALL cap character-hit feedback at 96 simultaneously active GPU particles and 20 added draw calls, including marks and HUD feedback. High SHALL cap character-hit particles at 192 and use bounded marks and emitter pools. Both presets SHALL preserve local victim and shooter cues under saturation and retire expired or invalid marks.

#### Scenario: Busy firefight

- **WHEN** the repeatable Deck firefight saturates the pools
- **THEN** the pools stay within their configured caps, local cues still appear, and the Deck benchmark records peak active particles and draw calls and verifies the frame-time floor

### Requirement: Co-op Impact Presentation
Each player peer SHALL own its own player feedback and movement, and observers SHALL render nearby public player reactions using the session tone. The host SHALL own shared gang and pedestrian outcomes and replicate their nearby reactions, eligible marks and accepted impacts. A guest hit reported through the gang path SHALL produce shooter confirmation only after host acceptance. Camera kick, incoming HUD cues and low-health cues SHALL be local to the affected player. Replicas SHALL discard duplicate or expired cues and release presentation state when an actor leaves or the session ends. Police pursuits SHALL continue to resolve on the peer running the pursuit.

#### Scenario: A guest hits a gang member

- **WHEN** the host accepts a guest's hit on a shared gang member
- **THEN** nearby peers see the reaction and eligible effects in the host's tone, the guest gets one confirmation, and observation plays no local victim HUD or kick

#### Scenario: Watching another player take a hit

- **WHEN** a nearby peer takes a hit in their police pursuit
- **THEN** the guest sees the player's movement and body reaction without inheriting their camera, health or HUD cues

### Requirement: Combat Feedback Evidence
The play log SHALL record accepted player and person hits and low-health transitions with the active tone and relevant source, direction, severity or outcome. Feedback replay SHALL NOT duplicate an accepted hit in the log.

#### Scenario: Checking the Deck trial

- **WHEN** the maintainer takes hits in all three tones and reaches low health in the lethal tones
- **THEN** the play log exposes the exercise cases through the existing Deck evidence tooling
