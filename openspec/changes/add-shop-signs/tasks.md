## 1. Importer
- [x] 1.1 `storefronts.py`: query shops, food places and retail areas; category table; chain from `brand:wikidata`; never read `name`; tests
- [x] 1.2 Street faces and bays; fallback to the face nearest a road; mapped shops placed in bays, narrower bays when a face has more shops within 20 m of it than bays (listed in the validation report); shops deeper inside take only free bays; tests
- [x] 1.3 Cluster fill (60 m same side, same street; `landuse=retail`) and vacant bays; seeds; tests that a re-export gives the same bays and seeds
- [x] 1.4 `storefronts.v0.json`, schema, validator (no source `name` value anywhere); pack-format docs

## 2. Content
- [x] 2.1 `game/content/base/brands.v0.json`: palette and brand styles (contrast test for both), about 12 categories × 3–4 set brands, about 10 chain parodies, mad-lib word lists, kind weights; every brand with clean, gritty, dystopia and fallback variants and descriptors
- [x] 2.2 Icon atlas (original art), one icon per category and per brand, under 4 MB
- [x] 2.3 Pack override of brands, like ads; tests

## 3. Game
- [x] 3.1 `shop_signs.gd`: brand pick from the seed; sign forms; neighbours never share a scheme; MultiMesh per chunk; tests that the same seed gives the same sign and a tone switch keeps which store is which
- [x] 3.2 Text within range, lit at night; "For Lease" on vacant bays; screenshots of Bank Street and Wellington West in each tone, day and night

## 4. Packs and verification
- [x] 4.1 Re-export Centretown, the Glebe and Hintonburg (minor bump); lock them
- [x] 4.2 Deck benchmark on Bank Street against main
  - 2026-12-05, Deck, fixed camera down Bank Street at 21:00 (all signs in view, lit), 150 s × 2 runs, medians: render CPU 1.54 → 1.64 ms, GPU 10.10 → 10.19 ms, frame avg 14.88 → 14.93 ms, p99 26.84 → 27.77 ms (main ed0326f against 81ab135).
- [ ] 4.3 Human walks Bank Street, Elgin and Wellington West on the Deck in each tone
  - 2026-12-08: `scripts/deck-run.sh` on the Deck at Bank Street in gritty shows named signs on the fronts. One street and one tone of the nine; Elgin, Wellington West and the other tones not yet run.
