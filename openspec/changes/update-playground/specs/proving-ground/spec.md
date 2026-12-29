## ADDED Requirements
### Requirement: Area Types
The proving ground SHALL show each kind of area on one small map: a dense downtown at the top left, downtown residential at the top right, and suburbs at the bottom, each with its own block size, building types and share of built street frontage held by tests.

#### Scenario: Downtown is dense
- **WHEN** the area test runs against the committed pack
<<<<<<< HEAD
- **THEN** a typical downtown block is at most 90 m on its short side, only the blocks holding a service, a garage or a green are bigger, and the built-frontage target is met
=======
- **THEN** downtown blocks are at most 90 m on a side and meet the built-frontage target
>>>>>>> origin/main

#### Scenario: A short drive between areas
- **WHEN** the player drives the lap once
- **THEN** they pass through or beside downtown, downtown residential and the suburbs

### Requirement: Roads Stay Inside
Every road in the proving ground SHALL lead back into the network: none SHALL leave the map or stop at its edge, a street SHALL end only in a turning circle or a parking area, and every road SHALL be reachable from every other in legal directions.

#### Scenario: Traffic at the outer roads
- **WHEN** a traffic car follows any outer road to its end
- **THEN** it comes back into the network without a U-turn on the road or being removed at an edge

#### Scenario: No traps
- **WHEN** the road graph is walked from any junction in legal directions
- **THEN** every other junction is reached, parking areas aside

### Requirement: Interchanges Both Ways
Every highway interchange in the proving ground SHALL have ramps on and off for both carriageways, and the map SHALL include a trumpet, a cloverleaf and a diamond, while the lap stays one closed loop that crosses over itself, bridges the river and passes through the downtown roundabout at street level.

#### Scenario: Leaving and joining
- **WHEN** the lane graph is walked from either carriageway
- **THEN** each interchange can be left to its cross road and joined again from it

#### Scenario: The lap still counts
- **WHEN** the player drives the full loop past every interchange
- **THEN** the lap timer records the lap as before

### Requirement: One-Way Ring
The streets round Cross Park SHALL form a one-way ring running counterclockwise with two lanes on every side, which side streets enter and leave without their paths crossing.

#### Scenario: Entering and leaving
- **WHEN** one car enters the ring from a side street while another leaves by the same street
- **THEN** their lane paths do not cross

### Requirement: Rail Corridor
The proving ground SHALL keep a strip clear for a two-track railway that closes on itself, along the southern suburbs and over the river to a downtown station, with two suburban station sites, one street crossing at grade and one road bridging over it.

#### Scenario: Nothing in the way
- **WHEN** the corridor test runs against the committed pack
- **THEN** no building, yard, tree or parked-car bay lies inside the strip

### Requirement: Tests On The Playground
Tests of behaviour that is the same on any map SHALL run on the proving ground or a smaller fixture in every CI run, and tests of the real maps' data SHALL be marked and SHALL run when packs, the importer or world generation change, every night on main, and before every release.

#### Scenario: A menu change
- **WHEN** a pull request touches only the pause menu
- **THEN** CI runs without the tests marked as needing a real map

#### Scenario: A new map version
- **WHEN** a pull request changes the pack lock
- **THEN** CI runs the real-map tests as well

## MODIFIED Requirements
### Requirement: One Of Everything
The proving ground SHALL contain at least one instance of every map feature the Ottawa pack exercises: signals and stop signs, a one-way pair, a bus lane with stops and a bus loop, sidewalks and crossings, an underpass, a road bridge and a footbridge, highway ramps with gores and shoulders, a turning circle, a surface lot with aisles, kerb parking, a multi-storey garage with an underground entrance, a garage of every other kind the game builds, a road tunnel, a pedestrian underpass, signals on wide, one-way, skewed and narrowing approaches, driveways and houses, shopfronts, a police station with a helipad, a hospital with an ambulance bay, a fire station, a park with trees and a tree row, water, and a rail corridor with station sites; and it SHALL be dressed as a town, with buildings on every block of every grid (houses, semis and terraces in the residential grid; shopfronts, apartment blocks and a few towers in the main city; offices and a warehouse row in the city) and tree rows along every avenue and the bank road, none of it placed on a road, a bank, the greenbelt, the park or the turf block.

#### Scenario: Feature checklist
- **WHEN** the feature checklist test runs against the committed pack
- **THEN** every listed feature is found in the pack's outputs

#### Scenario: Emergency services in one place
- **WHEN** a change needs a helipad, a hospital and a fire station within a short drive
- **THEN** the proving ground has all three within 600 m of the spawn

#### Scenario: Every block built on
- **WHEN** the dressing counts run against the committed pack
- **THEN** each grid meets its minimum building and tree-row counts and no footprint overlaps a road ribbon, a bank, the greenbelt, the park or the turf

#### Scenario: Deck budget
- **WHEN** the loop benchmark runs on the Deck with the dressed pack
- **THEN** render time stays within the budget and the per-chunk vegetation caps are respected
