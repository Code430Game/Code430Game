# Change: The crew keeps what it stole: a sentry on the item, the patrol in reach

**Status: proposed 2026-12-15 (human, watching the trailer's grab: "The gangs should be
protecting the bone. Not on vacation across town." "There's to be the gang in ALL tones."
"Make sure the gang is patrolling their turf. That's what GANGS DO." and "They wanted it enough
to steal it ... Make a gang member stand close, they can alert others the players get past the
patrolling gang members. And the ones on patrol should be patrolling where they can react if
the gang person who is protecting the mission object alerts them.")**

## Why
The Alley Cats' bone sits at the middle of their turf, but the crew (a leader and four) walks
between random walk-graph points over the whole turf, about 110 by 90 m. Nobody stays with the
bone, so the player can take it with no crew in sight, and the trailer's grab shows nobody
guarding it in any tone: no gang in gritty, no repo-men in dystopia, no cats in clean.

## What Changes
- **A sentry stands on the item.** While an active mission's item lies uncarried inside a turf,
  the crew's leader stands within `sentry_m` (default 2 m) of it, turning to look around, and
  does not patrol. It spawns there when the item is already in the turf as the turf is set up.
- **The patrol stays in reach.** The other members keep patrolling the turf, but only
  walk-graph points within `alert_call_m` (default 40 m, already a tunable, unused until now)
  of the item, so they can answer the sentry. Without a guarded item they patrol the whole
  turf as now.
- **The sentry raises the alarm.** As today, any member seeing a player in the turf puts the
  whole crew on alert, then attack; the sentry seeing the player who slipped past the patrol
  is enough to bring the patrol running. The crew regroups at the item.
- **Once the item is carried or leaves the turf** the sentry joins the patrol and everyone
  patrols the whole turf again; a dropped item back in the turf gets its sentry back.
- Every tone: the gang in gritty, the repo-men in dystopia, the cats in clean.
- **Not tied to The Bone.** Guarding is generic: any story pack's mission item in any faction's
  turf gets a sentry, and `sentry_m` and `alert_call_m` can be set per faction in the pack's
  factions file, so other story modes can use and tune the same crews. Expect tuning after
  playtests (human, 2026-12-18: "the gangs [should be] relatively dynamic so they can be used
  for multiple different story modes").

## Impact
- Affected specs: factions (Turf And Patrol).
- Affected code: `game/actors/factions/faction_manager.gd` (a `guard_at` callable; home,
  sentry and waypoints), `faction_config.json` (`sentry_m`), `game/scenes/play_testbed.gd`
  (wires the mission runner's item position to the factions), faction tests.
- The trailer's grab is re-rendered in all three tones with the sentry on the bone and the
  patrol around it.
