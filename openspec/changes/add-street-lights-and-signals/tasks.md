## 1. Signals
- [x] 1.1 Head placement (`SignalPlacement`): far side, mast arm per approach with one head per incoming lane, posts on small approaches, the arm cap; gdUnit tests for a four-way, a T, a one-way and a wide road
- [x] 1.2 Head, mast and pole meshes with LOD1 (built in code); `signal_head.gdshader` lights the lens in custom data; tests for each light state
- [x] 1.3 Per-chunk MultiMeshes, all placed once at load (no chunk streaming: far chunks are culled by visibility ranges); `SignalHeads` refreshes only chunks whose heads can still be drawn from a player; the old city-wide MultiMesh is removed; tests (heads follow the controller)
- [x] 1.4 Pedestrian signals at the corners of marked crossings (walk, flashing hand, hand) from the parallel phase; tests

- [x] 1.5 Second pass (Deck feedback 2026-12-28): round lenses under cutaway visors on yellow bodies, dull aluminium posts; the tone picks the head style (`world.signal_style`: round, or square LED heads with symbol lenses in dystopia), swapped live on a tone change; walk signals show the hand and walking figure; walk signals keep the hand when every phase crosses them; poles clear the outermost lane and an off-centre far road; tests

## 2. Street lights
- [x] 2.1 Lamp placement (`StreetLights`): spacing, seeded offset, right side, both sides staggered on wide roads, clearances (junctions, crossings, driveways, garages, buildings, trees, tunnels); determinism; tests
- [x] 2.2 Lamp meshes with LOD1, luminaire glow after dusk, the ground light pool; per-chunk MultiMeshes; tests
- [x] 2.3 Real lamp lights for the nearest lamps (`street_light_real`: deck 0, high 8) in `presets.json`; tests
- [x] 2.5 Second pass: softer on the deck (`street_light_glow` 0.5, `street_light_pool` 0.6); pools projected onto whatever is under the lamp (sidewalk, slope); flickering lamps get no real light; a preset change resizes the real lights; tests
- [x] 2.6 Lamp clearances use a grid of crossings and bus stops: Ottawa load 19.4 s to 0.2 s (M1), same 7593 lamps; test
- [x] 2.4 Tone shares (`lamps_out_share`, `lamps_flicker_share`) in each tone's definition; tests that clean has none out and the choice is the same on every peer
- [x] 2.7 Deck report: a game started in dystopia had bare arms (swapping a multimesh's mesh in the frame it was filled lost the heads' places); each style now gets new multimeshes. Masts on the same spot facing the same way become one, and walk signals hang on a pole close by; tests and in-game renders in both styles
- [x] 2.8 Light pools brighten what is under them instead of painting over it (cars keep their colour); test

## 3. Checks
- [x] 3.1 Proving ground check: lamps and heads are placed (`test_proving_ground_has_street_lights_and_signal_heads`; runtime placement, so no pack or report change)
- [x] 3.2 Screenshots: downtown junction by day and at 22:00 (deck and high), a residential street at night, each tone
  - 2026-12-28 Mac, high: Elgin / Laurier approach, stop line and junction at 13:00 and 22:00 (`~/Projects/Code430-shots/street-lights-2026-12-28/`); deck preset and tones still to do
  - 2026-12-28 Mac, second pass (`pass2/`): heads by day in gritty and dystopia, the junction at 22:00 on deck and high, dystopia at night, and the pools from above against the first build (no square bites left)
  - 2026-12-28 Mac, deck preset, 22:00 (`final/`): a residential street and a downtown street, gritty and clean
- [x] 3.3 `scripts/ci-local.sh` passes
- [x] 3.4 Deck benchmark by day and at night against main
  - 2026-12-28 Deck, `deck` preset, Centretown, clear, 60 s autodrive, medians of 2 runs, main -> lights: 12:00 frame 20.98 -> 21.17 ms, p99 51.44 -> 55.77 ms, GPU 9.71 -> 9.65 ms; 22:00 frame 19.91 -> 20.11 ms, p99 47.42 -> 46.94 ms, GPU 8.79 -> 8.88 ms
- [x] 3.5 **Stop: the human drives downtown at night on the Deck and waits at a red light**
  - 2026-12-28: several Deck drives; the human found the last build better and said to merge
