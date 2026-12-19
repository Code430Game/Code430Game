## ADDED Requirements
### Requirement: Survey Runs
The project SHALL provide a survey run for a map pack that drives its roads and cycle lanes, walks its sidewalks and paths, and checks its geometry, with no traffic and no pedestrians, and SHALL write every hit with its type, position and road or path, plus a summary that merges hits within 5 m into ranked spots and a comparison with the previous run of that pack.

#### Scenario: A bike lane that damages a car
- **WHEN** the survey drives a cycle lane whose end steps up into a junction
- **THEN** the summary lists a damage spot at that junction with the street names, the damage and the step's height

#### Scenario: A small summary
- **WHEN** a survey of Centretown finishes
- **THEN** summary.md lists its spots worst first and is small enough to read in one go (a few KB)

#### Scenario: Changes since the last run
- **WHEN** a pack is surveyed again after a fix
- **THEN** diff.md lists the fixed spot as gone and any new spot as new

### Requirement: Geometry Checks
The survey SHALL report sidewalk ends that meet no other walkable surface within 0.5 m, joins between surfaces with a height step above the car's or walker's limit, cycle-lane ends that step against the junction or roadway beside them, terrain bumps along roads, lanes and sidewalks, and holes where nothing is under a road or sidewalk.

#### Scenario: Sidewalks that don't meet
- **WHEN** a sidewalk ends 1.2 m short of the crossing at a corner
- **THEN** the survey reports a sidewalk gap there with the gap's length

#### Scenario: A hole
- **WHEN** a downward ray above a road finds no ground
- **THEN** the survey reports a hole at that point, ranked first

### Requirement: Survey Spots In The Game
With Tester options on, the game SHALL load a survey summary for the current pack, list its spots in the map legend under Map problems with Go to, and mark each spot in the world and on the map, coloured by type. Players without Tester options SHALL see none of it.

#### Scenario: Warp to a problem
- **WHEN** a tester opens the map legend, picks Map problems and presses Go to on a spot
- **THEN** the player is moved there and the spot's marker is in view

#### Scenario: Hidden from players
- **WHEN** Tester options are off
- **THEN** no Map problems kind and no markers appear
