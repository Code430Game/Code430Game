## ADDED Requirements
### Requirement: Player Vitals
In a tone with damage the HUD SHALL always show the player's health and armour as a round badge beside the weapon tile: the tone's health glyph, a ring for health and, touching it outside like a nested donut, a ring for armour that is empty at zero. Clean SHALL show no vitals badge. While the player stands on a pickup that would give them nothing, the pickup SHALL dim and the ring it would fill SHALL pulse until the player steps off.

#### Scenario: Hurt with armour
- **WHEN** the player in gritty has 60 health and 40 armour
- **THEN** the badge's health ring shows 60% and its armour ring 40%

#### Scenario: Full health on a kit
- **WHEN** the player at full health with 77 armour stands on a first aid kit
- **THEN** the kit stays, dims, and the badge grows a little with its health ring strobing until the player steps off

#### Scenario: Clean
- **WHEN** the tone changes from gritty to clean
- **THEN** the vitals badge is hidden
