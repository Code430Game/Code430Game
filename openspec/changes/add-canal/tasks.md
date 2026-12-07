## 1. Importer
- [ ] 1.1 Canal query (canal water, lock gates, lock chambers, piers, marinas, moorings, slipways, railings near canal water); cached like the water query; test on a fixture extract
- [ ] 1.2 Reaches: split canal polygons at lock gates, a water height per reach from the DEM, chambers as their own reaches; `locks[]`; schema and validator; tests (a canal with a two-gate lock gives three reaches, upper and lower heights differ)
- [ ] 1.3 Walls: vertical canal walls from the water floor to the bank top through `walls.py` with a `canal` style; terrain cut to the wall line; a paved top at least 2 m wide where no path or road runs; tests
- [ ] 1.4 Railings from OSM, else the pack's railing line rule in `overrides.json` (Ottawa: north of Dow's Lake); tests on both sides of the line
- [ ] 1.5 Docks from piers and moorings at reach height, else the pack's dock rule (Ottawa: east side downtown); tests
- [ ] 1.6 Ottawa Centretown and Glebe re-exported with the canal; the Ottawa Locks flight shows eight steps down to the river; validation report lists reaches and locks

## 2. Game
- [ ] 2.1 `CanalBuilder`: reaches at their heights, stone walls with coping, paved tops, railings (MultiMesh), lock chambers and gates; per chunk under the water roles; tests on reach heights and wall extents
- [ ] 2.2 Docks and moored boats (two or three base-pack hulls, a few per dock run, static); tests
- [ ] 2.3 Bank tops on the pedestrian walk graph; a walker test along the canal top
- [ ] 2.4 Mac screenshots: the Ottawa Locks from the Plaza Bridge, the canal at Pretoria Bridge (walls, railings, docks, boats), south of Dow's Lake (no railings)

## 3. Verification
- [ ] 3.1 Deck benchmark along the canal (Colonel By Drive, autodrive) against main
- [ ] 3.2 A player walks the canal top on the Deck. <!-- playlog note to add once a canal event exists -->
- [ ] 3.3 **Stop: the human walks and drives along the canal on the Deck and says whether it reads as the canal**
