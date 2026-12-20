## ADDED Requirements

### Requirement: Kit Facades On Footprints
Buildings SHALL keep their real footprints and heights and be dressed with kit facade pieces: bays of windows and walls by floor, doors and storefronts at street level, corner pieces, and kit roofs or generated roofs on the kit palette.

#### Scenario: A downtown street
- **WHEN** the player looks along a downtown street after the buildings stage
- **THEN** buildings follow their real footprints and show kit facades with storefronts and entrances at street level

#### Scenario: Approaching a streamed block
- **WHEN** a near chunk enters the active preset's facade range plus its streaming margin
- **THEN** its kit and matching split walls are built together, cached for re-entry and installed within the streamer's frame budget

#### Scenario: A warmed route
- **WHEN** the headless prewarm completes for a pack or joined district set and a player later approaches those chunks
- **THEN** the streamer reads the cached layout and uploads the kit and matching walls within its frame budget
- **AND** a change to the layout or geometry inputs invalidates the cache for that pack

#### Scenario: The same block at night
- **WHEN** a kit facade fades to its generated wall panels at night
- **THEN** matching windows keep their seeded lighting look, including the separate warm shop glow

### Requirement: Mapped Doors First
A building's main entrance SHALL be the door mapped in OpenStreetMap (an `entrance` node on its outline, within 1.5 m) when it has one that is usable, and only a hand override SHALL take precedence over it. Usable kinds are `main`, then `yes`, `home` and `shop`, then `secondary`; `emergency`, `exit`, `staircase`, `garage`, `service` and `no` are never chosen. A mapped door on a shared wall or in a garage opening is skipped. Buildings with no usable mapped door fall back to the inferred placement (house hint, storefront, then the wall facing the nearest street), and the validation report counts entrances by source.

#### Scenario: A mapped main door on a side wall
- **WHEN** a building has an `entrance=main` node on its side wall and also faces a street on its front wall
- **THEN** its entrance is on the side wall at the mapped door, with source `osm`

#### Scenario: Only an emergency exit is mapped
- **WHEN** a building's only mapped door is `entrance=emergency`
- **THEN** the entrance is placed as if no door were mapped

#### Scenario: A hand override
- **WHEN** `overrides.json` places a building's entrance and the map has a door for it
- **THEN** the override's entrance is used
