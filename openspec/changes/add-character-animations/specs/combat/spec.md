## ADDED Requirements
### Requirement: Weapons Name A Hold Style
Every weapon in the weapon data SHALL name its hold style, and the schema SHALL reject a weapon without one or with an unknown style.

#### Scenario: Today's weapons
- **WHEN** the weapon data loads
- **THEN** the knife, sabre and brush are `melee`, and the pistol, blaster and paintball marker are `one_hand`
