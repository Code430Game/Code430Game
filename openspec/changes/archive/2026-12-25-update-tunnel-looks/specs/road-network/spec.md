## ADDED Requirements
### Requirement: Tunnel Looks
A road tunnel SHALL take the shape of its depth: where the cover leaves full headroom the ceiling SHALL be an arch rising to the headroom over the road's centre, and where it does not, a flat ceiling. Each portal SHALL have a facade following the opening, with wing walls beside it, and the ceiling SHALL carry a row of lights. None of this SHALL need a pack change or lower the headroom over the road's centre.

#### Scenario: Deep tunnel
- **WHEN** a player drives through a tunnel under a hill with full headroom
- **THEN** the ceiling is arched, highest over the road's centre, with lights along it, and a car still clears it over every lane

#### Scenario: Shallow stretch
- **WHEN** the cover over a stretch is less than the full headroom
- **THEN** that stretch keeps a flat ceiling under the cover, and no gap opens where it meets an arched stretch

#### Scenario: Portal
- **WHEN** a player looks at a tunnel portal from the road outside
- **THEN** they see a facade around the arched opening with wing walls either side, and the road into the tunnel is clear
