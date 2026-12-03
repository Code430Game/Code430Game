## ADDED Requirements
### Requirement: Surface pedestrian clearance
The game SHALL keep terrain at or below ground-level pedestrian slabs and close any exposed bank face at the slab edge. The game and importer SHALL use level-compatible road elevations for pedestrian ways. Ordinary pedestrian profiles SHALL have longitudinal grades of at most 25%.

#### Scenario: Surface walk below high ground
- **WHEN** a ground-level sidewalk or footway crosses a terrain triangle that rises above its slab
- **THEN** the rendered and collidable terrain SHALL clear the slab, with a solid face where higher ground meets the slab edge

#### Scenario: A buried driveway beside a sidewalk
- **WHEN** the installed pack places a surface sidewalk next to a driveway on a lower level
- **THEN** the sidewalk SHALL stay at its surface level

#### Scenario: Intentional passage
- **WHEN** a pedestrian passage is covered or follows an authored underpass or underground level
- **THEN** its passage profile SHALL be preserved and terrain grading SHALL use only the surface walks

#### Scenario: Surface parking overlaps a sidewalk
- **WHEN** terrain grading lowers the ground beneath asphalt drawn by an overlapping surface parking lot
- **THEN** the visible asphalt SHALL clear the sidewalk and retain collision support

#### Scenario: A walk joins a lower roadway
- **WHEN** a walk meets the pavement of a road on its own layer at the imported height
- **THEN** height repair SHALL keep the contact at that roadway's level and grade the approach from that contact
