## 1. Models
- [ ] 1.1 The new Ultimate Nature Pack models (rocks plain, mossy and snowy; logs; stumps; lily pad; grass, short grass, flowers) in `art/quaternius/ultimate_nature/` with checksums in `SOURCE.md`; `LICENSE-ASSETS` updated
- [ ] 1.2 `tools/nature_kit`: recipes and build for the dressing models (GLBs, snow pairs); bollard and block meshes in code; test

## 2. Import
- [ ] 2.1 `dressing.schema.v0.json` and README section
- [ ] 2.2 `dressing.py`: mapped items (bollard, block, boulder, stone nodes and ways; bare-rock scatter); tests
- [ ] 2.3 Shore rocks (edge walk, open-ground, bank-height and road-reach tests, spacing, wall and bridge skip); tests
- [ ] 2.4 Trail-end blockers (path meets road into open ground; skip near mapped barriers); tests
- [ ] 2.5 Ground cover (grass, flowers, lily pads, logs and stumps by area kind); determinism test
- [ ] 2.6 Wired into the pipeline and export; validation report counts per source

## 3. Game
- [ ] 3.1 `ground_dressing.gd`: per-chunk MultiMesh per model, tiers, cover fade, caps per preset in priority order; tests
- [ ] 3.2 Colliders for solid items in the near tier; pedestrian obstacles; snow swap; tests (a car stops at a shore rock; a walker steps around a trail-end rock)

## 4. Ottawa
- [ ] 4.1 Re-export the Ottawa packs with `dressing.v0.json` (Location-OttawaOnCa release, `packs.lock.json` bump)
- [ ] 4.2 Mac screenshots: a riverbank row, a trail end, a park with ground cover, the same in snow

## 5. Check
- [ ] 5.1 Deck: frame time against `main` on the Ottawa route (`--holdout`), within the budget
- [ ] 5.2 **Stop: the human drives to a riverbank and a park path on the Deck**
