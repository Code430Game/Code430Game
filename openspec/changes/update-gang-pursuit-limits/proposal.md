# Change: Lose the tail: a gang chases only so far, and its car gives up

**Status: proposed 2026-12-18 (human: "I feel like... the gang would not follow all the way back
to the original quest giving position ... in gta ... there is the 'lose the cops' or 'lose the
tail' which we could adopt here. Either shoot the gang members so you can flee, or run away and
escape them. Because if they just follow forever it could be problematic." and earlier: "We want
the gangs to be relatively dynamic so they can be used for multiple different story modes.")**

## Why
A crew stops attacking 8 s (`LOSE_S`) after it last saw the player in its turf, but nothing
stops members chasing past the turf's edge in those seconds, so they can run about 30 m out.
The faction car sent at full heat chases the player anywhere until it reaches them or 40 s
pass, whatever the turf. Heat drains on a timer once the player is out of the turf, so a
mission's "Lose them" step (the `escape` objective) can complete with the car still on the
player. Story packs can't tune how far a crew follows.

## What Changes
- **A leash.** A member on foot never goes more than `leash_m` (default 50, about half a city block)
  past its turf's edge; at the leash it stops, faces the player and walks back. A crew whose members are all at
  the leash or back in the turf counts as having lost the player.
- **Two ways to lose them**, like the police: break sight (out of every member's and the car's
  sight for `lose_s`, default 8, now a tunable) or fight (the crew flees when outnumbered, as
  now, and a fleeing crew no longer chases).
- **The car gives up.** The heat car returns to the turf once its driver has not seen the player
  for `car_lose_s` (default 6) or the player is more than `car_leash_m` (default 250) from the
  turf, instead of chasing to the 40 s timeout.
- **Heat follows the chase.** Heat does not drain while a member or the car still sees the
  player, so "Lose them" completes only once the player really has.
- **Feedback.** While a crew chases, the HUD shows "Lose <crew>" (the tone's crew name); when it
  gives up, "You lost them" shows briefly. A mission's own `escape` text, when it has one,
  replaces the first.
- **The Bone's numbers.** The Alley Cats' turf (Lisgar Parkette's block, 110 by 90 m, the bone
  at its middle) is about 157 m from Biscuit at Dundonald Park's corner, 213 m from the bone.
  The pack sets `car_leash_m` to 120 so the car turns back before the meeting corner; the cats
  on foot stop 50 m out, over 100 m short of it (human, 2026-12-18: "25 m... doesn't sound too
  far").
- **Per faction.** `leash_m`, `lose_s`, `car_lose_s` and `car_leash_m` are tunables a story or
  map pack can set per faction, like the others.

## Impact
- Affected specs: factions (Recognition And Threat, Gang Heat).
- Affected code: `game/actors/factions/faction_manager.gd` (leash, give-up, car), 
  `faction_config.json`, the HUD's gang glyph, faction tests; `mission_state.gd`'s `escape`
  needs no change (it already waits for zero heat out of turf).
