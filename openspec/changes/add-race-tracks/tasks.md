## 1. Importer
- [x] 1.1 `road_classes.json`: `raceway` drivable (3 lanes, one-way unless tagged, 200 km/h, OSM `width` when tagged, `max_grade` 0.20); no traffic, parking, pedestrians, sidewalks, lane markings or street furniture on it; tests
- [x] 1.2 `circuits.py`: facilities (named `leisure=sports_centre`/`leisure=track`, or named with `sport=motor`); the facility's name as `circuit` on raceway edges whose midpoint is inside it (the smallest when nested); a loop's name (its circuit, else its longest named piece's, else "Race track"); unnamed raceway edges on a closed loop take it (unnamed pit lanes and connectors stay unnamed); closed loops chained from one-way pieces; a start line at a mapped timing/start-finish node, else nearest the pit lane exit, else the middle of the longest straight; `lap.v0.json` with every edge `name` on the loop, `name` the loop's name, `id` its slug (`-2`, `-3` for further loops of the same name, longest first), `direction` the unit direction of travel at the start, `half_width_m` half the road width plus 2 m; tests (a synthetic loop split into named and unnamed pieces, and a game test that `LapTimer` stays visible and counts a crossing on the unnamed piece, and hides on an unnamed pit lane)
- [x] 1.3 `elevation.py`: a DEM source table (URL, licence, credit); `hrdem` (the default) and `hrdem-1m`, read from the mosaic files over the region; `--dem` choices from the table plus `synthetic`, `flat` and `none`; the credit in the manifest; no coverage fails the export, naming the source and another; tests
- [ ] 1.3b (with the Nürburgring) `copernicus-30`: a surface model, the lowest valid cell under the ribbon within 15 m along the road (nodata skipped, nearest valid as the fallback); tests, including no coverage
- [x] 1.4 Showroom: the `amenity=parking` lots with their centroid inside the facility, largest first (ties by lower OSM id), listed in `showroom.v0.json` (`lots`); `docs/pack-format/showroom.schema.v0.json` checked by the pack validator; the showroom's stalls against the base catalogue's vehicles in the validation report; tests
## 2. Game
- [x] 2.1 `parked_cars.gd` (`ParkedCars.setup` reads `showroom.v0.json`): the showroom holds every catalogue vehicle once in catalogue order (pack vehicles too), filling the listed lots' stalls in turn, always full, exempt from occupancy and the chunk cap; vehicles past the last stall left out with a warning naming them; a taken car returns to its stall once the player is 100 m away; a pack without the file fills its lots as before; tests
- [x] 2.2 Traffic held to what the nearby roads have room for (`min_lane_m_per_agent`, by class weight); no lane paint on a raceway; wild trees kept out of parking lots (importer); tests
## 3. Calabogie
- [ ] 3.1 Pack repo `Code430Packs/Location-CalabogieOnCa` from PackTemplate; `regions/calabogie.json` (facility outline plus 200 m, `dem: hrdem-1m`); a release built and checked locally before it is locked
- [ ] 3.2 Screenshots: the start line, the lap readout, two of the track's hills
- [ ] 3.3 Deck benchmark on Calabogie
- [ ] 3.4 **Stop: the human drives laps at Calabogie on the Deck**
## 4. Nürburgring (second phase)
- [ ] 4.1 (needs 1.3b) `regions/nurburgring-gp.json` with `copernicus-30` (a German state's 1 m model only after it is added to the source table with its licence checked), in a `Location-NurburgDe` pack repo; screenshots against photos of the same corners
- [ ] 4.2 The Nordschleife: Deck benchmark (`scripts/deploy-deck.sh`, default preset) giving its load time ("map loaded in N ms"), peak memory and frame time on the loop; **the human decides** from those whether it goes in, and the decision is noted here
- [ ] 4.3 **Stop: the human drives the Nürburgring on the Deck**
## 5. Later (follow-up changes, not this one; human, 2026-10-23: "put kerbs and gravel traps as later todos so we remember"). They do not block archiving: before archiving, each becomes its own proposal or stays on the backlog
- [ ] 5.1 Kerbs: the red and white kerbs on the apexes and exits (OSM rarely maps them; from the track's curvature, or mapped `barrier=kerb` where present), with a rumble the car feels
- [ ] 5.2 Gravel traps: run-off areas outside the corners (OSM `surface=gravel` areas where mapped), with grip and drag that slow a car that runs wide
- [ ] 5.3 Tyre walls, grandstands and pit buildings beyond OSM's building outlines
- [ ] 5.4 AI racers or a race mode; a lap leaderboard across players
