## 1. Doors
- [x] 1.1 Front doors as their own hinged parts on the procedural body and the catalogue models;
      a door opens and closes over a configured time and is solid while open; tests
- [x] 1.2 Screenshots of each body class with its doors open (`vehicle_lineup --doors-open`)
- [x] 1.3 (The human, on the first door screenshots: "they could curl towards the back at the top")
      The door's rear edge follows the window frame, leaning back toward the top, instead of
      one straight vertical cut
- [x] 1.4 A cabin behind the openings (the kit models are shells): a dark floor, the driver's
      and passenger's seats, the back of the dashboard and a headliner, replacing the flat liner,
      shaped under the windscreen and narrower above the belt; a driver's seat position for the
      seated pose; tests
- [ ] 1.5 See-through side glass (glass as its own surface on every model, so a seated driver
      shows with the door shut); Deck check of the extra overdraw

## 2. Moves
- [x] 2.1 `CharacterRig` poses built in code (`CarMoves`, played by `CarMove`; the seat sits low and
      the floor a step below the sill so the tallest driver fits under every roof): reach, open, step in and sit, close; the reverse to
      get out; seated at the wheel; tests for the pose sequence and timing
- [x] 2.2 The player gets in and out through the door (about a second); exit is still refused
      above 5 m/s; tests
- [ ] 2.3 Drivers drawn seated in traffic, police and gang cars near a player (within the
      walkers' range); traffic stays one MultiMesh farther out

## 3. Pulling out
The pull-outs (3.1, 3.4, 4.2) use `add-character-animations` paired moves (its task 3.4): the
puller and the person pulled play matched one-shots, timed together and placed at the door.

- [ ] 3.1 Pull a driver out of a stopped or slow car; the car gets away if it speeds up first;
      the driver's reaction follows the tone; tests
- [ ] 3.2 Taking an occupied traffic car is a pull-out; parked cars stay empty; tests
- [ ] 3.3 Crimes: a pull-out is a theft where seen, as taking a car is today
- [ ] 3.4 Passengers (human, 2026-12-11): some traffic cars carry a front passenger, drawn
      seated as the driver is (after 2.3). Taking the car pulls them out at the passenger door,
      or they get out and flee, by tone; tests

## 4. Police
- [ ] 4.1 Officers on foot chase a driving player within range instead of returning at 8 km/h;
      they head back only once the player is out of range; tests
- [ ] 4.2 An officer pulls a stopped or slow player out; the arrest countdown (the net in clean)
      starts; driving away first escapes; tests
- [ ] 4.3 Officers get in through the door; removal on the spot only out of sight and range;
      tests
- [x] 4.4 Police driving follows the tone (built with update-gang-backup: `PursuitApproach`,
      `outcomes.pursuit` per tone): in clean and gritty a car closing on a player on foot
      slows with distance and stops short, beside them, and the officers get out; in dystopia it
      drives at them; ramming a driving player stays in every tone (a `run_down_on_foot` flag in
      the tone outcomes); tests
- [ ] 4.5 Play log events (`car_entered`, `pulled_out`, `officer_boarded`) in `events.json` and
      the report schema

## 5. Check
- [ ] 5.1 Screenshots in each tone; `scripts/ci-local.sh`; Deck build
- [ ] 5.2 **Stop: the human steals an occupied car, gets pulled out by officers, and runs
      officers down as they head back, on the Deck**
