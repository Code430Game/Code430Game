## Design

The importer matches roads on the pedestrian way's own layer and prefers the street when a garage driveway also falls in range. Released packs are repaired in memory. At a large discontinuity, the elevation of the adjoining sidewalk identifies the street level when the low end matches a garage approach or a road on another layer. On a way with a steep transition, contacts at the imported height on or beside a same-layer non-parking road ribbon constrain the repair, including at road mouths beside a closer tunnel centreline. If two contacts conflict, the grade limit from the lower contact caps the higher station. Sidewalk meshes, crossing markings, and pedestrian routing all use the repaired heights. Covered ways, below-ground layers, and authored underpass profiles retain their elevations.

Terrain shaping runs in the chunk build at all three LODs in both graphics presets. Where terrain overlaps a surface slab, the builder clips the actual terrain triangles, lowers the overlap to 5 mm below the slab, and connects exposed edges to the bank with concrete faces. This keeps the original ground outside the slab and honors existing garage and tunnel cuts. Near collision comes from the same mesh. Terrain-draped parking asphalt uses the same cuts where it overlaps the walk so every rendered part still has terrain support. Version 20 invalidates prior chunk meshes.

## Checks on released packs

The headless audit in `game/world/build/sidewalk_ground_report.gd` samples the built LOD0 terrain at three offsets across each ribbon, with stations no more than 2 m apart. It compares the released profiles and ungraded terrain with the runtime result. The grade check counts polyline segments exceeding 25% rise over run.

| District | Surface samples, including steps | Terrain >5 cm above surface | Ordinary segments | Ordinary segments over 25% |
| --- | ---: | ---: | ---: | ---: |
| Centretown 0.7.0 | 720,639 | 19,032 → 0 | 47,813 | 406 → 0 |
| Glebe 0.4.0 | 282,834 | 5,490 → 0 | 18,925 | 94 → 0 |
| Hintonburg 0.4.0 | 222,360 | 5,870 → 0 | 13,999 | 103 → 0 |

The remaining covered samples are on intentionally covered ways or in tunnel and trench profiles. Centretown has 191 covered, 19 tunnel, and 713 trench samples. The Glebe has 43 covered, 3 tunnel, and 114 trench samples. Hintonburg has 2 covered, 6 tunnel, and 165 trench samples. Stair segments above the grade threshold number 149, 19, and 2 respectively. Underpass approach segments above it number 18, 0, and 2. Centretown also has four hidden covered-way segments above the threshold. These profiles retain their original grades.

Centretown `MapPack.load` took a median of 4.328 s before and 4.425 s after the change (+0.097 s), across three headless loads per revision with the same installed pack.

## Junction clearance after merging #232

Footways `p714799872` and `p1553757613` meet the service road at the parking tunnel mouth at 49.069 m. The original grade repair raised the shared contact on both ways. On `p714799872`, this put the ribbon over the lower connector and above the clearance cut. Anchoring confirmed contacts along the full repaired way keeps the shared endpoint at 49.069 m.

| District | Connector clearance violations | Samples over 10 cm | Height repair | Slab collection |
| --- | ---: | ---: | ---: | ---: |
| Centretown | 6 → 0 | 123 → 117 | 164 ms | 317 ms across 256 chunks |
| Glebe | 0 | 25 | 63 ms | 126 ms across 144 chunks |
| Hintonburg | 0 | 0 | 43 ms | 92 ms across 144 chunks |

The times are medians of five headless passes. Each repair starts with a fresh road graph. Collection covers one visit to every terrain chunk and measures the slab footprints before terrain mesh generation.
