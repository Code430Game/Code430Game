## ADDED Requirements
### Requirement: Climbing Fences
A player on foot SHALL climb over a fence, hedge or low wall by jumping and holding the stick towards it while in the air. The top SHALL be within the configured reach, and there SHALL be room to stand on the other side. Every player in a co-op session SHALL see the climb.

#### Scenario: Over a yard fence
- **WHEN** the player jumps and holds the stick towards a 1.6 m fence
- **THEN** the player climbs over and lands in the next yard

#### Scenario: Only a jump
- **WHEN** the player jumps beside a fence without holding the stick towards it
- **THEN** the player lands where they were

#### Scenario: Too tall or no room
- **WHEN** the wall is taller than the reach, or the other side is a building
- **THEN** nothing happens beyond the normal jump

### Requirement: Officers Climb Fences
An officer chasing on foot SHALL climb a fence that stands between them and the player.

#### Scenario: Through the back yards
- **WHEN** the player escapes over a fence with an officer close behind
- **THEN** the officer climbs it too, after a short delay
