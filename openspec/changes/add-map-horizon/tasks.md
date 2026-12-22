## 1. Map extent
- [x] 1.1 `MapPack.map_extent()` (`MapExtent`): the districts' border rectangles (union), else the terrain's extent; edge heights sampled every 32 m along it
- [x] 1.2 Tests: a joined map's extent covers each district; a borderless pack uses its terrain

## 2. Horizon
- [x] 2.1 `Horizon`: a ring mesh from the extent out to `horizon_far_m`, edge heights easing to the mean over `horizon_ease_m`, grass colour darkening with distance; no collision
- [x] 2.2 Deck and high distances in the graphics presets. The mesh is static instead of following the camera: the walls keep the camera inside the extent and the mesh reaches `horizon_far_m` past every edge, so it never runs out; it fades into the sky by camera distance before the far plane (normal fog is off in clear weather)
- [x] 2.3 Tests: the inner ring meets the edge heights; far vertices sit at the mean; it reaches `horizon_far_m` (static, so no rebuild)

## 3. Edge
- [x] 3.1 Collision walls on the extent from below the lowest ground to above the helicopter ceiling
- [x] 3.2 The map and minimap draw the edge
- [x] 3.3 Tests: a body driven at the edge at 144 km/h stops, at street level and at helicopter height (the walls are plain static collision on the default layer, which cars, walkers and the helicopter all collide with)

## 4. Verification
- [x] 4.1 `scripts/ci-local.sh`
- [ ] 4.2 Screenshots from the helicopter over the edge; Deck benchmark against main
