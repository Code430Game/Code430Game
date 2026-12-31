## ADDED Requirements

### Requirement: Divided Road Ends
Where a two-way road divides into two opposing one-way carriageways at a node joining only those three roads, the importer SHALL keep the carriageways' surfaces from overlapping along their whole length, each on its own side with traffic keeping right. A carriageway wider than its side of the two-way road SHALL first narrow to that side's lanes, so the pair meets the two-way road lane for lane.

#### Scenario: A highway becomes a street
- **WHEN** a highway with two lanes each way ends at a street with one lane each way
- **THEN** each direction narrows to one lane before the end, the two directions never share ground, and their outer edges continue the street's edges

#### Scenario: Traffic at the end of a highway
- **WHEN** traffic on the outer lane reaches the narrowing
- **THEN** it merges into the remaining lane and continues onto its own side of the street
