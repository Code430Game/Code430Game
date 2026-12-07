# Change: Rail

**Status: proposed 2026-10-02 (human asked for a slate of proposals that other agents can pick up in fresh contexts; rail was asked for on 2026-10-02).**

## Why
Ottawa's downtown is stitched together by the Confederation Line: a tunnel under Queen Street
with Lyon, Parliament and Rideau stations, surfacing at Pimisi on the Flats to the west and
past uOttawa to the east. The importer only queries `highway=*`, so none of it exists: no
tracks on the Flats, no platforms, nothing moving on the line. Trains crossing the view every
few minutes are the kind of texture that makes a real city read as real.

## What Changes
- **Importer stage `rail`:** a second Overpass query for `railway` ways (`rail`, `light_rail`,
  `subway`, `tram`), `railway=platform` ways and `railway=station` / `public_transport=station`
  nodes. Tracks are projected and height-sampled like roads (surface tracks flatten the terrain
  under a narrow margin; `tunnel=yes` or `layer<0` tracks sit below ground at the road-tunnel
  depth rule) and exported to a new `rail.v0.json`: `tracks[]` (polyline, kind, layer, tunnel,
  bridge, name, service, osm_way_id), `stations[]` (position, name, underground, platforms),
  `lines[]` (connected track components of one kind with their stations in order, a default
  headway, dwell and speed). Rail never enters the road graph or the lane graph.
- **Trenches (added 2026-12-07; human: "we also have a recessed transit way that will be
  filled out with the train addition — Light rail"):** much of Line 1 outside the tunnel runs
  below street level in the old Transitway trench (along Scott Street past Hintonburg and
  east past uOttawa). Tracks tagged `cutting=yes`, or whose DEM height sits more than 2 m
  below both sides 10 m out, are cut into a trench: vertical retaining walls on both sides
  (through `walls.py`, a `rail_cut` style), a level floor at track height, and the terrain
  outside left at street level. Roads and paths that cross over keep their bridges. Stations
  in a trench (Bayview, Tunney's Pasture, Lees) get their platforms at the floor.
- **Walls along the line (added 2026-12-07; human: "there are also retaining walls along most
  of the route, but they do disappear"):** outside the trenches too, the line is mostly walled
  off from the ground beside it, but not everywhere. Each side gets a wall wherever the ground
  beside the track bed stands more than 1.5 m above or below it, by the same sampling as the
  road retaining walls (every 2 m, short stretches dropped), and none where the ground is
  level with the bed, where a fence runs instead. Walls start and stop along the route as the
  ground does.
- **The tunnel, open and drivable (stage 2; added 2026-12-07; human: "underground items …
  would be interesting if we kept open and driveable since there are some good escape routes
  in GTA through the subways"):** the Confederation Line tunnel under Queen Street is built as
  a real tube instead of hidden: floor with the tracks set flush, walls, ceiling, emergency
  lights, and open portals at both ends. The player can drive and walk in at a portal and out
  at the other. Lyon, Parliament and Rideau get their platforms in the tube, with stairs up to
  street entrances on foot. Trains run through it and hit a car on the tracks like a bus.
  Underground, police lose sight of the player by the existing sight rules and the helicopter
  cannot track them, so it is an escape route; officers who saw the player go in may follow
  on foot or by car. Traffic never routes through it. The lighting and dressing reuse
  add-underpass-interiors where that change has landed.
- **Game:** `TrackBuilder` draws surface track ribbons per chunk (ballast bed, two rails, ties
  at LOD0; a flat strip at LOD1) under a new `rail_lod0` NEAR role; tunnel tracks are not
  drawn until stage 2 opens the tunnel. `StationBuilder` draws surface platforms (slab, canopy, name sign) at surface
  stations; underground stations get nothing yet. Where a track and a road share a node
  (`railway=level_crossing`) the rails are laid flush across the road surface and the ballast
  is dropped inside the ribbon.
- **Trains:** a `RailManager` (host-simulated, like `TrafficManager`) runs trains along each
  line in both directions at the line's headway, dwelling at stations. Each train is one
  scene (`train.tscn`: N car bodies from `train_mesh.gd`, `AnimatableBody3D` per car) since
  there are only a handful; trains inside tunnels are hidden. Trains stop for nothing; a
  player car on a level crossing is hit like hitting a bus. Trains cannot be entered or taken.
  Clients receive train state in a snapshot alongside traffic.
- **Not in this change:** riding trains, timetable
  editing, crossing gates and warning lights, platform crowds, tram street-running rules.

## Impact
- Affected specs: `rail` (new).
- Affected code: `tools/osm_import/fetch.py` (second query), `rail.py` (new), `pipeline.py`,
  `pack.py` (flatten under surface tracks, write `rail.v0.json`), `docs/pack-format/rail.schema.v0.json`
  (new), `tools/tests/test_osm_rail.py`; `game/world/rail/` (new: `rail_data.gd`, `track_builder.gd`,
  `station_builder.gd`, `rail_manager.gd`, `train_mesh.gd`, `train.tscn`), `map_pack.gd`
  (role `rail_lod0`), `pack_builder.gd`, `core/net/world_sync.gd` (train snapshot),
  `play_testbed.gd`, `game/tests/test_rail.gd`; the Ottawa pack re-exported.
- Co-op: the host owns every train; clients mirror from the snapshot. A train is never owned
  by a client, and nothing changes when a peer leaves.
- Tone: rail carries no authored content and reads no mode flags. Station names come from OSM.
- Performance: one more ribbon role per chunk and at most six train scenes of four cars each,
  about 2k triangles per car. The Confederation Line adds roughly 3 km of surface track in the
  district. Deck measured before the gate.
