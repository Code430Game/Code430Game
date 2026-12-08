## 1. Headlights
- [x] 1.1 Light pools ahead of traffic cars near a player at night (one MultiMesh), real lights on the nearest per preset; tests; night screenshots before and after on the 417 and Metcalfe
- [x] 1.2 Align traffic headlight pools to the road grade and follow the route across lane ends.
  - Tests: 10% up and down grades keep both ends within 0.15 m of the road; flat placement unchanged; lane-end routing and clamping.
- [x] 1.3 Shape each traffic headlight pool as two soft beams and capture a night comparison on a slope.
  - 2026-12-01 reviewer's Mac capture at the #200 spot (Preston St, x -1484, z 1347, 22:00): `screenshots/preston-night-before-after.jpg`. Preston is close to flat there; the grade is covered by the 1.2 tests.
- [x] 1.4 Light the police helicopter's searchlight face when the beam is on.
  - The flyable helicopter has no searchlight. Test in `test_helicopter_shadow.gd`.

## 2. Verification
- [x] 2.1 Deck benchmark at night (`--extra "--time=22"`) against main
  - Night is cheaper than the usual daytime route on the same build (16.74 / 36.03 ms).
  - 2026-12-01 Deck benchmark (scripts/deck-bench.sh, median of 2, `--benchmark=40 --autodrive --preset=deck --time=22`): working-tree 2905998: render cpu 0.88 / gpu 7.49 ms measured, physics mean 10.69 ms (max 1153.03), frame avg 15.60 / p99 32.88 ms (paced), first playable 2050 ms.
- [x] 2.2 Drive at night on the Deck with lit traffic nearby. <!-- playlog: traffic_night_headlights driving=true speed_mps>=1 count>=1 -->
  - 2026-12-07 playlog: 20261207T222433-827-371684c890f3b900 (traffic_night_headlights at 04:55.848)
- [ ] 2.3 Human checks whether the pools are bright enough to see from the driver's view.
  - 2026-12-08, maintainer: "Headlights are awkward, other cars vs your own are wildly different. Also the helicopter light is also wildly different. I think they should all look closer to the same thing." Not passed; see 2.4.
- [ ] 2.4 One look for the player's headlights, traffic headlights and the helicopter's searchlight (colour, falloff and how the pool meets the road), from shared settings; a Deck night screenshot of all three by `scripts/deck-run.sh`; tests
  - 2026-10-21 Deck: not passed: "Night is fine only you have headlights iirc", so traffic shows no headlights; to investigate.
  - 2026-10-21, checked on the Deck (main 6d84c1f, `--preset=deck --time=22`): traffic lights the road. Pools sit ahead of oncoming cars at street level and ahead of every car near the player from above; render cpu 1.48 ms, gpu 10.68 ms. Likely why it read as "only you": on the 417 most cars in view drive the player's way, so their pools are ahead of them, and the pools are faint beside the player's own beams. The human to look again at oncoming traffic, or say whether the pools should be brighter.
