# Scale road tapers with speed

## Why

Where a road gains or drops a lane, the ribbon narrows over a fixed 25 m. On a 100 km/h highway
that is under a second of travel, so lane drops look and drive abrupt.

## What Changes

- The taper length comes from the wider edge's speed: 25 m at 50 km/h or slower (and unknown
  speed), 80 m at 100 km/h or faster, linear in between, still capped at half the edge.
- The ribbon (both LODs), lane markings, traffic lanes and the merge yield line all use that one
  per-edge length.

## Impact

- Specs: road-network.
- Code: `road_mesh_builder.gd`, `road_geometry.gd`, `marking_builder.gd`, `lane_graph.gd`,
  `traffic_manager.gd`.
- No pack or schema change; both graphics presets share the geometry; no replicated state.
