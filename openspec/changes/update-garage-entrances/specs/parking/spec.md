## ADDED Requirements

### Requirement: Drivable Garage Entrances
Every garage entrance SHALL be drivable from the street to its garage floor (or its door, for a door garage). The ramp's corridor SHALL NOT run into a building while the ramp is shallower than a car's clearance, unless the building has an opening made for the entrance. The portal SHALL stand where the ramp and its terrain cut begin. The ground beside the ramp SHALL NOT rise more than a set height above its retaining walls. The ramp's foot SHALL meet the garage level with no gap open to the sky. A test SHALL list any entrance that breaks these rules with its garage id and position.

#### Scenario: Entrance beside a building
- **WHEN** a straight ramp from an entrance would run into a neighbouring building
- **THEN** the ramp turns or steepens to clear it, or enters through an opening in the building's facade, and a car can drive down it

#### Scenario: Entrance on a hillside
- **WHEN** the ground beside an entrance stands well above the street
- **THEN** the terrain is lowered around the entrance or the retaining walls rise to meet it, and the driver sees an entrance, not a canyon of slopes

#### Scenario: Foot of the ramp
- **WHEN** a car reaches the bottom of a garage ramp
- **THEN** the ramp's walls and ceiling meet the garage level with no gap to daylight
