# Change: Foot navigation for officers, gang members and pedestrians

**Status: proposed 2026-11-30 (human, after #185 made officers board only at the patrol car's
door: "I think we should task gpt with the police detection map so that they can come towards
you. I also wonder if this should be more general and also be used for maybe gang members
comming at you, and maybe even for pedestrians avoiding cars. Can we make a plan and then have
gpt execute it?")**

## Why
Nothing that walks in the game finds its way around anything.

- **Officers** step in a straight line at the player (`police_manager.gd` `_step_officer`). They
  pass through walls, buildings and parked cars, and their height is blended toward the
  player's, so they float up onto ledges and roofs.
- **Gang members** move the same way (`faction_manager.gd` `_go_to`).
- **Pedestrians** follow the walk graph and stop only for a player standing in their way. A car
  coming at them, even onto the sidewalk, gets no reaction until it hits them.

#185 made boarding the patrol car the first step that respects obstacles. It needed a "board
anyway after 2.5 s blocked" safety net, because there is no way to walk around anything but
the officer's own car. The fix for all of this is one shared notion of where a person can
walk, and a shared way to follow a path through it.

## What Changes
- **Walkable area streams with the chunks (new capability `foot-navigation`).** Near the
  players, each chunk gets a navigation mesh. It is baked on a worker thread from the collision
  triangles the chunk already prepares (`prepare_shapes`), so it covers terrain, roads, kerbs,
  ramps, garages, bridges and buildings with no new pack data. Neighbouring chunks join at
  their edges. It is freed when the chunk drops its collision.
- **A shared foot mover.** It plans a path, follows it, re-plans when the goal moves, and steps
  around moving obstacles (cars, other walkers) with Godot's built-in avoidance. It reports
  when a goal can't be reached. Officers and gang members use it. Every user gets the same
  rules for "no path", "not baked yet" and "stuck".
- **Officers find their way (police).** They chase, take cover and walk back to their car along
  paths. They no longer pass through walls or float to the player's height. A player they
  can't reach (on a roof, across the river) is held at the closest point they can reach. They
  shoot if they can see the player. The helicopter covers roofs at three stars as it does today.
  Boarding walks a path to the door, and #185's door checks become the last step of that path.
- **Gang members find their way (factions).** Patrol, attack, flee and regroup use the same
  mover.
- **Pedestrians get out of the way of the cars that drive badly (pedestrians).** Those are
  players' cars, police cars, ambulances, fire trucks, the gang car, and traffic cars that one
  of those knocked loose (human: "realistically who's going to be driving terribly? Maybe key
  cars? And cars those cars hit"). A pedestrian near the players in one of their paths steps or
  jumps aside to a walkable spot. They react later to a car from behind without a siren.
  Pedestrians keep the walk graph for where they are going: 120 of them don't each need a path.
- **Traffic stops for people in the road (traffic).** Today it stops only for players,
  ambulances and people on crossings, so it drives straight through an officer who got out in
  the road. Officers, gang members and pedestrians standing in a lane now count too.
- **Not here:** traffic sometimes drives into or through the player's *car* (human: "I think
  cars will drive into your car, and through it at times"). That already breaks "Traffic
  Yields To Players", so it's a separate bug fix, starting with a test that reproduces it.
- **The player's movement gets automated tests (human, while this was being planned: "can we
  also use this to test moving like the player? ... some roads have little bumps in them where
  another object is say 1' above the ground and the player character can not walk over
  it").** The mesh is baked to the player's own measurements (capsule, step height, slope
  limit), so it doubles as a map of where the player can walk.
  - A headless **walkability audit** lists every spot on the walk paths and roads that the
    player can't get over, with HUD coordinates.
  - A **walk bot** drives the real player controller along paths in tests. It reports where
    the player gets stuck, including spots the mesh says are walkable, which would be a
    controller bug.
- **Performance is measured on the Deck first.** The first task is a spike that measures bake
  time and frame cost on the Deck. It stops for the human if the numbers are over budget.

## Impact
- Affected specs: new `foot-navigation`; `police`; `factions` (from `add-hostile-gang`, not yet
  archived); `pedestrians`; `traffic`.
- Affected code:
  - new `game/core/navigation/` (`foot_nav.gd`, `foot_mover.gd`, `foot_nav_config.json`);
  - `game/core/streaming/chunk_streamer.gd` (bake hook);
  - `game/world/packs/map_pack.gd` (navigation source from the chunk's collision triangles);
  - `game/actors/police/police_manager.gd`;
  - `game/actors/factions/faction_manager.gd`;
  - `game/world/pedestrians/pedestrian_manager.gd`;
  - `game/world/traffic/traffic_manager.gd` (via the obstacle points the scene feeds it);
  - `game/core/settings/presets.json` (navigation radius and cell size per preset);
  - `game/scenes/play_testbed.gd` (setup, the benchmark line, a debug overlay toggle,
    `--walk-audit`);
  - `game/actors/player/player.gd` (a `move_override` test hook);
  - new `game/tests/support/walk_bot.gd`.
- No pack format change: the navigation mesh is built at runtime from geometry the chunks
  already carry. An offline cache is a fallback only if the Deck spike says so (design.md).
- Co-op: the host bakes and runs navigation. Guests mirror officers, members and pedestrians
  from the snapshots they already receive.
- Builds on #185 (`fix/police-officer-boarding`), which should merge first.
