## Context

How an entrance is made today:
- **Importer** (`tools/osm_import/garages.py`):
  - an `amenity=parking_entrance` node at a road dead end gives an `Entrance`, whose direction
    is the street's arriving heading;
  - a `garage`-tier ramp runs straight from the node, `max(ramp_min_m 12, drop / ramp_grade
    0.15)` long, down to `floor_y`;
  - a `door`-tier ramp is 8 m long, dropping 1.2 m to a closed door;
  - the footprint is merged with a strip to each ramp's end.
- **Game** (`game/world/dressing/garage_builder.gd`):
  - `_ramp` builds the floor, the retaining walls (up to the street plus 0.25 m) and the
    coping;
  - `_entrance` puts the portal (posts, header beam, clearance bar, "P" sign) at `r.start`;
  - `holes_by_chunk` cuts the terrain along the ramp strip;
  - `_box` builds the level, with its walls open where ramps come in.
- **Buildings** are extruded footprints with collision. Nothing knows about ramps.

Evidence (Deck, 2026-12-01, build 6d83493):

| Place | Failure |
|---|---|
| Glebe g2 "P" entrance, x 750, z 2357 | The portal opens into the building's wall |
| Glebe g2, x 757, z 2366 | The portal arch stands on flat ground, no visible drop |
| x 124, z 105 | The portal arch stands on open pavement |
| NAC, x 64, z -398 | Dark terrain slopes tower over the ramp |
| Glebe g2 foot, x 764, z 2369 (#203) | Ceiling and wall gaps open to daylight |

## Goals / Non-Goals

Goals:
- Every garage-tier entrance in the three Ottawa packs can be driven from the street to the
  floor.
- Every door-tier entrance can be driven down to its door.
- A test lists any entrance that can't, with its x, y, z.

Non-goals:
- Multi-level garages.
- Ramps that curve more than one turn.
- Building interiors beyond the opening.

## Decisions

### 1. The test comes first (`game/tests/test_garage_entrances.gd`)

For each garage over the three Ottawa packs, and each ramp, check four things:

- **(a) Building clearance.**
  - Sample the ramp corridor (ramp width plus walls) every 1 m from the start.
  - While the ramp surface is less than `car clearance` (2.5 m) below the street, the corridor
    must not overlap any building's collision footprint, except an opening made for it
    (decision 3).
- **(b) Portal over the cut.**
  - At the portal (`r.start` + 0.4 m), the terrain height inside the corridor must not stand
    above the ramp surface.
  - The same holds every 1 m along the ramp (the hole is really cut there).
  - The portal must stand where the ramp begins to drop: the first 2 m of ramp fall at least
    the grade.
- **(c) Side slopes.** Sample the ground 2 m outside the coping on both sides. Report where
  it stands more than `max_bank_m` (default 1.5 m) above the wall top.
- **(d) The seal at the foot.**
  - The garage box's wall opening for this ramp is at least the ramp's width.
  - The ceiling covers the corridor from the box's wall to the ramp's end.
  - No point of the corridor's last 3 m is open to the sky at ceiling height: a ray up from
    floor + 2 m hits the ceiling or the terrain.

The test prints every failure with the garage id, ramp index, check letter and x, y, z, and
fails if any remain. Run it first on main and put the counts in the PR. The screenshots'
places above must appear in that first run. If they don't, the test is wrong.

### 2. Importer routing (`garages.py`)
- Score the straight ramp:
  - Its corridor against the building footprints (the importer has them).
  - Only the stretch where the ramp's drop is under 2.5 m matters; after that, the ramp is
    under the building's floor.
- If it collides, try rotations away from the arriving heading in 10° steps, up to ±45°,
  biased toward the garage footprint's centre. Also try a steeper grade, up to `ramp_grade_max`
  0.20.
- Take the first clear one.
- If none clears and the entrance node is within 3 m of a building's facade, the ramp keeps
  its straight line and the entrance is marked `facade: <building id>` (decision 3).
- Otherwise keep the straight ramp and log it. The test still reports it.

### 3. Facade openings
- When an entrance is on a facade, the game removes that building's wall collision and wall
  mesh across the corridor, up to the portal's header height.
- That covers the building's collision shapes and its chunk mesh. Use the building's own
  builder and the same carve approach as the terrain holes, if they exist.
- The portal is drawn in the opening. Inside, the ramp runs under the building as it does now
  (the building has no interior), with its ceiling at the building's ground floor.

### 4. Portal and the cut
- `_entrance` is placed where the hole and the ramp actually start. If (b) shows the hole
  starts later than `r.start`, align them.
- A door-tier portal with a ramp under 2 m of drop keeps its 8 m ramp. It must still be over
  the cut.

### 5. Terrain at the entrance
- Where (c) fails, lower the terrain around the ramp to the street height within an apron:
  6 m beside the coping, blended over 6 m.
- This is a terrain height edit, not a hole, the same mechanism as road verges if one exists.
  If no such edit exists, a narrow clamp in `TerrainBuilder` keyed by the ramps.
- Also raise the retaining walls to meet the ground where the apron can't reach, rather than
  leaving a slope above a short wall.
- Re-run (c) after: the NAC must pass or be listed with its residual height.

### 6. Seal
In `_box`:
- the wall opening matches the ramp's width plus its walls;
- the ramp's walls continue into the box to the ceiling;
- the ceiling extends over the ramp's last stretch to where the ramp's ceiling clearance
  meets the terrain.

### 7. Packs
- Re-export the three Ottawa packs after the importer change, as `regen` does today.
- Bump the chunk generator version.
- Pack schema changes are fine pre-release.

## Risks / Trade-offs
- **Turning a ramp can push its foot outside the footprint.** The existing merge adds a strip
  to the ramp's end; keep that. The reach test (`test_garage_reach.gd`) must still pass.
- **Carving buildings touches another builder.** Keep the carve narrow: corridor width, up to
  header height. If carving proves hard, route around instead and leave the facade case
  reported.
- **Terrain edits near roads can affect verges and walls.** Keep the apron off road surfaces:
  clamp only terrain that is higher than the street.

## Migration Plan
1. The test, on main: record the failure list and counts in the PR.
2. Routing, then the facade openings: the (a) count goes to 0, or each remaining one is
   listed with a reason.
3. Portal alignment, (b).
4. Apron and walls, (c).
5. Seal, (d).
6. Re-export the packs, then CI.
7. Deck drive.
