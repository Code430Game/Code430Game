# Change: Cars strike officers and gang members

**Status: proposed 2026-12-09 (human, after testing pickups on the Deck: "the car does not hit the gang").**

## Why
A car that drives into a pedestrian knocks them down: each walker near the player has a body
with a slightly larger sensor that reports a vehicle closing on it, and the pedestrian manager
throws them as a ragdoll, bumps the car and, when the player was driving, reports `run_down`.
Officers and gang members on foot have no such sensor. Their bodies sit where cars pass
through them, so driving at a gang or a line of officers does nothing.

## What Changes
- **The same strike for everyone on foot.** Officers and gang members on foot get the
  pedestrians' vehicle sensor (a capsule a little larger than the body, reporting a vehicle
  whose closing speed is above a configured minimum).
- **What happens follows the tone's existing outcomes** (`outcomes.officer`, `outcomes.gang`):
  in gritty and dystopia they are knocked down as a ragdoll thrown with the car's velocity, as a
  pedestrian is; in clean they are tagged out (sat down, hands up), as a clean hit is, and never
  thrown. They leave the fight the way any downed member or officer does (a respawn for the
  crew, a downed officer for the police).
- **A slow nudge only staggers.** Below a configured speed (a car rolling into them) the person
  staggers and steps aside, stopping at walls like any stagger.
- **The car feels it:** the same bump back on the car as a pedestrian strike.
- **Crimes:** only when the player is driving. An officer struck is `assault_officer` (always
  known to the police); a gang member struck counts as an attack on the crew, which then
  attacks, and as `run_down` where a walker or officer sees it.
- **Co-op:** the host decides strikes, as it does hits; a guest's car strike is forwarded.
- **Downed people count for drops** (add-pickups): a struck officer or member can drop health,
  as any downed one can.

## Impact
- Affected specs: police (new: Officers Struck By A Vehicle), factions (new: Gang Members Struck
  By A Vehicle).
- Affected code: `game/world/pedestrians/pedestrian_body.gd` (the sensor, shared),
  `game/actors/police/police_manager.gd`, `game/actors/factions/faction_manager.gd`,
  `game/scenes/play_testbed.gd` (crimes), the faction and police configs.
