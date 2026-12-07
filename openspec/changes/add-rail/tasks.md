## 1. Importer
- [ ] 1.1 `fetch.py`: railway query (ways, platforms, station nodes) cached beside the highway extract; `rail.py`: project, height, tunnel and bridge flags, lines with ordered stations, timetable defaults; validation report counts; tests on a fixture with one surface line, one tunnel and one level crossing
- [ ] 1.2 `pack.py`: flatten terrain under surface tracks, write `rail.v0.json`; schema in `docs/pack-format/`; pack validator accepts it; golden test; Ottawa pack re-exported (expect the Confederation Line surface on the Flats and east of uOttawa, the tunnel under Queen, Pimisi and uOttawa as surface stations)

- [ ] 1.3 Trenches: `cutting=yes` tracks and tracks well below the DEM on both sides get a walled cut (`walls.py` `rail_cut` style), a level floor at track height and the terrain kept at street level outside; trench stations at the floor; tests on a fixture cut with a road bridge over it; Ottawa packs re-exported (the Line 1 trench along Scott Street and east past uOttawa)

- [ ] 1.4 Line walls: a wall on each side wherever the ground beside the bed is more than 1.5 m above or below it (road-wall sampling, short stretches dropped), a fence where level; tests on a fixture where the wall starts, stops and starts again; Ottawa packs re-exported

## 2. Game
- [ ] 2.1 `RailData` loads `rail.v0.json`; `TrackBuilder` ribbons (LOD0 ballast, ties, rails; LOD1 strip; flush rails across level crossings) under the `rail_lod0` role; `StationBuilder` platforms, canopies and name signs; tests on triangle counts and crossing heights
- [ ] 2.2 `RailManager` and `train.tscn`: trains per line and direction at the headway, station approach and dwell, hidden in tunnels, bodies that hit the player's car; `--trains=` debug share; tests on spacing and dwell
- [ ] 2.3 Co-op: train snapshot in `world_sync.gd`, client mirror; test on round trip
- [ ] 2.4 Mac screenshots: a train on the Flats at Pimisi, the east portal by uOttawa, the trench along Scott Street from a bridge over it

## 3. The tunnel, open (stage 2)
- [ ] 3.1 Importer: the tunnel as a tube (centreline, width for two tracks, floor height from the track, portals where it meets the surface or trench); Lyon, Parliament and Rideau platforms and their street entrances from OSM (`railway=subway_entrance`, `entrance=*`); schema; tests; Ottawa packs re-exported
- [ ] 3.2 Game: `TunnelBuilder` floor with flush tracks, walls, ceiling, emergency lights, open portals with collision; underground platforms and stairs to street entrances; the player can drive portal to portal and walk station to street; tests (a car driven in one portal comes out the other; a walker climbs from a platform to the street)
- [ ] 3.3 Trains in the tube are drawn and hit a car on the tracks; tests
- [ ] 3.4 Escape: police lose sight underground by the sight rules, the helicopter cannot track the player in the tube, officers who saw the player enter may follow; traffic never routes through; tests (a 3-star chase into the tunnel loses sight; the helicopter's spotlight drops)
- [ ] 3.5 Mac screenshots: the west portal, a car in the tube, Parliament platform
- [ ] 3.6 Deck benchmark driving through the tunnel against main
- [ ] 3.7 **Stop: the human escapes a chase through the tunnel on the Deck and says whether it plays as an escape route**

## 4. Verification
- [ ] 4.1 Deck benchmark (`--benchmark=30 --autodrive`): frame avg and p99, GPU, draw calls against the bus round's 9.9 / 13.3 / 8.9 / 413
- [ ] 4.2 **Stop: human watches a train pull into Pimisi and crosses the tracks on the Deck**
