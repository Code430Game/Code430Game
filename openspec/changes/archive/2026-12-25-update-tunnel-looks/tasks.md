## 1. Game
- [x] 1.1 `RoadTunnelBuilder`: arched ceiling (walls to `SPRING_M`, arch to the crown) on segments with full headroom; flat elsewhere; a fill face where an arch meets a flat ceiling
- [x] 1.2 Portal facade: headwall following the arch in portal concrete, a trim ring, wing walls at both ends of the edge
- [x] 1.3 Ceiling lights every `LIGHT_EVERY_M` (`RoadTunnelBuilder.lights`), drawn per chunk with the garage light material
- [x] 1.4 gdUnit: the crown at `HEADROOM_M`, the arch above a car's roof over every lane, flat ceiling under shallow cover, no gap at an arch/flat joint, the portal facade and wing walls, lights inside the tunnel; the Centretown drive-through test still passes

## 2. Checks
- [x] 2.1 Renders of the Wellington service tunnel, inside and at the portal
- [x] 2.2 `scripts/ci-local.sh` passes
- [x] 2.3 Deck: drive through; frame time unchanged (2026-12-25, build 0a784d51: play log samples 37–40 fps; the slowest physics frames were near a garage, not the tunnel)
