## ADDED Requirements
### Requirement: Area Cards
Crossing into a named area (a district pack, or a neighbourhood from the map data) SHALL show its name on screen for a few seconds, once per crossing, and not again until the player has been elsewhere for a configured time; cards SHALL not show over a menu and can be turned off in settings.

#### Scenario: Into a neighbourhood
- **WHEN** the player drives from Hintonburg into Wellington West, where the map data names it
- **THEN** "Wellington West" fades in, holds and fades out

#### Scenario: Along a boundary
- **WHEN** the player drives along the line between two neighbourhoods, crossing it back and forth
- **THEN** each name shows at most once until the hold-off has passed
