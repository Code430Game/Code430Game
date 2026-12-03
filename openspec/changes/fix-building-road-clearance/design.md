# Elevated road classification

A ribbon qualifies when its road edge has `bridge=true` or a positive `layer`. A junction qualifies when all its incident edges qualify. Paved gores are ground pavement in the importer. A mixed junction follows the ground rule so an elevated arm cannot cut buildings around the other approaches.

Albert Street's edge `w76423452.0` has both bridge and layer-2 metadata. The five reported service and parking edges have layer 0 and no bridge flag. The building base is a median terrain sample across the footprint, so the difference between that base and a nearby road is unreliable on sloping lots. The road metadata provides an explicit indication of grade separation.

## Ground-level carriageway obstructions

The audit found 26 building and surface pairs on ground-level primary or secondary ribbons and junction patches. Probes along the lane paths 0.5 m above the pavement found the following contacts. These remain in the game for map-data review. Coordinates are local x and z in metres.

| Building | Edge or junction | Lane or connection | Example contact (x, z) |
| --- | --- | --- | --- |
| `w720684135.0` | `w76421287.0` | Lyon Street North secondary carriageway, two lane centres | (−842.84, 46.41) |
| `w237170711.0` | `c12049172537` | Bank Street `w254270264.2` into service road `w1300895068.0` | (101.39, 904.04) |
| `w237170711.0` | `c12049172535` | Service road `w1300895068.0` into Bank Street `w254270264.0` | (105.34, 914.14) |
| `w305170576.0` | `n9898327053` | Gladstone Avenue `w435133941.2` into parking aisle `w1079862211.0` | (468.82, 649.72) |
| `w428195975.0` | `c13528235619` | Parking aisle `w793638058.0` into service road `w1474622837.0` at an arterial junction | (−2964.38, −1511.27) |
| `w462110501.0` | `c13269512840` | Service road `w1446193171.2` onto Boulevard des Allumettières `w308154403.2` | (−2058.16, −1408.18) |
| `w479507281.0` | `c6960505494` | Bronson Avenue `w130296641.0` into parking aisle `w743693683.0` | (−417.13, 2052.84) |
