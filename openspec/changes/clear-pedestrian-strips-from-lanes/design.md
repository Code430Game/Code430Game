# Design

Use the same LOD0 pavement triangles that are submitted for collision, including the junction fan and trimmed arms. Build the pavement index on demand from road and junction buckets whose actual bounds meet the chunk's pedestrian geometry. A generated near chunk clips its own ribbons and kerbs and projects its zebra paint before building meshes and collision. The same path is used for streaming and GLB export. The remaining pedestrian vertices keep their elevation and interpolated UVs. Shared clipping at the road edges preserves the sidewalk outside the pavement. Zebra paint follows the built surface too. Invalidating the generated chunk cache also updates packs that already have cached meshes.

## Load budget

Centretown `MapPack.load` should stay within 0.3 s of main. Pack load prepares source buckets. The first generated near chunk that needs pavement prepares a shared, read-only list of pavement bucket bounds. Per-chunk queries use these bounds across chunk seams before indexing individual road faces. Far chunks and current GLB imports bypass the pedestrian processing.

Centretown 0.7.0 headless load measurements on this Mac used Godot 4.7.2 and the worktree's isolated HOME. Each row is five consecutive calls to `MapPack.load` on fresh instances, timed inside Godot. Main was exported with read-only `git archive bcb574c game` into a scratch directory and read the same installed pack. The timer covers pack load alone.

| Build | Median | Range |
| --- | ---: | ---: |
| Main at `bcb574c` | 4.262 s | 4.208–4.302 s |
| Eager clipping | 9.698 s | 9.572–9.913 s |
| Chunk-local clipping | 4.257 s | 4.241–4.402 s |

Local CI exited 0. Its headless gdUnit step took 598 s, including import, and gdUnit reported 823 tests with zero failures, errors, or orphans.

## Ottawa verification

The sweep used the locked Centretown 0.7.0, Glebe 0.4.0, and Hintonburg 0.4.0 packs. The counts match those measured before moving the work into chunk builds. The sweep walks every lane connector, including pass-through and dead-end connectors, at intervals of at most 0.25 m. It compares the upward faces of the built pedestrian ribbon and kerb meshes with the top built pavement at the same XZ. The values use unrounded mesh heights. The original triage rounded surface heights to millimetres before measuring and counted 86 samples above 0.10 m at Somerset and Cartier.

| Pack | Connectors | Samples with paving | Pedestrian ribbon samples >0.10 m before | After, including other levels |
| --- | ---: | ---: | ---: | ---: |
| Centretown | 23,216 | 1,032,534 | 24,248 | 117 |
| Glebe | 10,260 | 454,022 | 11,332 | 25 |
| Hintonburg | 7,903 | 340,137 | 9,941 | 0 |
| **Total** | **41,379** | **1,826,693** | **45,521** | **142** |
| Somerset and Cartier (included above) | 12 | 551 | 87 | 0 |

All 142 remaining hits are on other levels, with 5.5 m or more between the ribbon and sampled pavement. Separately, raised kerb samples above 0.10 m went from 21, 38 and 4 respectively to zero. The sweep also recorded 28,758 connector samples over gaps in the road or junction mesh. Those points have no pavement height to compare and are outside the pedestrian lip fix.

| Other level | Why the game preserves it |
| --- | --- |
| Sussex Drive bridge at `n1417117485` (Centretown) | The sidewalk belongs to the Sussex Drive deck. Lowering it would drop it from the bridge onto the motorway. |
| Maisonneuve/Courcelette at `n472497779` (Centretown) | The road is in a tunnel. Lowering the ground-level sidewalk would cut it into the tunnel. |
| Underground parking at `n6858994558` and `n6858994560` (Centretown) | Surface footways cross above separate underground parking aisles and must stay at ground level. |
| Jemruss Private, connector onto `w510049468.0` (Centretown) | The Booth Street sidewalk passes above the underground roadway and must stay with Booth Street. |
| Bronson Bridge at `n901055442` (Glebe) | The sidewalk is part of the bridge deck over Queen Elizabeth Driveway. |
