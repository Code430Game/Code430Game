# Change: Cats don't drive; a granny drops them off

**Status: proposed 2026-12-13 (human: "Cats should not be able to drive cars! Haha. It would be
fun. Maybe they can have an old white-haired assistant that drops them off. (They cant join the
fight because it'd be too violent to beat up a grandma dropping off her cat gang)")**

## Why
The clean Alley Cats are cats (add-story-pack), but their crew still uses the faction car the
way a human crew does: at full heat the leader "drives" the hatchback at the player with two
riders, and a reserve with no door nearby rides the car in. A cat behind the wheel is wrong for
the clean style, and so is any fight around that car.

## What Changes
- **Animal crews never drive.** No cat is ever the driver of a car.
- **A granny drives their car.** An animal crew's car (the heat car and the reserve car) is
  driven by an elderly, white-haired woman, an ordinary person in a cardigan, set in the
  faction's variant data. She comes in from a road out of sight like any gang car, stops near
  the player, and the cats hop out.
- **She never joins in.** She stays in the car, drives off out of sight and is gone; she does
  not park and wait. She is not a target: no crew, cop or player hit marks her, and the player
  can't pull her out of the car. Her car is an ordinary car otherwise (it can be bumped).
- **Everything else stays.** Heat, reserves, cat-flap arrivals from a door, and the turf-edge
  walk-in work as now. Human crews, and the Alley Cats in gritty and dystopia, still drive
  their own cars.

## Impact
- Affected specs: `factions` (an added requirement).
- Affected code: `game/actors/factions/faction_manager.gd` (`_send_car`, `_arrive`,
  `_step_car`), the faction data (`packs/code430-story-the-bone/factions.v0.json`, schema in
  `docs/pack-format/factions.schema.v0.json`), tests.
- Related: add-story-pack (animal crews), update-gang-backup (reserves by car),
  add-car-doors-and-pull-outs (pulling a driver out: not her).
