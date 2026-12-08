## MODIFIED Requirements

### Requirement: Underpasses
A covered pedestrian way that joins open ways SHALL be built as a passage the player can walk through: a floor with clearance under whatever covers it, walls, a ceiling, portals, and approach ramps on the joined ways, with the terrain cut to match. A covered way with nothing modelled above it SHALL be drawn as an ordinary path. The roof and headwalls SHALL leave a vertical gap below road and walk surfaces across the entire roof footprint. Lower the floor and grade the approaches to preserve headroom where possible. Covering pavement takes priority when the constraints conflict.

#### Scenario: Path under a road
- **WHEN** a covered footway passes under a road 10 m wide and joins sidewalks at both ends
- **THEN** the player walks down a ramp, through a passage at least 3.4 m below the road surface, and up the other side without falling through or hitting the terrain

#### Scenario: Path under a bridge
- **WHEN** a covered path runs on the carved ground under a bridge deck
- **THEN** it is drawn as a plain path at ground level and nothing is dug

#### Scenario: Pavement over the edge of a roof
- **WHEN** sloping pavement crosses only the overhang of a passage roof
- **THEN** the roof and portal faces stay below the lowest overlapping pavement with a gap and leave the driving or walking surface clear

#### Scenario: Short passage approach
- **WHEN** a lowered passage connects to an existing walk
- **THEN** the approach meets the walk at its height and uses steps if the available run cannot fit a ramp of at most 25% grade
