## 1. Implementation

- [x] 1.1 Limit road clearance to mapped elevated surfaces in single and stitched districts.
- [x] 1.2 Invalidate generated chunk geometry with version 21.
- [x] 1.3 Verify the fixtures, including the narrow gable, layer-only road in both LODs, elevated and mixed junctions, and audit edge band. Check the Albert Street lanes and record elevated and ground-level counts, changed buildings, and ground-level through-road obstructions.
- [x] 1.4 Measure Hintonburg load time and pass local CI.

## Verification

All four Albert Street lane probes cleared 20 m. Across 22,917 stitched Ottawa buildings, elevated obstructions fell from four buildings and 29 faces to zero in the audited interior, which excludes the 25 mm band inside exposed road edges. The ground category held at 922 buildings and 4,549 faces. A separate pass over lower-layer roads and tunnels found zero obstructions.

Four buildings had geometry cut. The list is ranked by the original faces in elevated envelopes, with each footprint centroid in local metres.

| Building | x | z | Obstructing faces before | Collision faces after |
| --- | ---: | ---: | ---: | ---: |
| `w68588382.0` | −1889.91 | 1278.54 | 13 | 1651 |
| `w670737037.0` | −1170.45 | −1471.48 | 10 | 315 |
| `w668491623.0` | −2139.35 | 1185.98 | 4 | 85 |
| `w68588476.0` | −1765.78 | 85.24 | 2 | 49 |

The median of seven warm Hintonburg `MapPack.load` runs was 1.1019 s, compared with 1.1146 s before the original fix and 1.3277 s with the broader rule.
