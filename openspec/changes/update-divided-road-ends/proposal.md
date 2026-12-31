# Change: Divided roads narrow before they end

## Why
Where a highway becomes an ordinary street, both of its carriageways are drawn to one point. Each
is 10 m wide, so for the last 50 m the two directions lie on top of each other and share the same
ground. The step that lines a dividing road up with its street (update-junction-surfaces, #78) does
nothing when a carriageway is wider than the street's half. Both ends of the playground's highway
show it, and so do 44 places in the Ottawa maps, by 10 m or more.

## What Changes
- A carriageway wider than its side of the street drops to that side's lanes over a short throat.
  The game already tapers a road, its lines and its traffic down to a narrower one.
- The two carriageways are pushed apart, each to its own right, until their surfaces clear each
  other the whole way, with a median that opens up between them.
- The proving ground is regenerated. Ottawa's maps get this at their next export.

This clears the 8 places in Ottawa with three roads at the node. The 36 with four or more, and #472
(a lane-count step where a ramp leaves Highway 417), are for `add-lane-transitions`.

## Impact
- Affected specs: road-network
- Affected code: `tools/osm_import/forks.py`, `road_classes.json`
- Deck frame time: no new drawing; a few more road vertices at each end.
- Co-op: static map data, the same for every peer.
- Pack format: unchanged. The throats are ordinary nodes and edges.
