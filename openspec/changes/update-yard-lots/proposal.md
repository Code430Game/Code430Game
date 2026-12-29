# Change: Square-cornered yards (update-yard-lots)

## Why
A house's lot is the land nearer it than any other house. In the middle of a block that makes
wedges and kinked fence lines: on the playground 2,150 of 2,379 back yards are not square-cornered
(2026-12-29). Real lots have different widths but mostly 90 degree corners. Human, 2026-12-29:
"Most lots are square, not like equal widths but 90* corners."

## What Changes
- Lots are drawn from the street in: side lines run straight back from the frontage, square to the
  house's front wall, halfway between neighbours; rear lines run along the middle of the block.
- At a block's corner the lots facing one street keep their depth and the lots on the crossing
  street end against them, so no lot is a wedge.
- On a bend, side lines follow each house's own front wall and may meet at an angle; the land left
  between them goes to the wider lot instead of a sliver.
- A yard that cannot be square (a triangular block) keeps today's shape.
- Same file, same fields: `yards.v0.json` does not change format.

## Impact
- Affected specs: map-buildings
- Affected code: `tools/osm_import/yards.py`; `game/world/dressing/yard_builder.gd` is unchanged
- Packs: the playground regenerates in this change; Ottawa and Rive-Nord get it at their next export
- Performance: fewer, straighter fences; no new meshes. `deck` and `high` are the same
- Co-op: map data, the same on every peer
