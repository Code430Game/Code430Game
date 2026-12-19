## 1. Output
- [x] 1.1 `SurveyHits`: append a hit (type, x, y, z, edge/path id and name, value, t, pass) to `hits.jsonl`
- [x] 1.2 `tools/survey`: merge hits within 5 m by type into spots, rank, write `summary.json` and `summary.md`; `diff` against the last run of the pack
- [x] 1.3 Tests (pytest): merging, ranking, diff matching

## 2. Geometry pass
- [x] 2.1 Sidewalk ends with no walkable surface within 0.5 m
- [x] 2.2 Height steps at joins between surfaces (car: `small_bump_m`; walker: 0.15 m)
- [x] 2.3 Cycle-lane ends against the junction and the roadway beside them
- [x] 2.4 Terrain bumps: ground every 0.5 m along roads, lanes and sidewalks
- [x] 2.5 Holes: downward rays over roads and sidewalks that hit nothing
- [x] 2.6 Fold in `--junction-report` and `EdgeDropReport` rows
- [x] 2.7 Tests: a gap, step, lane-end ledge, hole and obstacle are each found on crafted lines and walks; a clean stretch reports nothing; a run on the proving ground's 5 Lane junction is well formed

## 3. Drive pass
- [ ] 3.1 Edge order (nearest undriven, teleport beyond 300 m); cycle lanes driven on their strip
- [ ] 3.2 Hits: stuck, damage (amount, what was struck), jolt, flip, off road, below ground; recover onto the next edge
- [ ] 3.3 Time scale: the same hits at 1x and the chosen speed on one district; fix that speed
- [ ] 3.4 Test on the proving ground: a planted kerb on a lane end gives a damage hit there

## 4. Walk pass
- [ ] 4.1 Walk the sidewalk and path network; hits: drop, step too high, stuck, fall
- [ ] 4.2 Test: a planted sidewalk gap gives a hit

## 5. In the game
- [x] 5.1 `--survey=<summary.json>`, else the newest run for the pack (Tester options)
- [x] 5.2 Map legend: a Map problems kind, one place per spot, Go to warps
- [x] 5.3 Coloured markers in the world and pins on the map, by type
- [x] 5.4 Tests: spots become legend places in three kinds (stops play, damage, rough) with markers; a summary file loads. (The kinds are only added with Tester options on at load.)

## 6. Runs
- [x] 6.1 `scripts/map-survey.sh <pack> [--near x,z,radius]` (choosing passes comes with the drive and walk passes)
- [ ] 6.2 Survey Centretown, the Glebe and Hintonburg; post the summaries in the PR
- [ ] 6.3 `scripts/ci-local.sh` passes
- [ ] 6.4 Deck: load a summary, warp to three spots, confirm each is a real fault (one a bike lane at a junction)

## Notes from the first run (2026-12-19)
- Geometry pass: Centretown 3 min, the Glebe 2, Hintonburg 1, on the Mac.
- Screenshots of nine top spots: most were real (a void beside a curb at an Albert Street crossing, a sidewalk over a garage ramp cut on Metcalfe, a guard rail inside Rue Garneau, terrain over Boulevard Maisonneuve in an underpass, a garage ramp ledge).
- Cycleways split into **bike lanes** (60% of the way within 3 m of a road's edge: checked as car lines) and **bike paths** (checked as walks). Centretown: 240 lanes, 181 paths. Most road-side lanes sit at curb height (+0.12 m) and overlap the road ribbon: a fix of its own (fix/bike-lanes-flush).
- The wheel-trap report's drops under 0.5 m are left out (hundreds, mostly parking lots).
- Sections 3 and 4 (drive and walk passes) follow in a second PR.
