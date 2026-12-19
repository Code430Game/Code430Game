# Design: add-map-survey

## No model in the loop
Every check is a rule over data the game already has (the road graph's edges and junctions,
the sidewalk builder's strips, collision) or over the physics of a car or walker following
those edges. A local model adds nothing a rule can't say better and makes runs differ. The
only reader that reasons is whoever reads `summary.md`, and it is sized for that.

## Order of passes
Geometry first: no physics, seconds per district, and it finds the faults by construction
(ends that don't meet, steps, holes). The drive and walk passes find what geometry misses
(what a tyre actually catches on, where a car gets wedged) and confirm geometry's hits: a spot
both passes report ranks above one only geometry reports.

## Covering every edge
The drive pass doesn't need a shortest tour. It takes edges in a greedy order (the nearest
undriven edge from where the car is, by graph distance), drives each from end to end through
the junctions at both ends, and teleports when the nearest undriven edge is more than 300 m of
driving away. Cycle lanes are driven along their own strip, offset from the road's centreline,
because that is where the reported damage happens.

## Speed
Headless with `Engine.time_scale` raised and `physics_ticks_per_second` kept, so physics stays
the same per tick; the run measures how fast it can go without the car's behaviour changing
(the same hits at 1x and the chosen speed on one district) and fixes that speed.

## Merging and ranking
Hits within 5 m of one another and of the same type are one spot. A spot's rank is: holes and
falls, then stuck, then damage (by amount), then steps (by height), then bumps and gaps;
hits found by two passes move up. `diff.md` matches spots between runs by type and 5 m.

## Seeing it
The legend already lists places by kind with a Tester-only Go to. Map problems is one more
kind, filled from a summary file, so warping, the map pin and the list come for free. Markers
in the world are unshaded coloured posts, Tester options only, never in a player's game.
