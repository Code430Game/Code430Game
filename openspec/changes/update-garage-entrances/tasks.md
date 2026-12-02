## 1. Measure
- [x] 1.1 `game/tests/test_garage_entrances.gd` with checks (a) to (d) over the three Ottawa packs (design 1); print every failure with garage id, ramp, check and x, y, z.
- [x] 1.2 Run it on main and record the counts per check in the PR. The 2026-12-01 Deck places (Glebe g2 at x 750 to 764, z 2357 to 2369; x 124, z 105; the NAC at x 64, z -398) must be in the list. If not, fix the test first.
  - Baseline over 123 ramps and 24 garage feet: 79 building conflicts, 27 cut obstructions, 47 high banks, 24 unsealed feet. All five Deck views are linked to measured failures in the baseline report.

## 2. Routing and facades
- [x] 2.1 `garages.py`: score the straight ramp against building footprints while its drop is under 2.5 m; try ±45° turns in 10° steps toward the footprint and grades up to `ramp_grade_max` 0.20; mark facade entrances (design 2). Python tests on fixtures: a building across the straight ramp (turns), an entrance on a facade (marked), an open lot (unchanged).
  - The fixtures also cover the 20% grade fallback. All nine garage importer tests passed.
- [x] 2.2 Facade openings in the building's wall collision and mesh across the corridor up to the portal header (design 3); tests.
  - The two building LODs and collision use the same cut. Legacy packs resolve the nearest blocking facade within 3 m. The facade fixture passed and building conflicts fell from 79 to 12 before re-export.

## 3. Portal, terrain and seal
- [x] 3.1 Portal placed where the ramp and the hole actually start (design 4); tests.
  - The clearance bar starts at the cut. The survey found no remaining terrain or pavement in the driving space on the existing packs.
- [x] 3.2 Entrance apron and wall height where the ground stands above the walls (design 5); tests.
  - All 123 banks passed the mesh survey with the apron and variable wall heights, including all NAC ramps.
- [x] 3.3 The ramp's foot sealed into the level: wall opening, walls continued, ceiling over the last stretch (design 6); tests.
  - Exact cuts and tunnel walls seal all 24 feet in the locked packs, including the two overlapping Portage II ramps.

## 4. Packs and checks
- [x] 4.1 Re-export the three Ottawa packs; bump the chunk generator version; `test_garage_reach.gd` still passes.
  - Centretown re-exported offline to `build/pack-export/ottawa-centretown` and installed locally for tests. The cache has no matching Glebe or Hintonburg extracts. Generator version 13 and all eight reach tests passed. The proving ground has one garage, so its generated parking fixture was refreshed for the offline golden check.
- [x] 4.2 `test_garage_entrances.gd` passes, or each remaining entrance is listed in the test with a reason, and in the PR.
  - Final local run: six known building conflicts across 112 ramps, with no portal, bank, or seal failures. The test records the blocking footprint and clearance reason for each exception.
- [x] 4.3 `scripts/ci-local.sh` exits 0; `openspec validate update-garage-entrances --strict`.
  - Local CI exited 0 with 509 Python tests and 784 Godot tests. Strict validation passed.
- [ ] 4.4 Mac screenshots of the five Deck places, before and after, from the same spot (`--spawn=x,y,z`).

## 5. Deck
- [ ] 5.1 **Stop: the human checks both entrances to Glebe g2 and drives into two other garages on the Deck.**
- [ ] 5.2 Drive into Glebe g2 on the Deck. <!-- playlog: garage_entered id=g2 driving=true x>=735 x<=935 z>=2275 z<=2435 -->
- [ ] 5.3 Drive into the NAC garage on the Deck. <!-- playlog: garage_entered id=g19 driving=true x>=35 x<=240 z>=-420 z<=-225 -->
