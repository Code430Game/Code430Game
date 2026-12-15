# Change: The crew guards the mission item in its turf

**Status: proposed 2026-12-15 (human, watching the trailer's grab: "The gangs should be
protecting the bone. Not on vacation across town." and "There's to be the gang in ALL tones.
The gritty, the dystopian AND the cats in clean.")**

## Why
The Alley Cats' bone sits at the middle of their turf, but the crew (a leader and four) walks
between random walk-graph points over the whole turf, about 110 by 90 m. Nothing keeps anyone
near the bone, so the player can take it with no crew in sight, and the trailer's grab shows
nobody guarding it in any tone: no gang in gritty, no repo-men in dystopia, no cats in clean.

## What Changes
- **A crew guards a mission item lying in its turf.** While an active mission's item lies on
  the ground inside a turf (nobody carrying it), that crew's home is the item: the leader
  stands by it, and the members patrol walk-graph points within a guard radius of it
  (`guard_radius_m`, default 12 m, per faction like the other tunables), pausing as they do now.
- **Everything else stays.** Warning, attack, flee, regroup (to the item while guarding),
  heat, backup and the tone variants (gang in gritty, repo-men in dystopia, cats in clean) are
  unchanged. Once the item is carried or leaves the turf, the crew goes back to patrolling the
  whole turf; a dropped item back in the turf is guarded again.
- **The crew spawns at the item** when a guarded item is already there as the turf is set up.

## Impact
- Affected specs: factions (Turf And Patrol).
- Affected code: `game/actors/factions/faction_manager.gd` (home, waypoints, a `guard_at`
  callable), `faction_config.json` (`guard_radius_m`), `game/scenes/play_testbed.gd` (wires the
  mission runner's item position to the factions), tests in `test_faction_*`.
- The trailer's grab is re-rendered in all three tones with the crew at the bone.
