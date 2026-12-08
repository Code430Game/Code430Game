# Fix pedestrian height contacts and underpass junction cover

## Why

The first grading pass can disconnect a short underpass approach from its walk. A junction's lowest corner can also hide raised pavement over a roof. A sidewalk join can keep a height break when a fixed neighbour limits the grade.

## What changes

- Preserve the original heights used to match an approach to its walk and connect it after the final grading pass.
- Evaluate the junction pavement that overlaps the roof for both triangulations used by the game.
- Keep shared sidewalk heights and use steps where the grade conflicts with a fixed height.
- Re-export changed Ottawa packs from the pinned snapshots.

## Impact

The importer uses existing passage, trench and steps data. The game uses the same geometry in both graphics presets.
