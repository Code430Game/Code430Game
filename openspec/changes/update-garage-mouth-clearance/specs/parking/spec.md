## ADDED Requirements

### Requirement: Garage Entrance Clearance

Exposed garage ramps, portal mouths and aprons SHALL be clear of vegetation, including overhanging canopies, and other dressing. Surface stalls SHALL keep their full footprint outside the ramp and its mouth.

#### Scenario: The NAC entrance

- **WHEN** Centretown loads the NAC garage entrance at the end of a service road
- **THEN** plants and surface stalls leave the ramp, its mouth and its apron clear

### Requirement: Garage Driveways Reserved for Players

Ambient traffic SHALL neither spawn on nor route into a garage's access driveway. A two-way street whose only exit is such a driveway SHALL turn traffic around instead of stopping it at the lane end.

#### Scenario: A street that ends at a garage driveway

- **WHEN** an ambient car reaches the end of a two-way street whose only way on is a garage driveway
- **THEN** it turns around on its own street and drives on

### Requirement: Buried Garage Ramps

A garage ramp whose approach road is already underground and whose ground clears the ramp's roof SHALL stay covered, with the terrain and paths above it kept. Where a bank stands above the approach road in front of the ramp's mouth, the mouth SHALL open through it: the cut SHALL have walls up to the bank, a face wall over the mouth, the entrance portal and sign in front of that wall, full driving headroom, and no plants or stalls inside it.

#### Scenario: City Hall P2 under the park

- **WHEN** Centretown loads City Hall P2, whose ramp runs under the park from a street-level approach
- **THEN** the park and its path stay over the ramp, and the street end is an open cut that a sedan drives through in both directions
