# Change: Roads change their number of lanes gradually

## Why
A road that gains or loses lanes at an intersection does it in one step: the edge of the road jumps
sideways, up to 14 m on Albert Street. The game already tapers a road where one piece simply
follows another, and where a ramp leaves, but not at an intersection. In the Ottawa maps 227
places step by a lane or more (Centretown 174, the Glebe 33, Hintonburg 20). On top of that,
opposite directions still share ground where a divided road meets an intersection of four or more
roads; `update-divided-road-ends` only covers places with three.

## What Changes
- A road that continues through an intersection with fewer lanes SHALL narrow (or widen) over a
  distance set by its speed, beside the intersection, not inside it.
- Lines and traffic follow: the outer lane merges before the road narrows and opens after it widens.
- Turn lanes stay: a lane that exists only to turn at the intersection runs all the way to it.
- Opposite one-way halves of a divided road are kept apart at an intersection of any size.
- Checks run on the real Ottawa maps as well as the playground, so the rules fit real roads: a
  report counts lane steps and shared ground per map, and a map may not get worse.
- The playground gets one of each: a street that loses a lane, one that gains one, one with a turn
  lane, and a divided road through a four-way intersection.

The game already narrows a road, draws its lines and merges its traffic wherever two pieces meet
end to end. So the importer adds a node of its own beside the intersection and gives the short piece
between them the lanes that carry on; nothing in the game changes.

#472 (a pinch where a ramp leaves Highway 417) is fixed as part of this. The road beside the ramp lost
both its shoulders, because on a grade the next piece of the same road counted as another road at
another height.

## Impact
- Affected specs: road-network
- Affected code: `tools/osm_import/transitions.py` (new), `forks.py`, `shoulders.py`, `graph.py`
- Depends on: `update-divided-road-ends`
- Deck frame time: no new drawing; a few more road vertices near intersections. To be measured.
- Co-op: static map data, the same for every peer.
- Pack format: unchanged. Ottawa's maps need a new export for the parts done in the importer.
