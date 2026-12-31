# Change: The playground's city blocks are filled like Ottawa's

## Why
The human (2026-12-29) found the playground's upper city "a bit chaotic": buildings of odd sizes round
the edge of each block and a hollow middle, "a huge courtyard" in the blocks above the new gang turf.
Ottawa's downtown blocks, compared at the same scale, have unbroken rows of shops on the main streets,
large buildings and parking lots in the middle (about 8 % of the block), and short dead-end lanes.

## What Changes
- **Inlet streets of shops.** Dead-end lanes come into eight hollow blocks from the side, with shops
  down both sides of each. They add to a block: the shops and flats round its outside stay (the
  human: "leave the outside density and add internal density").
- **Fuller rows downtown.** Where a building does not fit in a row, a narrower, lower one fills the gap.
- **Sidewalks downtown,** from the curb to the shopfronts round every block, with crosswalks at the
  traffic lights, where there was grass.
- **A supermarket with its lot** fills the courtyard block north of it.
- **Parking lots** in the middle of the other hollow blocks, each with a driveway to its street.
- **Access lanes** between the backs of the rows, through to the streets at both ends.
- **The station side.** Harbour Street, where the raised station is planned, gets shops across from
  the platforms, a station parking lot, and lots between its warehouses.
- **A shop opens on the street in its address** when its building stands between two streets. The
  importer used the nearest face, so the inlet's shops opened on the street behind them. Applies to
  every map at its next export.
- **Rows west of the loop:** unbroken shops on the avenues, flats and shops on the side streets.

## Impact
- Affected specs: proving-ground, street-dressing
- Affected code: `tools/proving_ground/{roads.json,layout.py,dressing.py}`,
  `tools/osm_import/storefronts.py`, the generated region and pack
- Deck: more buildings downtown and more parked cars. Benchmarked before merging.
- Authority model and tones: none; map data only.
