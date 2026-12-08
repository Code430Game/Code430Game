## ADDED Requirements

### Requirement: Pedestrian Clearance Over Drivable Pavement
At-grade pedestrian ribbons SHALL project no more than 0.03 m above built road and junction surfaces within the drivable footprint.

#### Scenario: A sloping junction crosses a pedestrian ribbon
- **WHEN** the game builds the road, junction, and pedestrian meshes
- **THEN** the pedestrian surface leaves at most a 0.03 m lip on the pavement and retains its imported profile outside the overlap

#### Scenario: Separated levels overlap in plan
- **WHEN** a pedestrian surface crosses pavement with full vehicle clearance between them
- **THEN** the game preserves both levels
