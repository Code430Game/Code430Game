# Change: Garage entrances you can drive through

**Status: approved 2026-12-01 (human, after the Deck drive into the fixed garages: "the
parking lots look much better inside ... A huge improvement. The next improvements we need are
polish to the entrances since a lot were non functional with building walls preventing
movement or say the NAC being mainly just the side of a hill"; then "Sure. Lets start with
199 and then keep going.")**

## Why
After #197 and #198, every garage floor can be driven, but many entrances can't be. The Deck
screenshots of 2026-12-01 and report #203 show four kinds of failure:

- **The ramp runs into a building.** The portal opens straight into a building's wall, so
  there is no way through (Glebe g2's "P" entrance, x 750, z 2357).
- **The portal stands on flat ground.** The arch is on level pavement with no ramp dropping
  through it (Glebe g2, x 757, z 2366; x 124, z 105).
- **The cut is a hillside.** At the NAC (x 64, z -398) the ramp sits in a canyon of dark
  terrain slopes far above the street.
- **The ramp's foot doesn't seal into the garage.** Ceiling and wall gaps open to daylight
  where the ramp enters the level (#203, Glebe g2, x 764, z 2369).

Why: `tools/osm_import/garages.py` runs each garage ramp in a straight line from the entrance
node along the street's arriving direction (`_direction_in`), `max(12 m, drop / 0.15)` long.
It never looks at buildings, at the terrain it cuts through, or at how its foot meets the
garage box.

## What Changes
- **Ramps avoid buildings, or enter them properly.**
  - The importer checks each ramp's corridor against building footprints, for the part of the
    ramp shallow enough that a car would hit the building's walls.
  - If it collides, the ramp turns (within limits) toward the garage footprint, or steepens up
    to a maximum grade.
  - When the entrance is on a building's facade (real garages often are), the game opens a
    gap in that building's walls and collision for the portal instead.
- **The portal stands over the cut.** The portal, the ramp's start and the terrain hole are
  the same place. No portal on uncut ground.
- **The cut fits the terrain.**
  - Where the ground beside a ramp stands well above the street (the NAC), the retaining walls
    rise to the ground. The coping and the terrain around the entrance are flattened to the
    street within a short apron, rather than leaving a slope canyon.
  - Any entrance whose side slopes still rise more than a limit above the wall tops is
    reported.
- **The ramp seals into the level.** The garage box's wall opening matches the ramp's width
  and height, and its ceiling covers the ramp's last metres. No gaps to daylight at the foot.
- **A test that names every bad entrance.** `test_garage_entrances.gd` runs over the three
  Ottawa packs and lists each failing entrance with its garage id and x, y, z:
  - the corridor runs into a building;
  - the portal is over uncut ground;
  - the side slopes rise above the limit;
  - the foot is unsealed.
  The importer's Python tests cover the ramp routing on fixtures.

## Impact
- Specs: parking (entrances).
- Code: `tools/osm_import/garages.py` (routing, facade openings), the pack export
  (`parking.v0.json` may gain fields, which is OK pre-release),
  `game/world/dressing/garage_builder.gd` (portal, walls, seal), building and terrain builders
  (facade openings, entrance apron), new tests.
- Packs: the three Ottawa packs are re-exported. The proving ground has no garages.
- Deck: the human drives into g2 in the Glebe, the NAC and two others.
