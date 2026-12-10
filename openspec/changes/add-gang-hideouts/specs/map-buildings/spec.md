## ADDED Requirements
### Requirement: Building Entrances
Every building in a map pack SHALL carry its main entrance: a point on its footprint edge facing the nearest street, with an outward direction, which the game reads for doors and for people coming and going.

#### Scenario: Entrance faces the street
- **WHEN** a building's footprint has one edge along a road and the others against neighbours
- **THEN** its entrance lies on the road-side edge and points toward the road

#### Scenario: Placements without drawn doors
- **WHEN** a building is neither a For Lease front nor a hideout
- **THEN** its entrance is in the pack data and no door is drawn there yet
