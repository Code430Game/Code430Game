## 1. Headlights
- [x] 1.1 Light pools ahead of traffic cars near a player at night (one MultiMesh), real lights on the nearest per preset; tests; night screenshots before and after on the 417 and Metcalfe

## 2. Verification
- [x] 2.1 Deck benchmark at night (`--extra "--time=22"`) against main
  - Night is cheaper than the usual daytime route on the same build (16.74 / 36.03 ms).
  - 2026-12-01 Deck benchmark (scripts/deck-bench.sh, median of 2, `--benchmark=40 --autodrive --preset=deck --time=22`): working-tree 2905998: render cpu 0.88 / gpu 7.49 ms measured, physics mean 10.69 ms (max 1153.03), frame avg 15.60 / p99 32.88 ms (paced), first playable 2050 ms.
- [ ] 2.2 Human drives at night on the Deck
  - 2026-10-21 Deck: not passed: "Night is fine only you have headlights iirc", so traffic shows no headlights; to investigate.
  - 2026-10-21, checked on the Deck (main 6d84c1f, `--preset=deck --time=22`): traffic lights the road. Pools sit ahead of oncoming cars at street level and ahead of every car near the player from above; render cpu 1.48 ms, gpu 10.68 ms. Likely why it read as "only you": on the 417 most cars in view drive the player's way, so their pools are ahead of them, and the pools are faint beside the player's own beams. The human to look again at oncoming traffic, or say whether the pools should be brighter.
