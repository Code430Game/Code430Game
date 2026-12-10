# Change: Gang hideouts, member roles, and door placements for every building

**Status: proposed 2026-12-10 (human, while building update-gang-backup: backup should come from
somewhere; "we'd theoretically be able to pick a building? And even maybe do an interior for the
player to finish the gang off", and "I don't want to lock the possible stories players could do
in the future": each member could get a rough patrol route; a gang could be one person patrolling
outside with someone captured in their base).**

## Why
Backup now arrives by car or out of a drawn door (update-gang-backup), but drawn doors exist only
on about a fifth of vacant Ottawa shopfronts (the For Lease back room), so most turfs have no
door at all. Buildings have no door placements: a building is a footprint, a height and a facade
style. A gang has no base, and every member does the same thing (patrol the turf, fight as one
crew). Later stories (a rescue, a heist, a gang of one) need a place and people that data can
arrange, not rules in code.

## What Changes
- **Door placements for every building, as data.** The importer gives each building its main
  entrance: a point on the footprint edge facing the nearest street (road or footway), with its
  outward direction. Packs carry it; the game reads it. For now only the For Lease fronts and the
  hideouts draw a door there. The art kit's facades (adopt-art-kit stage 4) draw every one later,
  and `update-houses-and-yards` and `update-commercial-buildings` use the same placements.
- **A hideout per turf, picked from the buildings.** Each turf's faction data can name a
  hideout rule (default: the building inside the turf nearest the crew's home whose entrance
  faces a street); its door is drawn with the gang's colour and tag and shows on the minimap.
  Backup can come out of it like any door (update-gang-backup).
- **Members get roles, each with a rough route.** A faction's crew is a list of roles in data
  (`patrol`, `guard_door`, `inside`, `driver`), each with how many, and a route kind (around the
  turf, around the hideout, a loop to a nearby point and back, standing post). The default list
  reproduces today's crew. A gang of one patrolling outside is just different data.
- **The hideout interior.** Entering the hideout door fades into a hideout room (a new interior
  kit, built like the back room, add-building-interiors). Whoever the data puts `inside` is
  there; the fight inside follows the tone like the street fight. Leaving and coming back finds
  the same people, minus those beaten.
- **Room for stories.** The hideout's contents are a list in data: people with roles, and slots
  for things later changes fill (a captive, a stash). This change builds the people; it only
  promises the slots exist and survive a visit.
- **Cleared per place.** The street crew and the hideout are each cleared on their own. Beating
  the street crew clears the turf as update-gang-backup does; beating the hideout clears it for
  much longer (configured) and can drop a pickup. A story can require either, both, or neither.
- **Co-op:** the host owns the hideout's people and state, as it owns the crews; entering follows
  the interiors' co-op rule.
- **Play log:** `hideout_entered`, `hideout_cleared`.

## Not in this change
- Captives, rescues, missions, stashes (the slots exist; nothing fills them yet).
- Drawing doors on every building (the placements are data now; the art kit draws them).
- Several hideouts per gang, or rival gangs sharing a building.

## Impact
- Affected specs: map-buildings (ADDED Building Entrances), factions (ADDED Member Roles And
  Routes, Gang Hideout, Hideout Contents As Data, Cleared Per Place), building-interiors (ADDED
  Hideout Room).
- Affected code: `tools/osm_import/buildings.py` and the pack format (entrances),
  `BuildingBuilder.Building`, `game/world/interiors/` (the hideout kit; doors drawn from
  placements), `faction_manager.gd` (roles, routes, hideout people, cleared per place),
  `factions.v0.json` and its schema, the minimap, `events.json` and the report schema.
- Depends on: update-gang-backup (#303) for arrivals and cleared turfs; add-building-interiors
  for entering and the interior loader. Feeds adopt-art-kit stage 4.
