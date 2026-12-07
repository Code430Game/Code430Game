## ADDED Requirements
### Requirement: Canal Reaches And Locks
The import tool SHALL split each canal water polygon at its lock gates into reaches, each written with its own water height, with each lock chamber as its own reach, and SHALL write each lock with its gate positions and its upper and lower heights. The game SHALL draw each reach at its own height, so the water steps at the gates, and SHALL draw a chamber with a gate at each end.

#### Scenario: The Ottawa Locks
- **WHEN** the Ottawa Centretown pack is loaded and the camera looks down the flight of locks from the Plaza Bridge
- **THEN** the water steps down chamber by chamber to the Ottawa River, with gates between the steps

#### Scenario: A canal without locks
- **WHEN** a canal polygon has no lock gates
- **THEN** it is one reach at one height

### Requirement: Canal Walls And Bank Tops
Canal edges SHALL be vertical stone walls from the water's floor to the bank top, with the terrain cut back to the wall instead of sloped, and the bank top SHALL be a walkable paved strip at least 2 m wide wherever no path or road already runs along it. Walkers SHALL be able to use the bank tops.

#### Scenario: Walking the canal
- **WHEN** the player walks along the canal downtown
- **THEN** they walk on a paved top beside a vertical wall that drops to the water

### Requirement: Canal Railings
Railings SHALL stand on canal walls where OSM tags them. Where OSM has none, the pack SHALL decide from a configured line: railings on one side of it, none on the other.

#### Scenario: Downtown and past Dow's Lake
- **WHEN** the player walks the canal top downtown, then south past Dow's Lake
- **THEN** a railing runs along the wall downtown, and past Dow's Lake there is none

### Requirement: Docks And Moored Boats
Piers and moorings from OSM SHALL be drawn as docks at their reach's water height, and where the canal has few tagged, the pack MAY place dock runs along a configured side and stretch. Static boats SHALL be moored along the docks.

#### Scenario: Boats along the canal
- **WHEN** the player looks along the canal downtown
- **THEN** docks with moored boats line mainly one side
