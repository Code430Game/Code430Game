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

## Impact
- Affected specs: `building-interiors` (new); `map-buildings` (doors and walk-in shells),
  `police` (losing sight indoors).
- Affected code: `game/world/interiors/` (new: interior loader, kits, doors), the building
  builder (doorway cuts for walk-in), the storefront data (door positions), the base pack's
  interior kit art, the play log (interior entered), co-op sync.
