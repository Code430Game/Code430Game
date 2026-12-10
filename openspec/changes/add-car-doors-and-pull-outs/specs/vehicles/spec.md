## ADDED Requirements
### Requirement: Car Doors
Every car body SHALL have its front doors as separate parts hinged at their front edge, which open and close over a configured time and are solid while open.

#### Scenario: Door opens for someone getting in
- **WHEN** someone gets into a car
- **THEN** the driver's door swings open on its hinge, stays open while they get in, and closes once they are seated

#### Scenario: An open door is in the way
- **WHEN** a driver's door is open and a person walks into it
- **THEN** the door stops them as the car body does
