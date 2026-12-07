## ADDED Requirements

### Requirement: Rail Import
The importer SHALL fetch railway ways and stations for the district, SHALL export them as a separate rail dataset with tracks, stations and lines, and SHALL keep rail out of the road graph.

#### Scenario: Confederation Line
- **WHEN** the Ottawa district is imported
- **THEN** `rail.v0.json` holds the light rail tracks with the Queen Street section flagged as tunnel, the stations with Lyon, Parliament and Rideau flagged underground, and one line listing the stations in order

#### Scenario: Road graph unchanged
- **WHEN** a district with rail is imported
- **THEN** the road graph contains no rail edges and the lane graph is identical to an import without the rail stage

### Requirement: Tracks And Stations
The game SHALL draw surface tracks as chunked ribbons with LODs and surface stations as platforms with canopies and name signs, SHALL lay rails flush across the road at level crossings, and SHALL draw nothing for tunnel tracks or underground stations.

#### Scenario: Surface station
- **WHEN** the player stands at Pimisi
- **THEN** a platform runs beside the track with a canopy and the station name

#### Scenario: Level crossing
- **WHEN** the player drives across a level crossing
- **THEN** the car rolls over two rails at road height with no ballast step

### Requirement: Trains On A Timetable
The host SHALL run trains along each line in both directions at the line's headway, slowing into and dwelling at stations, hidden while fully inside a tunnel, and clients SHALL mirror them from snapshots. Trains SHALL be solid to vehicles and SHALL NOT be enterable or takeable.

#### Scenario: Headway
- **WHEN** a line has a headway of 300 seconds
- **THEN** successive trains in one direction pass a platform about 300 seconds apart

#### Scenario: Dwell
- **WHEN** a train reaches a station
- **THEN** it stops beside the platform for the dwell time and then continues

#### Scenario: Cannot be entered
- **WHEN** the player presses interact next to a stopped train
- **THEN** nothing happens

#### Scenario: Deck budget
- **WHEN** two trains are within view on the Steam Deck
- **THEN** measured frame time stays within the 25 ms target

### Requirement: Rail Trenches
A track tagged `cutting=yes`, or whose ground height sits more than 2 m below the ground on both sides 10 m out, SHALL run in a trench: vertical retaining walls on both sides, a level floor at track height, and the ground outside kept at street level. Roads and paths crossing over the trench SHALL keep their bridges, and stations in a trench SHALL have their platforms at the floor.

#### Scenario: The Line 1 trench
- **WHEN** the player stands on a bridge over the Line 1 trench along Scott Street
- **THEN** the tracks run below between two walls and a passing train is below street level

#### Scenario: Crossing over a trench
- **WHEN** a road crosses a rail trench
- **THEN** the road stays on its bridge at street level and the trench floor continues under it

### Requirement: Walls Along The Line
Each side of a surface or trench track SHALL have a retaining wall wherever the ground beside the track bed stands more than 1.5 m above or below it, sampled along the line like the road retaining walls with short stretches dropped, and SHALL have a fence instead where the ground is level with the bed, so the walls start and stop along the route as the ground does.

#### Scenario: Walls come and go
- **WHEN** the line runs from a stretch below the ground beside it to a stretch level with it
- **THEN** a wall stands where the ground is higher and ends where it meets the bed, with a fence beyond

### Requirement: Open Tunnel
The rail tunnel under Queen Street SHALL be built as a tube the player can drive and walk through from portal to portal, with the tracks flush with its floor, lit walls and ceiling, and underground platforms at its stations with stairs to street entrances. Trains SHALL run through it and hit a car on the tracks. Underground, police SHALL lose sight of the player by the sight rules and the police helicopter SHALL NOT track them. Traffic SHALL NOT route through the tunnel.

#### Scenario: Driving through
- **WHEN** the player drives into the tunnel at one portal
- **THEN** they can drive the length of it and come out at the other portal

#### Scenario: Escape from a chase
- **WHEN** the player, wanted, drives into the tunnel ahead of the police
- **THEN** officers who did not see them enter lose sight of them, and the helicopter's spotlight cannot follow them underground

#### Scenario: Station to street
- **WHEN** the player on foot climbs the stairs from Parliament's platform
- **THEN** they come out at a street entrance

