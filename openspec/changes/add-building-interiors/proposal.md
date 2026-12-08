# Change: Building interiors

**Status: proposed 2026-12-07 (human: "We need to have interiors. I think we would be fine with a press something to enter but I think for missions we will want to be able to go inside places").**

**Stage 1 (tasks 0.1 to 0.8) approved 2026-12-08 (human: "Ya. That sounds good"). The later stages are still proposed.**

## Why
Every building is a solid shell. Missions need places to go into: a shop to rob, an
apartment to meet someone, a warehouse to search, a bar to hide in. Garages and underpasses
are the only enterable spaces today.

## What Changes
- **Stage 1, the mechanism on one empty shop (added 2026-12-08; human: "it almost sounds like
  we're just using this as a method to build the buildings"):** the door, the fade, the one
  loaded interior and the exit are built and tested first on a single plain kit, a back room
  behind a "For Lease" front, before any other kit or rule. It needs no importer change and no
  Ottawa re-export:
  - the proving ground gets one building beside the turf block tagged `shop=vacant` (it has no
    vacant bay today) and is regenerated; the Ottawa packs already carry vacant bays;
  - a seeded share of each pack's vacant bays (a configured share, never fewer than one when
    the pack has any) get a door at the middle of the bay's face (`a` to `b` in
    `storefronts.v0.json`), facing the street. A framed door mesh sits at ground level under
    the For Lease sign, with a distance cutoff shared by `deck` and `high`;
  - the back room (about 6 by 8 m) is built in code from boxes like the garages: floor, walls,
    ceiling, a counter, empty shelving, and crates, with collision on the shell and furnishings.
    The exit uses the street door mesh against the solid wall. `deck` has one shadowless light,
    `high` one that casts shadows;
  - `--interior=back_room` starts the testbed inside and `--spawn-at-door` on the street at the
    pack's first door; the play log gets `interior_entered`;
  - the prompt shows only in a session with no other peer until the co-op task lands.
    The minimap and position readout hide while the player is inside.
  What the room is for comes later: `add-pickups` turns some of these back rooms into the
  covert gun shop (its task 3.2) once reserve ammo, armour, health and cash exist to sell.
- **Two kinds of interior:**
  - **Entered:** a door on a building's street face with a prompt ("Y enter"); pressing it
    fades to a small interior placed out of sight (below the map), with an exit door that
    returns the player to the street outside. Cheap: one interior loaded at a time. Police
    lose sight of a player who goes inside unseen; officers who saw them enter follow.
  - **Walk-in:** a building whose ground floor is open in place (doorway cut in the wall,
    floor, interior walls and dressing inside the shell), for places missions need the player
    to walk into without a fade. Few per district; chosen by the story pack or an override.
- **Interior kits:** a handful of generated layouts by category (convenience store, fast food,
  bar, apartment lobby and unit, office, warehouse), built from the base pack's art kit and
  sized to the building's footprint where walk-in; the storefront category picks the kit.
- **Doors:** which buildings get an entered door: every storefront with a mapped shop or food
  place, apartment buildings' main doors, plus pack overrides. Doors may be locked (picked
  with add-player-skills, or opened by a mission).
- **Missions:** an interior has an id a mission can name (go to, meet inside, search, defend);
  the story pack's mission schema gains interior targets.
- **People:** a few pedestrians inside entered interiors (a clerk, customers), placed when the
  interior loads; they flee and report like pedestrians outside.
- **Levels (added 2026-12-08; human: "I think stairs are a good idea", "3 levels of stairs
  cover a lot of items"):** a kit may have up to three levels, built together as one loaded
  space and joined by stairs the player walks, with no fade between them. A level may be a
  basement, a full floor, or a part floor open to the one below (a raised walk, a balcony).
  This covers a house with a basement, a club with a dance floor, a raised walk and a
  balcony, and an open office; a bungalow is a kit of one level, or
  of one level with a basement. The stairs are visible
  steps over a ramp collider. The aim camera stays under the slab above. Officers, gang and
  the people inside walk the stairs, and sight and shots cross an open void between levels.
  A building taller than three storeys gets a kit of its lower levels only.
- **Not in this change:** lifts, and floors above the third level (a tower lobby with a fade
  to one floor at a time is a later change), buying things, interiors in co-op guests' own
  instances (all peers share the host's loaded interior or none).

## Co-op authority
- **The host owns interiors.** Only one entered interior is loaded per session, owned by the
  host. The first peer to enter a building chooses it: the host loads that interior and every
  peer who then enters the same building joins it.
- **Different buildings:** while an interior is loaded, a peer at a different building's door
  sees the prompt greyed with "Occupied nearby" and cannot enter until every peer has left the
  loaded interior; when two peers press enter at different doors in the same frame, the host's
  own request wins, else the earlier request the host receives.
- **What replicates:** which interior is loaded and its building id, each door's locked or
  unlocked state, the pedestrians placed on load (positions, states, by seed as outside), and
  each peer's inside or outside state. Guests send enter, leave and pick requests; the host
  answers.
- **The host leaving:** the session ends for everyone as it does today (no host migration);
  guests inside are returned to the street at the door first. A guest leaving the session is
  simply removed; the interior unloads when no peer is left inside.
- **Walk-in buildings** are part of the map, the same on every peer; their doors' lock state
  is host-owned like the others.

## Impact
- Affected specs: `building-interiors` (new); `proving-ground` (a For Lease bay); `map-buildings` (doors and walk-in shells),
  `police` (losing sight indoors).
- Affected code: `game/world/interiors/` (new: interior loader, kits, doors), the building
  builder (doorway cuts for walk-in), the storefront data (door positions), the base pack's
  interior kit art, the play log (interior entered), co-op sync.
