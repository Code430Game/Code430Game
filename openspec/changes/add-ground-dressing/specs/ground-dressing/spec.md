## ADDED Requirements

### Requirement: Dressing In Map Packs
The import tool SHALL write `dressing.v0.json` with rocks, logs, stumps, bollards, blocks and ground cover, each with a position, model, yaw, scale, kind (`solid` or `cover`) and source, ordered per chunk by source priority (mapped items, shore rocks, trail ends, ground cover), kept off roads, sidewalks, buildings and parking, and deterministic for the same extract and seed.

#### Scenario: Deterministic
- **WHEN** the importer runs twice on the same extract and seed
- **THEN** the dressing files are byte-identical

#### Scenario: Off the road
- **WHEN** a rule would place a rock inside a road's ribbon or on a sidewalk
- **THEN** no item is placed there

### Requirement: Mapped Items
OpenStreetMap bollards, blocks, boulders and stones SHALL be placed at their mapped positions, bare-rock areas SHALL be scattered with rocks, and no rule SHALL place an item within 3 m of a mapped item that does the same job.

#### Scenario: A mapped bollard
- **WHEN** a `barrier=bollard` node stands where a path meets a street
- **THEN** a bollard is exported at that position and no trail-end blocker is added on that path

#### Scenario: A mapped stone
- **WHEN** a `natural=stone` node is inside the bbox
- **THEN** one large rock is exported at its position

### Requirement: Shore Rocks
Along water edges where open ground within reach of a road meets the water at a low bank, the importer SHALL place a loose row of rocks and occasional logs set back from the edge, with gaps narrower than a car and at least one walking gap where a path reaches the water, and SHALL place none where a wall, parapet, guardrail, retaining wall or bridge guards the edge.

#### Scenario: Grass down to the river
- **WHEN** a park's grass meets the river along 30 m with a bank under 1.5 m and a road 40 m away
- **THEN** a row of rocks with a log stands along that edge, no gap in it is wider than 1.4 m, and a car driven at it stops

#### Scenario: A walled canal
- **WHEN** a retaining wall runs along the water's edge
- **THEN** no shore rocks are placed along that wall

### Requirement: Trail-End Blockers
Where a footway, path or cycleway leaves a drivable road into a park, wood, grass or open ground, the importer SHALL place rocks (or bollards, by configuration) across it a few metres in from the road with a walking gap, unless a mapped bollard or block already stands within 15 m on that path.

#### Scenario: A park path off a street
- **WHEN** a footway leaves a residential street into a park
- **THEN** rocks stand either side of the path 2–4 m in, a walker passes between them, and a car does not

### Requirement: Ground Cover
The importer SHALL scatter grass clumps and flowers in parks, gardens and behind shore rows, lily pads on still water near the shore, and logs and stumps sparsely in woods and parks; ground cover SHALL have no collision.

#### Scenario: Lily pads
- **WHEN** a pond lies inside a park
- **THEN** lily pads float on the water within 6 m of its shore

#### Scenario: Driving through grass
- **WHEN** the player drives over a grass clump
- **THEN** the car is not slowed or stopped by it

### Requirement: Instanced Dressing
The game SHALL draw dressing per chunk as one instanced mesh per model, solid items in the near and mid tiers and ground cover in the near tier only, capped per chunk by the active preset in the file's priority order; solid items SHALL have collision in the near tier and SHALL be obstacles for pedestrians; in snow, models with snow versions SHALL show them and lily pads and flowers SHALL be hidden.

#### Scenario: Deck caps keep mapped items
- **WHEN** a chunk holds more items than the `deck` cap
- **THEN** every mapped item in the chunk is shown and the rule items fill the rest of the cap in order

#### Scenario: Snow
- **WHEN** snow covers the ground
- **THEN** rocks, logs and stumps show their snowy versions and no flowers or lily pads are drawn
