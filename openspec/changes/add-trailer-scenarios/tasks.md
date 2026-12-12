## 0. Discussion
- [ ] 0.1 The human reads the proposal and storyboard and answers the open questions in `design.md`
- [ ] 0.2 The human approves the proposal (or asks for changes)

## 1. Scenarios
- [ ] 1.1 `scenario.schema.v1.json` (spot, seed, time, weather, styles, actors, actions, camera, stills); README; a validator test
- [ ] 1.2 `game/core/scenario/`: loader and action runner (walk_to, drive_route, enter_vehicle, exit_vehicle, shoot_at, crouch, wanted, set_style, set_time, set_weather, spawn, wait, until); tests per action
- [ ] 1.3 Camera track (keys with smooth interpolation, follow, orbit); tests
- [ ] 1.4 `scenario_player.tscn`: plays a scenario once per style, saves marked stills, quits; works with `--write-movie`; test

## 2. The first cut (shots that work today)
- [ ] 2.1 Character preset for the player in every scene
- [ ] 2.2 Scenarios: aerial, street pan, police swarm, ambulance, end card
- [ ] 2.3 `trailer/edit.json` and `scripts/trailer.sh` (render what's missing, ffmpeg cut with wipes and text cards)
- [ ] 2.4 Comparison stills script (styles side by side; this release beside the last)
- [ ] 2.5 **Stop: the human watches the first cut and the stills**

## 3. Splash
- [ ] 3.1 `splash_card.gd`: optional darkened background frame; `render-splash.sh`; test
- [ ] 3.2 **Stop: the human sees the new splash on the Deck**

## 4. Release flow
- [ ] 4.1 `docs/releasing.md`: render the trailer and stills, attach them to the draft release; README poster frame

## 5. Later shots (each when its feature lands)
- [ ] 5.1 Clean: the dog (needs an animal model and behaviour)
- [ ] 5.2 Gritty: the bank job (needs a bank interior)
- [ ] 5.3 Dystopia: the graffiti on the Ministry board (needs `update-dystopia-style`)
- [ ] 5.4 Gritty: the gang corner (needs gang turf on the Ottawa map)
