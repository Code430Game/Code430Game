# Keep buildings clear of drivable roads

## Why

The released Hintonburg pack extrudes the station footprint through the Albert Street bridge, blocking all four lanes in issue #161. The pack records a layer-2 deck at about 59.8 m through a `train_station` footprint with no recorded levels. Its 6.4 m default extrusion from 58.35 m crosses the deck. Lowering the building at the crossing keeps the shed beside and below the bridge.

## What changes

- Use the built surface of mapped bridge and elevated road ribbons and 2.5 m of vertical clearance to cut walls, roofs and trim in both building LODs. Near collision uses the same cut triangles.
- Preserve buildings at ground-level road overlaps, including service roads, parking aisles and driveways. Record through-road obstructions for map-data review.
- Retain building geometry beside and below the bridge. Keep a low solid building open above a raised deck when the remaining overhang would be less than a storey. Preserve unrelated floors and canopies above the clearance.
- Invalidate generated chunk meshes with version 21.

## Impact

The map-buildings requirement applies in Deck and High. The same deterministic geometry builds offline, in a single district, and in a stitched world. Check the Hintonburg load-time budget, the four Albert Street lanes, and clearance across the released Ottawa districts.
