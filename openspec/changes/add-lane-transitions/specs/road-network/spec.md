## ADDED Requirements

### Requirement: Lane Transitions
Where a road continues through an intersection with a different number of lanes, its surface, edge lines and traffic SHALL change width gradually beside the intersection, over a length that grows with the road's speed, and the road's edge SHALL NOT jump sideways. A lane used only to turn at the intersection SHALL keep its full width up to the intersection.

#### Scenario: A street loses a lane past an intersection
- **WHEN** a street with two lanes one way continues past a side street with one
- **THEN** the road narrows gradually and traffic in the ending lane merges before the lane is gone

#### Scenario: A turn lane
- **WHEN** a lane exists only to turn at the intersection
- **THEN** it runs to the intersection at full width, and the road beyond has no leftover lane

#### Scenario: A street that divides
- **WHEN** a street's extra lanes part onto another road at a shallow angle
- **THEN** they run to the intersection at full width

### Requirement: Opposite Directions Kept Apart At Intersections
The two one-way halves of a divided road SHALL NOT share ground on their approach to an intersection, however many roads meet there, except inside the intersection itself.

#### Scenario: A divided road at a four-way intersection
- **WHEN** a divided road reaches an intersection of four roads
- **THEN** each direction stays on its own side right up to the intersection

### Requirement: Road Transition Report
The tools SHALL report, for each map, how many places change lanes in one step and how many have opposite directions sharing ground, and a new export SHALL NOT raise either count without the change saying why.

#### Scenario: A new export of a real map
- **WHEN** a district of Ottawa is exported again
- **THEN** both counts are shown beside those of the previous export

### Requirement: Highway Shoulders Carry On
A highway's paved shoulder SHALL be dropped only where it would spread over another road beside it at a different height, not because of the next piece of the same road.

#### Scenario: A highway on a hill
- **WHEN** two pieces of a highway meet end to end on a grade with no road beside them
- **THEN** both keep their shoulders and the highway keeps its width
