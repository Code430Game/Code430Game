## ADDED Requirements
### Requirement: Turf Flash
Crossing into a gang's turf SHALL flash the gang's logo and name in its colour, unless that crew already has heat for the player.

#### Scenario: First steps onto turf
- **WHEN** the player walks into the Double Cross turf with no heat
- **THEN** the Double Cross logo and name flash on screen

### Requirement: Faction Logo
Each faction SHALL have a logo image in its data, used for its turf flash and its HUD heat glyph, readable at the glyph's size.

#### Scenario: The heat glyph
- **WHEN** the crew's heat rises
- **THEN** the glyph beside the wanted stars shows the faction's logo, not a drawn mark
