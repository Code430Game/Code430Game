## 0. Stage 1: the mechanism on one empty shop (one PR)
- [x] 0.1 `tools/proving_ground/layout.py`: one building beside the turf block tagged `shop=vacant`; inputs and `packs/proving-ground/` regenerated; `test_proving_ground.py` and `test_proving_ground_pack.py` assert at least one `vacant` bay; the pack lock updated if the pack is listed
  - The Park Road shop is `w22517.0`, with vacant bay `w22517.0/3/0` from `[712.95, 389.74]` to `[721.96, 389.74]`. The proving ground has no entry in `packs.lock.json`.
  - Both proving ground test files and the storefront and region importer tests passed (48 tests). The offline regeneration check matched.
- [x] 0.2 `game/world/interiors/interior_doors.gd`: doors from a pack's vacant bays (seeded share from `interiors_config.json`, at least one when any exist), at the middle of the bay face, facing the street; tests (the proving ground has a door; the same pack gives the same doors twice; a pack with no vacant bay has none)
- [x] 0.3 `interior_loader.gd`: enter builds the room below the map and moves the player in; leave frees it and returns the player outside the door, facing the street; one loaded at a time; tests (enter then leave ends within 2 m of the door, on the ground, outside the building)
- [x] 0.4 The prompt and the fade in `play_testbed.gd` and `player.gd`: "enter" and "leave" by controller or keyboard, the vehicle prompt wins, no prompt while driving, netted or with another peer in the session; tests
- [x] 0.5 `kits/back_room.gd`: floor, walls, ceiling, counter, shelving, crates, exit door; collision; the light per preset; tests on bounds, the exit's position and a closed shell
- [x] 0.6 `--interior=back_room` and `--spawn-at-door`; play-log event `interior_entered`; tests
- [x] 0.6a Visible framed street doors below the For Lease signs and matching room exits; hide the minimap and position readout indoors; add the exit view to the capture script; tests
  - 2026-12-08 maintainer: "Lets have codex do the doors and hiding the minimap too".
- [x] 0.7 `scripts/ci-local.sh --quiet`; Mac screenshots (the For Lease front with the prompt, the room from the door); Deck benchmark on the proving ground against main
  - 2026-12-08: `scripts/ci-local.sh --quiet` passes on the Mac (all seven steps). Mac screenshots in `screenshots/` from `scripts/capture-interiors.sh --mute`. Deck benchmark still to run.
  - 2026-12-08 Deck benchmark (scripts/deck-bench.sh, median of 2, `--benchmark=40 --autodrive --preset=deck --pack=code430.proving-ground`): main b24e744: render cpu 1.16 / gpu 9.84 ms measured, physics mean 11.39 ms (max 24.32), frame avg 11.46 / p99 23.77 ms (paced), first playable 820 ms; bca4413 bca4413: render cpu 1.17 / gpu 10.09 ms measured, physics mean 11.60 ms (max 26.84), frame avg 11.87 / p99 24.85 ms (paced), first playable 629 ms.
- [x] 0.8 **Stop: the human enters and leaves the back room on the proving ground and says whether the fade and the room read right**
  - Maintainer, 2026-12-08 (Deck, proving ground): "The room was fine". Two things found in the same session and fixed: "There were like 100 people on the small sidewalk strip in front of the shop" (walkers spawned on the 4 m walk to the door, which joins no other path; nobody spawns on a short isolated path now) and "it's also easy to see through the wall with the camera. So I think a black blind needs to be added" (a black box around the room). After the fixed build: "done it's fine".

## 1. Doors
- [ ] 1.1 Door positions on storefront faces and apartment main doors (importer, from storefronts and building entrances), plus `overrides.json` doors; schema; tests; packs re-exported
- [ ] 1.2 The stage 1 prompt, fade and loader serve every door from 1.1 (the kit picked by the door's category); tests

## 2. Interiors
- [ ] 2.1 Kits by category (convenience, fast food, bar, apartment lobby and unit, office, warehouse) from the art kit; collision; lighting; tests on each kit's bounds and exits
- [ ] 2.2 Walk-in buildings: doorway cut, ground floor, interior walls and dressing in place; chosen by override or story pack; tests
- [ ] 2.3 People inside: a clerk and customers; flee and report; tests

## 3. Play
- [ ] 3.1 Police lose sight of a player who enters unseen; officers who saw them follow; tests
- [ ] 3.2 Interior ids for missions; the mission schema gains interior targets (with add-story-pack); tests
- [ ] 3.3 Locked doors (with add-player-skills); tests
- [ ] 3.4 Co-op: the host's loaded interior is shared; tests
- [ ] 3.5 Mac screenshots of each kit

## 4. Verification
- [ ] 4.1 Deck benchmark entering and leaving interiors
- [ ] 4.2 **Stop: the human enters a shop, a bar and an apartment on the Deck, and walks into a walk-in building**

## 5. Levels (after section 2's kits; added 2026-12-08)
- [ ] 5.1 Levels in a kit: up to three (basement, full floor, part floor open to below), slabs with stair openings, stairs as visible steps over a ramp collider; the room's depth below ground allows for a basement; tests (the player walks from the lowest level to the highest and back, no level overlaps the world above)
- [ ] 5.2 The aim camera stays under the slab above and out of the stairs; tests
- [ ] 5.3 Officers, gang and the people inside path between levels; sight and shots cross an open void and stop at a slab; tests
- [ ] 5.4 The first kits with levels: a house (basement, ground, upper) and a club (dance floor, raised walk, balcony); a bungalow in two forms, one level or one level with a basement; the kit's level count never exceeds the building's storeys plus a basement, nor three; `--interior=<kit>` for each; tests
- [ ] 5.5 Mac screenshots of each level and of the balcony looking down; Deck benchmark inside the club with all three levels in view, both presets
- [ ] 5.6 **Stop: the human climbs the house from the basement to the top floor and looks down from the club's balcony on the Deck**
