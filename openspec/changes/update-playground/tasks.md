## 1. The map (one PR; the human wants it built in one go)
- [x] 1.1 Level ground, map 200 m deeper, river below its banks everywhere
- [x] 1.2 Streets from `roads.json`; the lap with its S-turn and wider roundabout; import clean
- [x] 1.3 Trumpet, cloverleaf, city diamond; grades and clearances checked after import
- [x] 1.4 The Cross Park ring, South Parade, the waterfront, Terrace Avenue and the west blocks
- [x] 1.5 Rail strip, station sites, Railway Crescent; the old rail stub out
- [x] 1.6 The car tunnel, the pedestrian underpass, one of each garage kind
- [x] 1.7 Signals on wide, one-way, skewed and narrowing approaches
- [x] 1.8 Buildings and trees from the frontage list; built frontage per area measured before and after
- [x] 1.9 Tests: every road reaches every other; no dead ends but parking and turning circles; every interchange leaves and joins both carriageways; the ring's direction; the lap closed, crossing itself once, over the river, through the roundabout; the rail and jump strips clear; block size and built frontage per area; the feature checklist
- [x] 1.10 Autodrive the lap, every ramp and the outer circuit on the Mac with no falls or bumps; screenshots of each area
- [x] 1.11 Deck loop benchmark against main; trim Loom and Wharf Avenue first if it is slower than the budget
  - 2026-12-28 Deck, `deck` preset, first 240 s of the loop, medians of 2 runs, main -> this branch: frame 14.64 -> 14.93 ms, p99 23.45 -> 26.76 ms (runs 29.20 and 24.32), GPU 12.85 -> 13.02 ms, first play 4.1 -> 5.2 s. Inside the 25 ms target; nothing trimmed
  - With the street lights, traffic lights and facades merged in: frame 14.74 ms, p99 25.83 ms, first play 4.4 s
- [x] 1.12 **Stop: the human drives it on the Deck**
  - 2026-12-29: highway, roundabout, ring road and tunnel driven. Ground hung into the tunnel in two places (fixed). Blocks still have empty middles: section 1b

## 1b. Fill the blocks (own PR)
- [x] 1b.1 A lane with buildings either side through each hollow block of downtown residential; suburb blocks laid out as Ottawa's are (two rows back to back, a few shallow, wide lots at the ends); seven small parks in the suburbs
- [ ] 1b.1a Car parks and the market under and beside the raised highway
- [x] 1b.2 Share of land left empty before and after, and the Deck loop benchmark
  - 2026-12-29, open ground more than 20 m wide: downtown residential 41 % -> 20 %, suburbs 46 % -> 57 % (parks and back yards)
  - Deck, `deck` preset, first 240 s of the loop, medians of 2 runs, before -> after: frame 14.74 -> 14.98 ms, p99 25.83 -> 26.92 ms (runs 28.81 and 25.03), first play 4.4 -> 4.3 s

## 2. Tests (second PR)
- [ ] 2.1 List the suites that load a real map as moving, staying or splitting, with the reason
- [ ] 2.2 `# ci: real map`, `run-game-tests.py --maps`, and when `ci-local.sh` and GitHub ask for it; nightly and release runs always do
- [ ] 2.3 Move the generic suites with their assertions unchanged; record CI time before and after
- [ ] 2.4 CONTRIBUTING.md: which map a new test should use
