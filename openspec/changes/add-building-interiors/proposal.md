# Change: Building interiors

**Status: proposed 2026-12-07 (human: "We need to have interiors. I think we would be fine with a press something to enter but I think for missions we will want to be able to go inside places").**

## Why
Every building is a solid shell. Missions need places to go into: a shop to rob, an
apartment to meet someone, a warehouse to search, a bar to hide in. Garages and underpasses
are the only enterable spaces today.

## What Changes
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
- **Not in this change:** upper floors, elevators, buying things, interiors in co-op guests'
  own instances (all peers share the host's loaded interior or none).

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
- Affected specs: `building-interiors` (new); `map-buildings` (doors and walk-in shells),
  `police` (losing sight indoors).
- Affected code: `game/world/interiors/` (new: interior loader, kits, doors), the building
  builder (doorway cuts for walk-in), the storefront data (door positions), the base pack's
  interior kit art, the play log (interior entered), co-op sync.
