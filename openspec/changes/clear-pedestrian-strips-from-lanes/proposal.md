# Clear pedestrian strips from lanes

## Why

Imported pedestrian heights follow road ribbons. The built junction can have a different slope, so the pedestrian collider can obstruct cars at Somerset and Cartier and elsewhere in Ottawa.

## What changes

- Resolve pedestrian overlap against the built road and junction triangles at runtime.
- Keep sidewalks beside roads and preserve clearance at grade-separated crossings.
- Verify the reported junction and sweep all three Ottawa packs.

## Impact

Both presets use the same near mesh and collider. Overlap work runs when a near chunk is generated for streaming or export. Both presets reuse the results stored in current GLBs.
