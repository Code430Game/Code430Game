# Fix parked car placement

## Why

The Rideau Street and George Street reports (#212 and #220) expose two placement errors. Cars can use a lot-wide median before their chunk is built and indefinitely with baked chunks. Even live chunks sample a bilinear terrain height for cars while the asphalt is triangulated. Stall layout also accepts overlapping rectangles along opposing legs and bends of an aisle.

## What Changes

- Resolve surface stall heights from asphalt triangles during map load, including garage cuts.
- Reject intersecting stalls and choose only vehicles whose rendered and collision footprints fit their marked surface stalls.
- Verify surface placement and clearance across the locked Centretown pack.

## Impact

- Updates the parking capability in both Deck and High presets. The additional geometry checks run at map load, and placement stays chunked with the existing draw and physics budgets.
- Peers derive the same stall layout, elevations and seeded vehicle choices. The host retains authority over taken stalls, and the existing replication and departure behavior applies.
- The pack schema and importer outputs stay compatible.
