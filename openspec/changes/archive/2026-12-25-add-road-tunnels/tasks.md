## 1. Importer
- [x] 1.1 Cover along each tunnel road edge (terrain before flattening, ground roads over it); `profile: "tunnel"` and per-point `top` when the cover is at least `MIN_COVER_M` over most of it; skip edges mostly under a building
- [x] 1.2 `cut` per segment (portals and thin cover); terrain within half width + `TUNNEL_MARGIN_M` of cut segments set to the road bed, no blend; buried segments leave the ground alone; shallow tunnel edges flattened like open roads
- [x] 1.3 Export `profile`, `top` and `cut` on edges (and re-export edges after the terrain stage); road graph schema in `docs/pack-format/`
- [x] 1.4 pytest: a road under a hill gets the profile and tops; a shallow one does not; one under a building or a parking aisle does not; deep tunnels are cut only at the portals; the cut strips are square-ended

## 2. Game
- [x] 2.1 `RoadGraph` reads `profile` and `top` (absent: as before)
- [x] 2.2 `RoadTunnelBuilder`: walls, ceiling at min(top, road + headroom), floor everywhere; thick walls, roof top, terrain hole and headwalls over cut stretches only; collision, per chunk
- [x] 2.3 `MapPack`: tunnel strips join `terrain_holes`; tunnel meshes built with the roads
- [x] 2.4 gdUnit: the builder on a synthetic edge (headroom, walls, headwall, collision); on the real Centretown pack the service tunnel `w39674788` has a clear driving line through it (geometry survey) and no terrain over the road

## 3. Data and checks
- [x] 3.1 Re-export Centretown, Glebe, Hintonburg with the October OSM cache; release and lock
- [x] 3.2 `scripts/ci-local.sh` passes
- [x] 3.3 Deck: drive through the Wellington service tunnel; screenshots in the PR (2026-12-25, build 0a784d51: driven through on the Deck, "looks really good"; no screenshots taken)
