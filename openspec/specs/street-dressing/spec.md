# street-dressing Specification

## Purpose
What sits along the roads between the kerbs and the buildings: sidewalks with slab joints, crossings, kerbs, building facades facing the street, and the props that make a block read as a street.
## Requirements
### Requirement: Sidewalks From Footways
The game SHALL build sidewalk ribbons for pedestrian ways in the map pack, with a curb step above the road surface, chunked like roads and exported with the GLB chunks, the terrain SHALL be flattened under them at pack build, and the ribbons SHALL show slab joints at a configured spacing with a concrete surface detail in both presets.

#### Scenario: Downtown block
- **WHEN** the Ottawa pack is loaded on Bank Street downtown
- **THEN** concrete sidewalk ribbons run along both sides of the street between the road and the buildings

#### Scenario: Width
- **WHEN** a footway has `width=3`
- **THEN** its sidewalk ribbon is 3 m wide, otherwise the per-class default width applies

#### Scenario: Slab joints
- **WHEN** the player walks 15 m along a downtown sidewalk
- **THEN** ten transverse joint lines pass underfoot at the configured slab length

### Requirement: Procedural Facades
Building walls SHALL show windows per storey through a shader using metre-based UVs and the importer's storey height, with at least four treatments chosen by building type and height and varied per building.

#### Scenario: Office tower
- **WHEN** a building of type office taller than 20 m is rendered
- **THEN** its walls show a regular glass grid aligned to storeys

#### Scenario: House
- **WHEN** a building of type house is rendered
- **THEN** its walls show punched windows on a brick-like base, and two adjacent houses differ in tone

#### Scenario: Both presets
- **WHEN** the facade shader runs on the deck preset
- **THEN** it uses no textures and no screen-space effects

### Requirement: Zebra Crossings
Pedestrian crossings in the map pack SHALL be drawn as white zebra stripes across the road, aligned with the crossing and clipped to the curbs, with a stop line on signalised approaches, in both presets.

#### Scenario: Crossing at a signalised junction
- **WHEN** the player approaches a crossing at a junction with traffic signals
- **THEN** the road shows zebra stripes across the crossing and a stop line before them

#### Scenario: Mid-block crossing
- **WHEN** a crossing way joins two sidewalks away from any junction
- **THEN** the road between the curbs shows zebra stripes along the crossing's direction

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

### Requirement: Pedestrian Clearance Over Drivable Pavement
At-grade pedestrian ribbons SHALL project no more than 0.03 m above built road and junction surfaces within the drivable footprint.

#### Scenario: A sloping junction crosses a pedestrian ribbon
- **WHEN** the game builds the road, junction, and pedestrian meshes
- **THEN** the pedestrian surface leaves at most a 0.03 m lip on the pavement and retains its imported profile outside the overlap

#### Scenario: Separated levels overlap in plan
- **WHEN** a pedestrian surface crosses pavement with full vehicle clearance between them
- **THEN** the game preserves both levels

### Requirement: Path contacts at sidewalks
An at-grade path that the importer grades to a shared sidewalk contact SHALL retain the sidewalk's height at that contact. Fixed road-following vertices SHALL retain their heights. The importer SHALL use the existing steps kind when the available run cannot meet the walking grade.

#### Scenario: Sidewalk contact and fixed road neighbour
- **WHEN** a terrain-following path descends to a sidewalk contact and the available run to a fixed road-following neighbour is too short for the walking grade
- **THEN** the path uses steps and retains both contact heights

