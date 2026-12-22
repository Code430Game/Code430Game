## 1. Map extent
- [ ] 1.1 `MapPack.extent()`: the districts' border rectangles (union), else the terrain's extent; edge heights sampled every 32 m along it
- [ ] 1.2 Tests: a joined map's extent covers each district; a borderless pack uses its terrain

## 2. Horizon
- [ ] 2.1 `Horizon`: a ring mesh from the extent out to `horizon_far_m`, edge heights easing to the mean over `horizon_ease_m`, grass colour darkening with distance; no collision
- [ ] 2.2 Follows the camera in chunk steps; deck and high distances in the graphics presets
- [ ] 2.3 Tests: the inner ring meets the edge heights; far vertices sit at the mean; it rebuilds only on a chunk step

## 3. Edge
- [ ] 3.1 Collision walls on the extent from below the lowest ground to above the helicopter ceiling
- [ ] 3.2 The map and minimap draw the edge
- [ ] 3.3 Tests: a car driven at the edge stops; the helicopter stops at it; walkers stop

## 4. Verification
- [ ] 4.1 `scripts/ci-local.sh`
- [ ] 4.2 Screenshots from the helicopter over the edge; Deck benchmark against main
