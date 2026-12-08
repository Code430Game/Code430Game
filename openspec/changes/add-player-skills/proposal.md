# Change: Player skills and perks

**Status: proposed 2026-12-07 (human: "I could see shooting skill, that could lead to game progression. Or even… perks you can assign. Like driving, shooting … Stamina, health, etc. Stealing cars, picking locks, etc.").**

## Why
The player is the same at minute one and hour ten: they aim perfectly (no weapon sets a
spread), run at one speed, have 100 health, and get into any car instantly. Nothing they do
builds toward anything. Skills that grow with use, and perks the player picks, give play a
direction and make the same city play differently as the player shapes their character.

## What Changes
- **Skills that grow with use:** shooting, driving, stamina, toughness, stealing and
  lockpicking, each a level from 0 to 10 earned by doing the thing (hits landed, distance
  driven fast and clean, distance sprinted, damage survived, cars stolen, locks picked). Each
  level moves one or two tunables a little:
  - shooting: the player's aim spread and how fast it settles (update-firefight-cover);
  - driving: grip and steering response at speed, less damage from scrapes;
  - stamina: a stamina bar (new) that sprinting drains, larger and faster to refill;
  - toughness: maximum health;
  - stealing: time to break into a locked car, less chance of an alarm;
  - lockpicking: time to pick a locked door (building interiors) or a car without breaking in.
- **Locked cars and doors:** parked cars are locked by default; getting in is break-in
  (noisy, a crime if witnessed, can set off an alarm) or pick (quiet, slower, skill-gated).
  Doors to interiors may be locked the same way.
- **Perks:** every few skill levels earns a perk point; the player assigns points to perks
  from a short list per skill (for example: steady hands, hot-wire, getaway driver, second
  wind, thick skin, light fingers). Perks are data in the base pack, so packs can add more.
- **A skills page** in the pause menu shows levels, progress and perks, and assigns points.
- **Saved** with the player's profile; co-op peers keep their own.
- **Tones:** skills and perks are the same in every tone; a perk whose effect is lethal-only
  (none planned) would need a tone flag.
- **Not in this change:** missions that award skills, buying perks, levelling NPCs.

## Co-op authority
- **Skill levels and perk points:** owned by each peer for their own character and saved in
  their own profile; replicated to the others only as the effects they can see (a peer's
  maximum health and stamina bar in co-op HUDs). A peer leaving takes their skills with them.
- **Skill effects in shared play:** each peer's own skills apply to their own actions
  (their aim, driving, sprinting, break-ins and picks); nothing averages or combines.
- **Car lock state:** owned by the host, like the parked cars themselves (already identical on
  every peer). A guest's break-in or pick is a request the host times with that guest's skill
  and answers; the unlocked state replicates. If the host leaves, the session ends as today.
- **Door lock state:** host-owned through add-building-interiors.

## Impact
- Affected specs: `player-skills` (new); `parking` (MODIFIED Parked Cars: locked, taken by
  break-in or pick); `player-character` (stamina, health), `combat` (the player's aim).
- Affected code: `game/actors/player/` (skills, stamina), `game/core/profile/` (save),
  `game/ui/pause/` (skills page), the base pack's `perks.v0.json` and schema, vehicle entry,
  the shooter's spread.
- Depends on update-firefight-cover for the player's aim settling, and on
  add-building-interiors for locked doors.
