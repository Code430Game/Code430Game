## ADDED Requirements
### Requirement: Street Lights
Roads from residential up SHALL have street lights at the back of the curb every configured spacing, on the right of each road and on both sides of roads with four or more lanes, kept clear of junction mouths, crossings, driveways, garage entrances, buildings, trees and tunnels. Placement SHALL come from the road graph by a seeded rule, the same on every peer, with no pack change. After dusk each lamp SHALL glow and light the ground under it, and the share of lamps that are out or flicker SHALL come from the active tone's definition.

#### Scenario: Night street
- **WHEN** a player walks along a residential street at 22:00
- **THEN** lamps stand along the curb about every 30 m, each glowing and lighting a pool of road and sidewalk below it, on the raised sidewalk and on slopes alike

#### Scenario: Car under a lamp
- **WHEN** a dark blue car stands under a lit street light at night
- **THEN** it looks brighter and still blue, and its windows stay dark

#### Scenario: Clear of a driveway
- **WHEN** a lamp's spot falls on a driveway or a crossing
- **THEN** no lamp is placed there

#### Scenario: Tone
- **WHEN** the tone is clean
- **THEN** no lamps are out; in dystopia a larger share are out or flicker, the same lamps for every peer

### Requirement: Street Props In Presets
Signal masts, walk signals and street lights SHALL be drawn per chunk with a LOD and a visibility range in both presets. The `deck` preset SHALL add no real light sources for lamps and SHALL draw the lamps' glow and pools softer; the `high` preset SHALL give real lights without shadows to a configured number of the nearest steadily lit lamps. A preset change SHALL apply without reloading the map.

#### Scenario: Deck at night
- **WHEN** the game runs with the deck preset at night
- **THEN** lamps glow softly and light their pools without any real lamp light sources

#### Scenario: Preset change
- **WHEN** the player switches from deck to high in the graphics menu at night
- **THEN** the nearest lamps gain real lights and glow at full strength, without the map reloading
