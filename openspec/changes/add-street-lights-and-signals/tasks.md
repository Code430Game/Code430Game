## 1. Signals
- [ ] 1.1 Head placement (`SignalPlacement`): far side, mast arm per approach with one head per incoming lane, posts on small approaches, the arm cap; gdUnit tests for a four-way, a T, a one-way and a wide road
- [ ] 1.2 Head, mast and pole meshes with LOD1 (built in code); `signal_head.gdshader` lights the lens in custom data; tests for each light state
- [ ] 1.3 Per-chunk MultiMeshes built with the chunk; `SignalHeads` refreshes only chunks near a player; the old city-wide MultiMesh is removed; tests (heads follow the controller, chunks free their heads)
- [ ] 1.4 Pedestrian signals at the corners of marked crossings (walk, flashing hand, hand) from the parallel phase; tests

## 2. Street lights
- [ ] 2.1 Lamp placement (`StreetLights`): spacing, seeded offset, right side, both sides staggered on wide roads, clearances (junctions, crossings, driveways, garages, buildings, trees, tunnels); determinism; tests
- [ ] 2.2 Lamp meshes with LOD1, luminaire glow after dusk, the ground light pool; per-chunk MultiMeshes; tests
- [ ] 2.3 Real lamp lights for the nearest lamps (`street_light_real`: deck 0, high 8) in `presets.json`; tests
- [ ] 2.4 Tone shares (`lamps_out_share`, `lamps_flicker_share`) in each tone's definition; tests that clean has none out and the choice is the same on every peer

## 3. Checks
- [ ] 3.1 Proving ground validation report counts heads and lamps; regenerate it
- [ ] 3.2 Screenshots: downtown junction by day and at 22:00 (deck and high), a residential street at night, each tone
- [ ] 3.3 `scripts/ci-local.sh` passes
- [ ] 3.4 Deck benchmark by day and at night against main
- [ ] 3.5 **Stop: the human drives downtown at night on the Deck and waits at a red light**
