# Surface stall placement

Use the same clipped cell triangles for the rendered asphalt and the height below each stall centre. Resolve the height once from the pack's terrain and garage cuts so a runtime chunk build or a cached GLB can consume the same layout. A stall without asphalt under its centre is removed.

Use oriented rectangles when accepting stalls beside an aisle. For each surface stall, sample from the configured vehicle weights of models whose local render bounds at both parked LODs and collision dimensions fit in the stall. Keep the same occupancy seed and stall keys for a given layout on each peer. Underground garages continue to use their own floor elevations and layout.

## Centretown measurements

The #212 report coordinates fall on Rideau Street in the locked pack. The nearest surface lot is `w589692170.0`. With the old fallback, its two cars used the importer’s lot median of 63.750 m. Live chunk generation assigned 64.009 m and 64.013 m, while the actual asphalt triangles were at 64.008 m and 64.012 m. The new placement uses the asphalt heights before the chunk builds or loads from GLB. The locked pack reproduces the 0.258–0.262 m drop when using the fallback.

The #220 report coordinates lie on the 62.513 m asphalt of the Indigo lot `w368197124.0`. The cited way `w711177425.0` is its 5.5 m wide loop aisle. The inward stall rows on its two legs shared space. The centre-distance check allowed the rectangles to intersect.

| Old stall | Centre (x, z), m | Heading | Stall width × depth, m | Parked model and footprint width × length, m | Asphalt / stall y, m |
| --- | --- | --- | --- | --- | --- |
| #0 | (318.001, −864.555) | 239.83° | 2.600 × 5.500 | Pickup, 2.241 × 5.612 | 62.528 / 62.532 |
| #24 | (315.200, −864.145) | 59.66° | 2.600 × 5.500 | Hatchback, 1.980 × 4.012 | 62.523 / 62.523 |
| #11 | (303.628, −889.281) | 239.83° | 2.600 × 5.500 | Pickup, 2.241 × 5.612 | 62.840 / 62.840 |
| #12 | (300.076, −888.040) | 151.71° | 2.600 × 5.500 | Hatchback, 1.980 × 4.012 | 62.874 / 62.874 |

At full noon occupancy, stalls #0 and #24 intersected by 4.435 m², with a 2.306 m² intersection between car footprints. At the bend, stalls #11 and #12 intersected by 0.867 m², with a 0.178 m² intersection between car footprints. The importer exports the mapped lot and aisle geometry. Stall generation and vehicle choice both happen in the game.
