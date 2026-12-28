## 1. Signals
- [x] 1.1 Head placement (`SignalPlacement`): far side, mast arm per approach with one head per incoming lane, posts on small approaches, the arm cap; gdUnit tests for a four-way, a T, a one-way and a wide road
- [x] 1.2 Head, mast and pole meshes with LOD1 (built in code); `signal_head.gdshader` lights the lens in custom data; tests for each light state
- [x] 1.3 Per-chunk MultiMeshes built with the chunk; `SignalHeads` refreshes only chunks near a player; the old city-wide MultiMesh is removed; tests (heads follow the controller, chunks free their heads)
- [x] 1.4 Pedestrian signals at the corners of marked crossings (walk, flashing hand, hand) from the parallel phase; tests

## 2. Street lights
- [x] 2.1 Lamp placement (`StreetLights`): spacing, seeded offset, right side, both sides staggered on wide roads, clearances (junctions, crossings, driveways, garages, buildings, trees, tunnels); determinism; tests
- [x] 2.2 Lamp meshes with LOD1, luminaire glow after dusk, the ground light pool; per-chunk MultiMeshes; tests
- [x] 2.3 Real lamp lights for the nearest lamps (`street_light_real`: deck 0, high 8) in `presets.json`; tests
- [x] 2.4 Tone shares (`lamps_out_share`, `lamps_flicker_share`) in each tone's definition; tests that clean has none out and the choice is the same on every peer

## 3. Checks
- [x] 3.1 Proving ground check: lamps and heads are placed (`test_proving_ground_has_street_lights_and_signal_heads`; runtime placement, so no pack or report change)
- [ ] 3.2 Screenshots: downtown junction by day and at 22:00 (deck and high), a residential street at night, each tone
  - 2026-12-28 Mac, high: Elgin / Laurier approach, stop line and junction at 13:00 and 22:00 (`~/Projects/Code430-shots/street-lights-2026-12-28/`); deck preset and tones still to do
- [x] 3.3 `scripts/ci-local.sh` passes
- [ ] 3.4 Deck benchmark by day and at night against main
- [ ] 3.5 **Stop: the human drives downtown at night on the Deck and waits at a red light**
