## ADDED Requirements

### Requirement: Building Clearance Over Elevated Roads

When generating buildings in a district or a stitched map, the game SHALL leave the full mapped bridge or elevated road ribbon clear of building render and collision geometry from the road surface through 2.5 m above it. The game SHALL preserve the building beside the crossing and allow geometry at vertically separated levels. Ground-level road overlaps SHALL preserve the building geometry.

#### Scenario: Raised road crossing a low building

- **WHEN** a bridge deck passes through a low solid building footprint
- **THEN** its travelled surface is clear across all lanes and the building remains around and below the crossing

#### Scenario: Driveway or parking aisle overlaps a house

- **WHEN** a ground-level road ribbon overlaps a house footprint
- **THEN** the house retains its facade, roof and collision

#### Scenario: Vertically separated canopy

- **WHEN** a canopy slab already clears the road envelope
- **THEN** the slab remains over the roadway and any intersecting supports give way to the envelope

#### Scenario: Road clearance beside a garage entrance

- **WHEN** a road cut adds a building face beside an existing garage opening
- **THEN** the face also respects the garage opening so vehicles can still pass through it
