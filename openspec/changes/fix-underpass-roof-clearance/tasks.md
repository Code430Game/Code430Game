## 1. Implementation

- [x] Cap exported roofs across their entire footprint and preserve passage headroom.
- [x] Build roof and portal faces within the cover profile.
- [x] Meet adjoining walks with graded approaches or steps and invalidate generated mesh caches.
- [x] Seed terrain-only sidewalk joins and bound lowering against road-following points.

## 2. Verification

- [x] Test the importer cover rule, the roof mesh, and lane collision at both reported sites.
- [x] Validate and version-check the new exports and compare surface grades to the byte-identical baselines.
- [x] Run the full game suite with the new exports and full local CI with the pinned packs.
