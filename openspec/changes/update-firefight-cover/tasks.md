## 1. Line of fire and misses
- [x] 1.1 Police fire only with a clear line of sight and no officer in the line; tests (an officer behind a wall holds fire; in a corridor only the front officer fires)
- [x] 1.2 Hit chance by distance and the target's crossing speed for gang and police; misses flash, sound and puff but do no damage; config; tests (hit rate near and far, standing and running, from a fixed seed)
- [x] 1.3 Measure: time from first hit to down for a player standing in the open against a gritty crew, and the share of shots that can be fired from a crew chasing into a corridor; numbers in this task
  - 2026-12-07 headless, gritty crew of six, player standing in the open 12 m away, mean of five seeds: down 5.3 s after the attack starts both before and after misses. About a third of the crew (and the leader) carry guns; the rest rush in with knives, and melee never misses. Guns alone: 5.1 s before, 5.6 s after. Running is the way out: the player sprints at 6 m/s against the crew's 4 m/s, and a runner crossing a shooter's view at 12 m is hit at 0.33 against 0.57 standing. In a single-file corridor only the front officer fires (`test_down_an_alley_only_the_front_officer_fires`).

## 2. The proving ground's turf block
- [x] 2.1 Generator: buildings around the turf block's edges, two service alleys through it, a strip mall of three fast-food style buildings facing a parking lot, a pocket park with trees; tests
  - 2026-12-07 `build_turf_block`: Cross Alley and Back Alley quarter the block; five-storey flats north-west; three fast-food places on Park Road, a strip on 9 Lane and Cross Plaza Lot between, reached from the alley; Turf Park with eight trees south-west; two three-storey flats and the corner store south-east. The generator now also writes `storefronts.json` (the proving ground had none): 208 mapped and 132 filler bays, one sign per fast-food front; ties between two faces or bays now go to the lower index after rounding to the millimetre, so Linux and macOS give the same bays (CI on Linux had swapped shops between bays). `test_the_turf_block_is_built_up_with_alleys_fast_food_a_lot_and_a_park`.
- [x] 2.2 Regenerate `packs/proving-ground` (byte-for-byte check updated); the crew spawns and patrols in the new block (`test_gang_in_play.gd` passes)
  - 2026-12-07 regenerated; the junction outline fixture refreshed for the alleys' junctions; `scripts/ci-local.sh` exit 0 (595 Python, 948 Godot tests)
- [x] 2.3 Mac screenshots of the block from above and from an alley
  - 2026-12-07 from above (the player spawned in the turf so the small buildings are in the near detail), down Cross Alley, and the fast food from Park Road; in the PR

## 3. Stray shots and aim
- [x] 3.1 `WorldOccupancy.query_segment`: people and vehicles along a line, nearest first; tests
  - 2026-12-07 cells near the line (centre within the radius plus half a diagonal), persons by distance to the line, boxes by a slab test in the box's frame, sorted by distance along it. The friend-in-the-line check stays on each side's own list. `test_query_segment_finds_people_and_boxes_along_a_line_nearest_first`.
- [x] 3.2 Stray shots: a miss carries on along its line to the weapon's range and hits the first pedestrian (knock-down, ambulance, flee), vehicle (bullet damage), wall (mark) or member of the other side (crossfire); tests for each
  - 2026-12-07 `StrayShots` (police and gang misses go through it; the testbed wires it): a physics ray on the world layer caps the path at a wall; the grid finds the first walker, car, emergency vehicle or member of the other side within 0.25 m of the path at a height they occupy. A walker is knocked down (the `downed` signal calls the ambulance) or painted in a non-lethal tone, and the people around flee; cars take the impact's vehicle damage; an officer hit by a gang stray turns the police on that member. Tests: a walker behind the player goes down, a car behind takes damage, a gang stray on an officer makes the shooter the police's gang target.
- [x] 3.3 Aim settling for officers and members (poor on a new line, better while it holds, set back by crossing speed and a lost line) with per-shooter skill (officer, member, leader); replaces the crossing-speed divisor; tests
  - 2026-12-07 `ShotOdds.settled`: a line held since the shooter's first shot settles over `settle_s` (1.5 s) divided by skill, less 0.12 for each m/s the player crosses the view; a shot that finds no line starts it over. The hit chance scales from 0.4 of the distance chance (unsettled) to all of it, times skill (officer 1.0, member 0.85, leader 1.0). Tests on settling, the reset and skill.
- [x] 3.4 The player's aim: spread while moving, tightening while still, a settled still player as true as today; reticle shows it; tests
  - 2026-12-07 `Shooter.aim_settle`: settles over 0.5 s while under 0.5 m/s, set back 0.6 per m/s moving; up to 4 degrees of extra spread unsettled, none settled; the reticle opens up to 2.2 times its size. `test_the_players_aim_spreads_on_the_move_and_settles_when_still`.

## 4. Verification
- [ ] 4.1 `scripts/ci-local.sh` passes; Deck benchmark in the turf against main
- [ ] 4.2 **Stop: the human fights the gang and the police on the Deck, escapes down an alley and by car, and says whether it plays right**
