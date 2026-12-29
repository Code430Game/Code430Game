# Design: add-climbing

## Finding the edge
Only while the player is in the air and the stick points at something:
1. Cast the body forward in the stick's direction, at chest and at knee height, for a wall.
2. Cast down just past the wall for its top. It must be level enough to stand on, or thin.
3. Check headroom over the top. A thin top with standing room beyond is climbed **over**; a top
   deep enough for the player is climbed **onto**.
The world is not tagged: whatever collides can be climbed, so Ottawa and downloaded packs work
without a new export.

## The move
The player is carried along up, then forward, over 0.4 to 0.9 s by height. Collision stays on for
the end position, which is checked again before the player is let go. A hit, a net or the edge
moving away drops the player on the side they came from.

## Risks
- **Getting where players must not be.** A climb never ends inside a building's walls, past the
  district's edge or behind a closed garage door; the end position is checked against those.
- **Roofs without collision, or with holes.** Low buildings are tested by standing on each kind of
  roof the game builds; one that cannot hold a player is not climbable until it is fixed.
- **Getting stuck on a roof.** The player can always drop off an edge; fall damage is as today.
- **Climbing by accident** when jumping beside a wall: the stick must point within 45 degrees of it.
