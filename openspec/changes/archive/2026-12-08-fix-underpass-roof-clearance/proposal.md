# Fix underpass roofs protruding through pavement

## Why

A covered path can export a roof above lower pavement at the edge of the passage. On Rideau Street and Nicholas Street that roof becomes a collision surface in the driving lanes.

## What changes

- Limit each passage roof to the lowest road or walking surface it overlaps, with a gap.
- Regrade the floor and its approaches to retain the existing clearance. Keep portal geometry below the roof limit.
- Match approaches to their adjoining walks, using the existing steps kind where a ramp cannot fit. Clear stale generated mesh caches.
- Correct sidewalk join seeding and keep changed path grades within the surface limit while preserving road-following heights.
- Rebuild and verify the Ottawa district packs from the same snapshots.

## Impact

The existing passage data and chunk mesh paths work in both graphics presets. The change adds an offline surface overlap check and reuses the existing roof triangles and collision.
