## ADDED Requirements

### Requirement: Surface Stall Placement
The game SHALL seat each newly placed surface-lot car within 0.15 m of the rendered asphalt under its stall centre and SHALL keep its footprint inside a non-overlapping stall.

#### Scenario: Surface lot elevation
- **WHEN** the terrain varies across a surface lot
- **THEN** the parked car starts at the height of the asphalt beneath its stall centre for both generated and cached chunks

#### Scenario: Aisle with bends and nearby rows
- **WHEN** candidate stalls overlap along an aisle or between aisles
- **THEN** the game keeps a deterministic layout of non-overlapping stalls and selects vehicles that fit those stalls
