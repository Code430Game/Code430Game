# Change: The playground's suburbs, drawn again from scratch

**Status: proposed 2026-12-29. The human chose concept C of three ("For the suburbs C. Its more
dynamic and will be a little more fun than another loop.") and asked for one more bridge ("Lets add
an extra bridge.").**

## Why
The suburbs (south of the river) are still a grid with a few bends. The human asked for suburbs like
real ones: a few main roads, and between them streets that bend and have two ends, "so the traffic
needs to slow down naturally". A first sketch that added crescents to the grid changed too little, so
the area was planned again from only the highway, its ramps, the railway and the river bridges.

## What Changes
The layout is `layout.png` (streets as data in `layout.json`).
- **Two old country roads cross at a roundabout (Old Cross)**, and each area round them was built in
  a different era: a 1900s village, a 1920s row, 1950s sweeps, 1970s crescents, 1980s, 1990s, 2000s
  and 2010s areas. They differ in street pattern, lot width and house type, so a player knows where
  they are without the map.
- **Main roads carry the traffic; residential streets bend and have two ends.** Loops of several
  sizes: 4.0 km (River Road and Concession Road), 3.2 km (its east half), 1.4 km (the village), 0.9 km (over
  the railway) and the one-way ring round Regent Park.
- **A third road bridge in the middle.** Tenth Street, which already comes down past the highway's
  city ramps, goes on over the river to Cross Boulevard. Until now only Mill Bridge and East Bridge,
  1.4 km apart, crossed the river besides the highway.
- **The suburbs reach the river.** River Road runs along the water behind a green strip about 30 m
  wide with a continuous path; its old line stays as Old River Road.
- **Old Cross is about 60 m across**, in line with the trumpet's exit road, so the ramp piece the
  human wants on its island has a straight run-up and a clear landing.
- **Houses stand only on a block's two long sides**, their yards meeting on one line in the middle
  (update-yard-lots).
- **The railway keeps a road bridge and a level crossing**, on a new small loop south of the tracks.
- **Three footbridges**: over the river, and over the main road to each station. The importer
  already builds a deck for a footbridge; it skips low ones over water, which is fixed separately.
- **The gang leaves the suburbs.** Its turf moves downtown, to the old streets west of the
  roundabout, between the two main roads that come from it and from the loop (x -960 to -700, z -400
  to -270). The human wanted a main road as its border. Eight small blocks full of buildings replace
  one open block; the area looks run down (empty shops, warehouses, alleys). One of them becomes its
  hideout when `add-gang-hideouts` is built.

## What stays
The highway and its ramps, the lap and its timer, the river, Mill Bridge and East Bridge, the railway
and its stations, and all of downtown. No pack format change.

## Impact
- Affected specs: proving-ground (ADDED Suburb Streets, River Crossings, Gang Turf Downtown). The
  requirements of `update-playground` still hold; its one-way ring is now round Regent Park.
- Affected code: `tools/proving_ground/` (`roads.json`, `layout.py`, `dressing.py`), the committed
  pack, `turf.v0.json`, and the game tests that name suburban streets, ways or places.
- Frame time: about the same number of houses as today in the same area. The Deck benchmark decides:
  no worse than 25 ms on average.
- Authority model and co-op: none; map data only.
- Replaces the suburban part of `update-playground`, including Cross Park and its ring.
