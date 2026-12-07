## 1. Dodging
- [x] 1.1 Pedestrians: threats (moving player vehicles) set each frame; a walker in a threat's path within its look-ahead dodges sideways away from the line, looks at the car, then returns to its path; config; tests

## 2. Police
- [x] 2.1 `run_down` crime (1 star) for a player vehicle hitting a pedestrian; `wanted_level` events carry the crime; tests

## 3. Verification
- [x] 3.1 Deck benchmark against main. 2026-12-07, Deck, autodrive down Bank Street at 14:00, 150 s, two runs each (medians): frame avg 15.99 → 15.66 ms, p99 25.95 → 27.78 ms, render CPU 1.95 → 1.84 ms, GPU 12.03 → 11.48 ms, physics 11.95 → 11.18 ms (e48a028 against main c3f9385). No measurable cost.
- [x] 3.2 Human drives a busy street on the Deck: walkers get out of the way, a brush is one star — 2026-12-07, Deck build aa638b4: human confirms walkers dodge; play log shows each run-down at 1 star (crime "run_down"), decaying to 0; one 3-star burst was three separate walkers hit within a second
