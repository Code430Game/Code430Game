# Change: Clear a turf, and a silly story about taking back the parks

**Status: proposed 2026-12-22 (human: "make a stupid story pack thats just maybe eradicate gangs in the parks", on the new Sainte-Thérèse / Laval map.)**

## Why
Missions can send the player somewhere, grab, deliver, follow, escape, get in a car or survive,
but not clear out a gang. Downed gang members also come back after `respawn_s`, so a turf can
never be emptied. A light story on the new map, built from one new step, tests the map and gives
it something to do.

## What Changes
- **A `clear_turf` objective** (`turf`: a turf id). It completes when every member of that turf
  is down or has fled at the same moment. While the step is active and after it completes, the
  turf's crew does not respawn and calls no backup car; the turf stays cleared until the story's
  save says otherwise. The HUD shows the members left ("4 left"). In the clean tone, where gangs
  don't fight, "down" is the tone's existing defeat (tripped and scattered).
- **Keep Off the Grass**, a story pack on the new map: one park after another, each held by a
  crew, each a mission of `go_to` then `clear_turf`; the last park unlocks after the others.
  The crews are one faction with a variant per tone (gritty: a park-bench gang; dystopia:
  landscaping drones' human minders; clean: Canada geese that hiss and scatter). Parks and their
  turf rings are taken from the imported packs' parks once the map exists. Draft text, tagged
  with descriptors; no real people or businesses.
- **Authority:** the host owns the crews, the turf's cleared state and the step, as for every
  mission (add-story-pack); guests see the same members fall and the same count.

## Impact
- Affected specs: factions (ADDED Clearing A Turf).
- Affected code: `game/core/missions` (the step), `game/actors/factions/faction_manager.gd`
  (no respawn for a held-clear turf, a members-left count), the mission HUD;
  `docs/pack-format/mission.schema.v1.json` (an added step type; additive); a new story pack
  `packs/code430-story-keep-off-the-grass` depending on the new map packs; tests.
- Depends on the new map (add-rotated-map-grid and its import) for positions; the step lands first
  and is tested on the proving ground.
