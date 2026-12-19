## 1. Leash and losing the player
- [ ] 1.1 `leash_m` (50), `lose_s`, `car_lose_s`, `car_leash_m` in `faction_config.json`, overridable per faction; `LOSE_S` becomes `lose_s`
- [ ] 1.2 A member on foot stops at `leash_m` past the turf edge, faces the player, then walks back
- [ ] 1.3 The heat car returns to the turf after `car_lose_s` without sight of the player or beyond `car_leash_m`
- [ ] 1.4 Heat holds while a member or the car sees the player; drains only once none does and the player is out of the turf
- [ ] 1.5 Tests: members stop at the leash; the crew gives up after `lose_s` out of sight; a fleeing crew stops chasing; the car gives up on lost sight and past its leash; heat holds while the car sees the player; per-faction overrides

## 2. Feedback
- [ ] 2.1 HUD: "Lose <crew>" while a crew chases (the mission's escape text when it has one); "You lost them" when it gives up
- [ ] 2.2 Test: the message shows and clears
- [ ] 2.3 The Bone's `factions.v0.json` sets `car_leash_m` 120 for the Alley Cats

## 3. Checks
- [ ] 3.1 `scripts/ci-local.sh` passes
- [ ] 3.2 Deck: grab the bone in each tone, run, and lose the crew on foot and the car
