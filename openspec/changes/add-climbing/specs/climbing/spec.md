## ADDED Requirements
### Requirement: Jump And Climb
A player on foot SHALL climb over or onto an obstacle by jumping and holding the stick towards it while in the air. The obstacle's top SHALL be within the configured reach, and there SHALL be room for the player where the climb ends. Every player in a co-op session SHALL see the climb.

#### Scenario: Over a yard fence
- **WHEN** the player jumps and holds the stick towards a 1.6 m fence
- **THEN** the player climbs over and lands in the next yard

#### Scenario: Onto a parked car
- **WHEN** the player jumps and holds the stick towards a parked car
- **THEN** the player climbs up and stands on it

#### Scenario: Onto a low building
- **WHEN** the player jumps and holds the stick towards a shed or garage whose roof is within reach
- **THEN** the player climbs up and stands on the roof

#### Scenario: A roof reached in steps
- **WHEN** a roof is out of reach from the ground but within reach from a car parked beside it
- **THEN** the player can climb the car and then the roof

#### Scenario: Only a jump
- **WHEN** the player jumps beside a fence without holding the stick towards it
- **THEN** the player lands where they were

#### Scenario: Too tall or no room
- **WHEN** the top is out of reach, or there is no room for the player where the climb would end
- **THEN** nothing happens beyond the normal jump

### Requirement: Climbing Vehicles
A player SHALL be able to climb onto a vehicle that is parked or nearly stopped, and SHALL slide off if it drives away.

#### Scenario: The car drives off
- **WHEN** the player stands on a car and its driver pulls away
- **THEN** the player slides off and is not carried along

### Requirement: Officers Climb Fences
An officer chasing on foot SHALL climb a fence or low wall that stands between them and the player.

#### Scenario: Through the back yards
- **WHEN** the player escapes over a fence with an officer close behind
- **THEN** the officer climbs it too, after a short delay
