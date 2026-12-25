## ADDED Requirements
### Requirement: Road Tunnels
A road edge tagged as a tunnel with enough cover over it SHALL be built as a passage cars drive through: side walls and a ceiling with headroom over the road under the untouched ground wherever the cover is deep enough; the terrain cut away, with a roof over the cut and a headwall up to the cover, only at the portals and where the cover is too thin; all with collision. A tunnel edge with too little cover SHALL be drawn as an open road with the terrain flattened to it. A tunnel edge under a building, or a tunnel parking aisle, SHALL be left to the garage builder.

#### Scenario: Driving through a tunnel under a hill
- **WHEN** a car drives along a tunnel road under a hillside and a street above it
- **THEN** it enters at the portal without striking the terrain, drives under a ceiling at least 4.5 m above the road, and leaves at the other portal, and nothing above shows the road

#### Scenario: Deep cover is left alone
- **WHEN** the cover over a stretch of tunnel is deep enough to stay over its ceiling
- **THEN** the ground over that stretch is not cut, flattened or roofed, and only the portals show from above

#### Scenario: Shallow tunnel
- **WHEN** a tunnel edge has less than the minimum cover over most of its length
- **THEN** it is drawn as an open road in a cutting and no passage is built

#### Scenario: Older packs
- **WHEN** a pack's road edges carry no tunnel profile
- **THEN** the game loads it and draws its roads as before
