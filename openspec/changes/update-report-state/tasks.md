## 1. The state
- [x] 1.1 `Diagnostics.state_for`: stars, seen, speed, vehicle, health, height above the terrain, the nearest road's level, the garage; collected when the report form opens; tests
  - 2026-12-08 `state` in every report's diagnostics (empty values when nothing is known; `above_ground_m` null where the map has no terrain). The testbed fills it from the wanted level, the player's or car's velocity, the catalogue id, the pack's terrain height, the nearest edge's tunnel and bridge flags, and the minimap's garage. Tests: state values, clamping, no terrain or road, and a whole report with and without a state against the schema.
- [x] 1.2 The relay accepts an optional `state` block (schema, validation) and renders a State row; tests
  - 2026-12-08 schema (the documented file and the relay's copy), the relay's validator and the game's test checker learn `["number", "null"]`; a State row ("3★, seen, 42.5 km/h sedan, health 64, -6.2 m above ground, road: street, garage g19"). Tests: a report with state, a null height and an older report without state, six bad values refused by both validators.
- [x] 1.3 The summary card passes the state to the model and explains it; tests
  - 2026-12-08 the model gets `state` (null for older reports) and the game guide explains each field: a negative height is below ground.

## 2. Verification
- [ ] 2.1 `scripts/ci-local.sh` passes; the relay deployed before a Deck build that sends the state
- [ ] 2.2 A report sent from an underground garage on the Deck shows a negative height and the garage in its State row
