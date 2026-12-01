## ADDED Requirements

### Requirement: Garage Minimap And Clean Ramp Cuts
While the player is inside a garage, the minimap SHALL show that garage's floor, and ramp cuts SHALL leave no hole in the terrain beside the ramp walls.

#### Scenario: Driving down into the NAC garage
- **WHEN** the player drives down the NAC ramp onto the garage floor
- **THEN** the minimap shows the garage's stalls and ramps instead of the street above

### Requirement: Garage Aisles Reach Every Stall
The game SHALL lay out garage stalls and columns around connected drive aisles anchored to the ramps. Stalls SHALL keep every garage's ramp and landing clear at driving height.

#### Scenario: Driving from a ramp to the parking rows
- **WHEN** a car comes off a ramp onto a garage floor
- **THEN** it can enter the aisle network from the landing and drive to the stalls
- **AND** the aisles and cross aisles are clear of columns and parked cars

#### Scenario: A neighbouring ramp crosses the floor
- **WHEN** a ramp or landing from another garage crosses the parking floor at driving height
- **THEN** no stall overlaps that ramp or landing
