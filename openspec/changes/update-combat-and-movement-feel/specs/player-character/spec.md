## MODIFIED Requirements

### Requirement: On-Foot Movement
The game SHALL provide a player character that walks, runs, and jumps on road and terrain meshes using a gamepad alone, with camera-relative movement. Stick magnitude SHALL control target speed. The character SHALL use configurable acceleration, braking and reversal, maintain ground contact on walkable slopes and stairs, and respect configured step limits and headroom.

#### Scenario: Walk up a shoulder

- **WHEN** the player pushes the left stick toward a 20 degree slope
- **THEN** the character walks up it without sliding back

#### Scenario: Run

- **WHEN** a healthy player on level ground holds sprint with full stick input
- **THEN** the character accelerates to the run speed from the config resource

#### Scenario: Feather the stick and reverse

- **WHEN** the player uses partial stick movement, releases it and then reverses from a run
- **THEN** partial input gives a slower pace, release settles to a stop without drift, and reversal brakes the opposing movement before building speed the other way

#### Scenario: Use stairs and reject a blocked step

- **WHEN** the player ascends and descends ordinary stairs and then approaches a step above the height limit or with obstructed headroom
- **THEN** they keep a grounded gait on the stairs and the capsule rejects the blocked step

### Requirement: Third-Person Camera
The on-foot camera SHALL orbit with the right stick and SHALL NOT clip through terrain or roads. Follow smoothing SHALL damp translation over step and landing height changes while orbit input remains immediate. The spring arm SHALL shorten immediately at an obstruction and ease outward when clear. Camera follow state SHALL reset on placement and vehicle transitions.

#### Scenario: Camera against a wall

- **WHEN** terrain is closer behind the character than the camera distance
- **THEN** the camera moves in front of the terrain without clipping and eases back out once the path is clear

#### Scenario: Look across a curb

- **WHEN** the player crosses a curb while moving the right stick
- **THEN** the camera damps the vertical step while following the input immediately

### Requirement: Character Profile
The player character's look SHALL be described by a profile (skin, hair style and colour, beard, glasses, top, jacket, trousers, shoes, hat, height, build) that is random on first start so nothing blocks play. The body built from it SHALL have a face, jointed limbs and a walk cycle driven by movement, and SHALL be worn by the on-foot player, by that player's replica on other peers, and in pre-posed variants by pedestrians. On-foot player presentation SHALL include distinct procedural step-off, braking, pivot, lean, sprint and landing poses, and SHALL support the existing aim, swing and kick pose channels. Remote players SHALL show the corresponding visible gait.

#### Scenario: First start

- **WHEN** the game starts with no saved characters
- **THEN** the player spawns wearing a random profile, and that profile is saved as the last created character

#### Scenario: Walking

- **WHEN** the player moves on foot
- **THEN** the body's legs and arms swing in step with the distance covered and rest when the player stops

#### Scenario: Turn, sprint and land

- **WHEN** the player pivots from rest, sprints through a turn and lands from a jump
- **THEN** the body shows a planted pivot step, sustained sprint posture with inward lean, and a distinct landing pose that blends back into movement

#### Scenario: Co-op

- **WHEN** a guest with a saved character joins a host
- **THEN** the host sees the guest's body built from the guest's profile, with walking and sprinting distinguishable on the replica

## ADDED Requirements

### Requirement: Low Health On Foot
The game SHALL show the local on-foot player a tone-appropriate edge vignette and heavier breathing below the configured low-health threshold where lethal mechanics are enabled. The player's walk and sprint target speeds SHALL be reduced by a configured factor in that state. The state SHALL clear on recovery or respawn and its presentation SHALL be suspended while driving.

#### Scenario: Wounded escape

- **WHEN** a gritty or dystopia player falls below 30% health and sprints on foot with the default tuning
- **THEN** the edge of the screen and breathing indicate the injury, and the sprint target becomes 85% of its normal value

#### Scenario: Clean remains non-lethal

- **WHEN** the clean player is repeatedly hit by paint or caught by a net
- **THEN** the player receives the non-lethal feedback and the injury vignette, breathing and speed reduction stay off

#### Scenario: Return to full health

- **WHEN** the injured player respawns
- **THEN** the injury cues clear and full movement speed is available
