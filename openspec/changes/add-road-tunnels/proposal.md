# Change: Road tunnels

**Status: proposed 2026-12-24 (human: "Adding the tunnels for the service roads"; reports #378, #379, #444).**

## Why
Pedestrian tunnels are dug and built as passages (street-dressing, Underpasses), but road
tunnels get nothing: the importer sinks a `tunnel=yes` road below the ground and leaves the
terrain over it uncut, and the game draws the road surface inside the hill. Cars drive into
the hillside at the portal (#444), the surfaces at the mouth are open (#378), and where the
cover is thin the road shows through (#379). Centretown alone has 36 tunnel road edges:
Boulevard Maisonneuve under Place du Portage, Daly Avenue, the service road under Wellington
Street by the river, and short parking and service ramps.

## What Changes
- **Importer (`osm_import.underpasses`, extended to roads):** for every tunnel road edge, the
  cover over each polyline point is the highest of the natural terrain and any ground road
  over it (the same surface intersection the pedestrian roof limit uses). An edge with at
  least `MIN_COVER_M` of cover over most of its length is exported with `profile: "tunnel"`
  and per-point `top` (the cover less the roof gap), and a `cut` flag per segment. A segment
  is cut at the portals (the first and last `ROAD_PORTAL_M`) and wherever the cover across
  the passage is too thin to stay over its ceiling; there the terrain within half its width
  plus `TUNNEL_MARGIN_M` is set to the road bed with no blend, the strip the game cuts out.
  Elsewhere the segment is buried: the hill or the street above is the roof and the ground
  is left exactly as it was, so nothing of the tunnel shows from above.
  An edge under a building footprint for most of its length (a parking ramp into a garage) is
  left as it is: the garage builder's job, not this one; so is a tunnel parking aisle (an
  underground garage's ramp or aisle). An edge with less cover is exported
  without a profile and the terrain is flattened to it like an open road (a cutting).
- **Game (`RoadTunnelBuilder`, sharing the underpass builder's geometry):** for each tunnel
  edge, every segment gets the inside of a passage: walls just outside the road edge, a
  ceiling at `min(top, road + HEADROOM_M)` and a floor. Over cut segments only, the terrain
  strip is cut (`terrain_holes`), the walls are thick (to the cut edge) and stand to the
  cover, and a terrain-coloured roof top covers the cut; a headwall from the ceiling up to
  the cover closes each end of a cut stretch (the portals, and where it meets buried). The
  road ribbon itself is unchanged. Everything carries collision and is built per chunk with
  the roads, in both presets.
- **Pack format:** road graph edges gain three optional fields, `profile` and `top` (the same
  names pedestrian ways use) and `cut` (a boolean per segment; missing means all cut). Additive and optional: older packs load and draw as before.
- **Not in this change:** retaining walls for road cuttings, tunnel lighting, tunnels under
  buildings, the helicopter searchlight through roofs (#387).

## Impact
- Affected specs: `road-network` (new requirement: Road Tunnels).
- Affected code: `tools/osm_import/underpasses.py`, `tools/osm_import/pack.py` (terrain strip
  for tunnel roads), `tools/osm_import/export.py` (edge `profile` and `top`),
  `docs/pack-format/` (road graph schema), `game/world/roads/road_graph.gd` (read the fields),
  `game/world/roads/road_tunnel_builder.gd` (new), `game/world/packs/map_pack.gd` (holes and
  the per-chunk tunnel meshes with collision).
- Data: Ottawa packs re-exported (Centretown, Glebe, Hintonburg) with the October OSM cache.
- **Performance (Deck):** a few hundred triangles per tunnel, in NEAR chunks only; no lights,
  no new materials (the underpass material). No frame-time change expected.
- **Authority (co-op):** static world geometry built identically from the pack on every
  machine; no replicated state.
