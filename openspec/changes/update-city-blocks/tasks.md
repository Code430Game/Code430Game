## 1. Build
- [x] 1.1 Inlet streets, city buildings and city lots as data in `roads.json`
- [x] 1.2 Rows west of the loop: shops on the avenues, flats on the long sides
- [x] 1.3 Access lanes, the station side, shops that open on their address's street
- [x] 1.3b Sidewalks round downtown's blocks, crosswalks at the lights
- [x] 1.3c One building line downtown (10 m from the middle of every street), rows without gaps, the sidewalk right up to it; sidewalks round the inlet streets (audit after the human's "still seems like its missing sidewalks"; 107 buildings stood 0.8 m on the sidewalk)
- [x] 1.3d Test: every car and truck in the catalogue can turn round in every inlet street (at most 3 moves for a car, 5 for a truck)
- [x] 1.4 Tests: the inlet has shops on both sides and a lot; every lot has a way in and holds no building; no hollow block west of the loop
- [x] 1.5 Regenerate the pack; full local CI

## 2. Check
- [x] 2.1 Pictures of the inlet and the blocks in the game
- [x] 2.2 Deck benchmark (2026-12-31, commit 9a5d93c, loop 240 s, median of 2: avg 14.59, p99 24.17 ms, cpu 2.50, gpu 12.62, physics 9.96 ms; before 1.3c); again on 5774795, with 1.3c: avg 14.70, p99 24.57 ms
- [x] 2.3 Deck look by the human (2026-12-31: yes, merge it)
