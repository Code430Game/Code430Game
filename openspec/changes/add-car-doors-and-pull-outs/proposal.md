# Change: Car doors, and pulling people out of cars

**Status: proposed 2026-12-09 (human, after a Deck session where officers "blink" into their
cars: they should come after the player, pull them out of the car, and get back in through an
open door; the same is needed for stealing a car with someone in it).**

## Why
Getting in and out of cars has no in-between today:
- **The player** is in the car or beside it within half a second; no door opens.
- **Taking a traffic car** swaps it for a drivable one with no driver: traffic draws no one
  inside, so there is no one to pull out.
- **Officers** stop chasing as soon as the player drives faster than 8 km/h, walk to their own
  car's door and are removed there. When anything blocks the way for 2.5 s they are removed
  wherever they stand. On the Deck this reads as officers blinking into their cars, and it
  makes them almost impossible to run down.

The car bodies have no separate doors (each model is one `Body` mesh plus four wheels) and
characters have no recorded animations (`CharacterRig` poses its bones in code: the walk, aim,
kick and hit poses), so the doors and the moves both have to be built.

## What Changes
- **Doors that open.** Every car body gets its front doors as their own parts, hinged at the
  front edge, built with the body (the procedural body profile and the catalogue models). A
  door swings open and shut over a configured time, and an open door is solid.
- **Getting in and out through the door.** New poses on `CharacterRig`, built in code like the
  existing ones: reach for the handle, open the door, step in and sit, close it; and the reverse
  to get out. Someone driving is drawn seated at the wheel. The player's entry and exit play
  these (about a second each), so the 0.5 s entry becomes the length of the move.
- **Drivers you can see.** Traffic, police and gang cars near a player show their driver seated
  inside.
- **Pulling someone out.** At the driver's door of a stopped or slow car (configured, e.g. under
  8 km/h), interact opens the door and pulls the driver out, then the taker gets in. What
  happens to the driver follows the tone: they stumble out and run in clean; in gritty and
  dystopia they can also fall or fight back. Taking an occupied traffic car becomes this. A car
  that speeds up before the pull finishes gets away.
- **Officers come after a driving player.** Officers on foot keep chasing while the player is
  within a configured range, even in a car. When the player's car is stopped or slow beside
  them, an officer runs to its driver's door and pulls the player out, which starts the arrest
  countdown (the net in clean). Driving away before the pull finishes escapes it. They head back
  to their own car only once the player has driven out of range.
- **Police driving follows the tone.** Today a police car within direct range aims straight at
  the player and, at two stars or more, drives at up to 70 km/h to ram and box in, braking only
  within 7 m: against a player on foot it can't stop and runs them down. In clean and gritty a
  car closing on a player on foot slows with distance and stops short of them, beside rather than
  on them, and the officers get out. In dystopia it keeps driving at them (the human likes it
  there). Ramming and boxing in a driving player stay in every tone.
- **Officers get in through the door.** An officer returning to their car opens the door, gets
  in and closes it before the car drives off. Being removed on the spot stays only as a last
  resort when no player can see them (off-screen and farther than a configured distance).
- **Struck mid-move:** someone half in or out of a car can still be hit by another car or shot,
  as anyone on foot can.
- **Play log:** `car_entered`, `pulled_out` (who took the car, from whom, outcome) and
  `officer_boarded`.
- **Passengers** (added 2026-12-11, human: "we will have passengers being removed"): some traffic
  cars carry a passenger in the front seat. When the car is taken, the passenger is pulled out
  through the passenger door, or gets out and flees, as the tone allows.

## Not in this change
- Gang members pulling the player out (the same move; it can follow once this exists).
- Players riding together in co-op, and rear seats.
- Shared police in co-op (add-coop-multiplayer 6.1): each peer's officers pull out only that
  peer's player until the police are shared.
- Recorded animation clips. The poses are built in code like the others. Since 2026-12-11,
  `add-character-animations` brings in a CC0 library and paired moves (two people in step at a
  door). The pull-outs (3.1, 3.4, 4.2) build on those paired moves once they exist.

## Impact
- Affected specs:
  - vehicles: ADDED Car Doors.
  - player-character: MODIFIED Vehicle Entry And Exit; ADDED Pulling A Driver Out.
  - traffic: MODIFIED Taking A Traffic Car; ADDED Visible Drivers.
  - police: ADDED Officers Pull The Player Out; ADDED Officers Return Through The Door; ADDED
    Police Driving Follows The Tone.
- Affected code: the car body builder and the catalogue models (doors as parts), `CharacterRig`
  (door and seated poses), `player.gd` (entry, exit, pull-out),
  `game/world/traffic/` (drivers, occupied takes), `police_manager.gd` (chasing a driving player,
  pulling out, boarding through the door), `play_testbed.gd` (crimes and play log), the configs,
  `events.json` and the report schema.
