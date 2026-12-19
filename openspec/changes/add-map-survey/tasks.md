## 1. Output
- [ ] 1.1 `SurveyHits`: append a hit (type, x, y, z, edge/path id and name, value, t, pass) to `hits.jsonl`
- [ ] 1.2 `tools/survey`: merge hits within 5 m by type into spots, rank, write `summary.json` and `summary.md`; `diff` against the last run of the pack
- [ ] 1.3 Tests (pytest): merging, ranking, diff matching

## 2. Geometry pass
- [ ] 2.1 Sidewalk ends with no walkable surface within 0.5 m
- [ ] 2.2 Height steps at joins between surfaces (car: `small_bump_m`; walker: 0.15 m)
- [ ] 2.3 Cycle-lane ends against the junction and the roadway beside them
- [ ] 2.4 Terrain bumps: ground every 0.5 m along roads, lanes and sidewalks
- [ ] 2.5 Holes: downward rays over roads and sidewalks that hit nothing
- [ ] 2.6 Fold in `--junction-report` and `EdgeDropReport` rows
- [ ] 2.7 Tests on the proving ground: a planted gap, step, lane-end step and hole are each found; a clean stretch reports nothing

## 3. Drive pass
- [ ] 3.1 Edge order (nearest undriven, teleport beyond 300 m); cycle lanes driven on their strip
- [ ] 3.2 Hits: stuck, damage (amount, what was struck), jolt, flip, off road, below ground; recover onto the next edge
- [ ] 3.3 Time scale: the same hits at 1x and the chosen speed on one district; fix that speed
- [ ] 3.4 Test on the proving ground: a planted kerb on a lane end gives a damage hit there

## 4. Walk pass
- [ ] 4.1 Walk the sidewalk and path network; hits: drop, step too high, stuck, fall
- [ ] 4.2 Test: a planted sidewalk gap gives a hit

## 5. In the game
- [ ] 5.1 `--survey=<summary.json>`, else the newest run for the pack (Tester options)
- [ ] 5.2 Map legend: a Map problems kind, one place per spot, Go to warps
- [ ] 5.3 Coloured markers in the world and pins on the map, by type
- [ ] 5.4 Tests: the kind appears only with Tester options; Go to moves the player to the spot

## 6. Runs
- [ ] 6.1 `scripts/map-survey.sh <pack> [--passes …]`
- [ ] 6.2 Survey Centretown, the Glebe and Hintonburg; post the summaries in the PR
- [ ] 6.3 `scripts/ci-local.sh` passes
- [ ] 6.4 Deck: load a summary, warp to three spots, confirm each is a real fault (one a bike lane at a junction)
