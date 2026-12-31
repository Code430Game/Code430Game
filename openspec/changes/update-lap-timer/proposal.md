# Change: Laps count either way round

## Why
The playground's loop is a two-way road, but its timer only counted laps in one direction, so a
whole lap driven the other way showed nothing. Any moment off the loop also threw the lap away.

## What Changes
- A crossing counts the way traffic runs on the road under the player: either way round a two-way
  or divided loop, one way only on a race track.
- A lap ends when the line is crossed the same way it started.
- Up to 10 seconds off the loop keep the lap running.

## Impact
- Affected specs: proving-ground
- Affected code: `game/world/lap_timer.gd`
- Deck frame time: none measurable; the same one road lookup per frame.
- Co-op: unchanged. Each player's timer is local to that player.
- Pack format: unchanged.
