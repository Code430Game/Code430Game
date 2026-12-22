## ADDED Requirements
### Requirement: Rotated Map Grid
A region MAY turn its local grid by `grid_rotation_deg` about its pinned origin. The importer SHALL
project every layer into the turned frame, record the rotation in the pack manifest, and produce
byte-identical output when the rotation is 0. The game SHALL show compass north correctly on a
turned map.

#### Scenario: A turned district
- **WHEN** a region with a pinned origin and `grid_rotation_deg` -45 is imported
- **THEN** its border chunks, roads, buildings and terrain share the turned frame
- **AND** `pack.json` records `map.grid_rotation_deg` -45

#### Scenario: No rotation
- **WHEN** a region has no rotation
- **THEN** the pack is byte-identical to an import before this change

#### Scenario: North on a turned map
- **WHEN** a turned map is shown on the full map or minimap
- **THEN** the north arrow points to geographic north
