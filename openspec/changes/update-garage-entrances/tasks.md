## 1. Measure
- [ ] 1.1 `game/tests/test_garage_entrances.gd` with checks (a) to (d) over the three Ottawa packs (design 1); print every failure with garage id, ramp, check and x, y, z.
- [ ] 1.2 Run it on main and record the counts per check in the PR. The 2026-12-01 Deck places (Glebe g2 at x 750 to 764, z 2357 to 2369; x 124, z 105; the NAC at x 64, z -398) must be in the list. If not, fix the test first.

## 2. Routing and facades
- [ ] 2.1 `garages.py`: score the straight ramp against building footprints while its drop is under 2.5 m; try ±45° turns in 10° steps toward the footprint and grades up to `ramp_grade_max` 0.20; mark facade entrances (design 2). Python tests on fixtures: a building across the straight ramp (turns), an entrance on a facade (marked), an open lot (unchanged).
- [ ] 2.2 Facade openings in the building's wall collision and mesh across the corridor up to the portal header (design 3); tests.

## 3. Portal, terrain and seal
- [ ] 3.1 Portal placed where the ramp and the hole actually start (design 4); tests.
- [ ] 3.2 Entrance apron and wall height where the ground stands above the walls (design 5); tests.
- [ ] 3.3 The ramp's foot sealed into the level: wall opening, walls continued, ceiling over the last stretch (design 6); tests.

## 4. Packs and checks
- [ ] 4.1 Re-export the three Ottawa packs; bump the chunk generator version; `test_garage_reach.gd` still passes.
- [ ] 4.2 `test_garage_entrances.gd` passes, or each remaining entrance is listed in the test with a reason, and in the PR.
- [ ] 4.3 `scripts/ci-local.sh` exits 0; `openspec validate update-garage-entrances --strict`.
- [ ] 4.4 Mac screenshots of the five Deck places, before and after, from the same spot (`--spawn=x,y,z`).

## 5. Deck
- [ ] 5.1 **Stop: the human drives into Glebe g2 (both entrances), the NAC and two others on the Deck.**
