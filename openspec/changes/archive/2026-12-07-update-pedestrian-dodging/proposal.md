# Change: Pedestrians dodge cars, and a run-down is one star

**Status: proposed 2026-12-07 from the human's Deck drive on Bank Street: "Its very easy to be chased by cops." "Running over people. They do not really avoid you so its easy to run them down."**

## Why
- Walkers ignore a car bearing down on them. Any touch above 1.5 m/s knocks one down, so
  clipping a kerb on a busy street floors someone.
- A car hit reports `assault_down` (2 stars): two cruisers at once. Downtown always has a
  witness within 30 m, so an accidental brush starts a full chase.
- The play log records the star change but not the crime, so "why are the police after me"
  has no answer in the log. Both chases in the 2026-12-07 log started at 2 stars with
  nothing logged before them.

## What Changes
- **Dodging.** A walking pedestrian whose position a moving player vehicle will pass close to
  within a short look-ahead steps or dives sideways away from the vehicle's line, off its
  path if need be, then looks at the car for a moment and walks back to the path. The
  look-ahead varies a little per walker, so a fast car aimed at someone can still hit them.
- **A run-down is one star.** A player vehicle striking a pedestrian reports a new crime,
  `run_down`, worth one star (still needing a witness).
- **The crime is logged.** The `wanted_level` play-log event names the crime that raised it.
- **Not in this change:** traffic cars dodging, walkers dodging on foot players, new
  animations (the dodge uses the run cycle).

## Impact
- Affected specs: `pedestrians` (ADDED: Dodging Vehicles), `police` (ADDED: Running Someone
  Down).
- Affected code: `pedestrian_manager.gd`, `pedestrian.gd`, `pedestrian_config.json`,
  `wanted.gd`, `police_config.json`, `play_testbed.gd` (threats, the new crime).
