## 0. Discussion
- [ ] 0.1 The human reads the proposal and storyboard and answers the open questions in `design.md`
- [ ] 0.2 The human approves the proposal (or asks for changes)

## 1. Scenarios
- [x] 1.1 `scenario.schema.v1.json` (spot, seed, time, weather, styles, actors, actions, camera, stills); README; a validator test
- [ ] 1.2 `game/core/scenario/`: loader and action runner (walk_to, drive_route, enter_vehicle, exit_vehicle, shoot_at, crouch, wanted, set_style, set_time, set_weather, spawn, start_mission, radio_skip, fly_route (a helicopter placed in the air, flying a path), wait, until; each step names player 1 or player 2); tests per action
      (in: wait, until, set_style, set_time, place, fly_route, drive_route, radio, wanted, enter/exit_vehicle, still; to do: walk_to, shoot_at, crouch, spawn, start_mission, set_weather, player 2)
- [ ] 1.3 Camera track (keys with smooth interpolation, follow, orbit); tests
      (in: keys, follow, look_at, smooth/linear; to do: orbit, depth of field)
- [x] 1.4 `scenario_player.tscn`: plays a scenario once per style, saves marked stills, quits; works with `--write-movie`; test

## 2. The first cut (shots that work today)
- [x] 2.1 `trailer/cast.json` and the automatic pick for every version (seeded by version, one male and one female, no outfit or hair colour shared with the last two versions, no skin tone shared with the last one); the render refuses a cast without one male and one female
- [ ] 2.2 Scenarios: the intro (aerial, skyline, street pan with a car and walkers; each radio station skip changes the style; the last skip lands on Redline FM), the bust in three styles, the end card
- [ ] 2.3 Voice: a local text-to-speech model with a commercial-use licence (licence checked and recorded); the voice script; samples for the human
- [x] 2.4 Music: Redline's trailer mix (`synth3`) and its beat times, in the `Code430Game/music` repo
- [ ] 2.5 `trailer/edit.json` and `scripts/trailer.sh` (render what's missing, ffmpeg cut on the beats, captions, voice); the clean-only cut
- [ ] 2.6 Comparison stills script (styles side by side; this release beside the last)
- [ ] 2.7 **Stop: the human watches the first cut, the clean cut and the stills**

## 3. Splash
- [ ] 3.1 `splash_card.gd`: optional darkened background frame; `render-splash.sh`; test
- [ ] 3.2 **Stop: the human sees the new splash on the Deck**

## 4. Release flow
- [ ] 4.1 `docs/releasing.md`: render the trailer and stills on the tagged build, attach them to the draft release before publishing; README poster frame
- [ ] 4.2 v0.5.0 (The Bone) is cut once the first trailer is approved, and ships with it

## 5. The mission (each part when its feature lands)
- [x] 5.1 The Bone ships (`add-story-pack`, with the Alley Cats, their turf, the dog and the cats)
- [ ] 5.2 Scenarios: the job, the grab, the bust and the getaway in three styles, `until story_complete`; into the edit list
