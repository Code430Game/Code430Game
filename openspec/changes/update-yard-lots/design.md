# Design: update-yard-lots

## Approach
1. Group houses by the street and side their front wall faces.
2. Within a group, in order along the street, put a side line halfway between neighbours,
   perpendicular to the frontage. A wide gap gives each house at most MAX_SIDE_M; the rest stays
   shared ground as today.
3. Depth runs back to the middle of the block, capped at LOT_REACH_M.
4. Where two groups' lots overlap (block corners), the group with the longer frontage keeps the
   ground and the other's lots are cut to it along a straight line.
5. Subtract roads, driveways, paths, buildings, parking and water as today, then split into front,
   back and side as today.

## Alternatives
- Straightening the existing cells afterwards: the wedges come from which land belongs to whom, so
  straighter edges would still be wedges.
- Setting lots by hand in the playground generator: Ottawa would keep its odd yards.

## Risks
- Ottawa's blocks are irregular. The fallback keeps today's shape, and the counts of square, angled
  and fallback yards go in the validation report so a bad district is visible.
