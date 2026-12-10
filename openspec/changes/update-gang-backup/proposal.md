# Change: Gang backup that runs out and arrives from somewhere

**Status: proposed 2026-12-10 (human, after a Deck session: "I could see the gang having
backup, but maybe not never ending. And they blink in right beside you; it would make more
sense if they spawned from a location like a building. Or drove in.")**

## Why
Today a downed member is replaced after `respawn_s` (45 s, every gang and tone): a fresh member
appears at the turf centre whether or not the player is looking, even mid-fight and right
beside them, and one body lying on the turf vanishes with it. The crew never runs out, so a turf
can't be beaten. The faction car has the same problem: it appears at the road node nearest the
turf centre, which can be in plain view.

## What Changes
- **Backup runs out.** Each crew has a reserve (per faction, e.g. six). A downed member draws
  one from it; an empty reserve sends nobody. The reserve refills slowly (one per configured
  time) only while the crew is on patrol and no player is in the turf.
- **Backup arrives from somewhere.** A replacement comes out of a building entrance in or next
  to the turf (the street entrances `InteriorDoors` already has), chosen out of the players'
  sight where one is; or two or three ride in on the faction car, which drives in from a road
  out of sight and lets them out. Nobody appears in view or within a configured distance of a
  player.
- **The faction car arrives out of sight too**, from a road point farther away and not on any
  player's screen, instead of the nearest node to the turf centre.
- **Bodies clear out of sight.** A downed body is removed only when no player can see it (or
  after a long limit), never as a replacement appears.
- **A beaten crew stays beaten.** With everyone down and the reserve empty the turf is cleared:
  its heat drains, its glyph empties, and the crew comes back after a configured time (minutes,
  e.g. five), arriving by car or from a door like any backup.
- **The faction car drives by the tone, like the police** (add-car-doors-and-pull-outs): it rams
  and pins a player who is driving in every tone; closing on a player on foot it slows and stops
  short, beside them, and the riders get out in clean and gritty, and keeps driving at them in
  dystopia.
- **Play log:** `gang_backup` (how it arrived: door or car) and `turf_cleared`.

The tone doesn't change the backup; what the crew does in a fight, and how its car drives at
the player, follow the tone.

## Not in this change
- Gangs pulling the player out of a car (after add-car-doors-and-pull-outs).
- Backup from other turfs or rival crews.

## Impact
- Affected specs: factions (MODIFIED Recognition And Threat; ADDED Limited Backup, Backup
  Arrives Out Of Sight, Cleared Turf, Faction Car Driving Follows The Tone).
- Affected code: `game/actors/factions/faction_manager.gd` (reserve, arrival, clearing bodies,
  the car's start point), `faction_config.json`, `play_testbed.gd` (the doors and a players-can-see
  check), `events.json` and the report schema.
