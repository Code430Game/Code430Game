# Change: Jump and climb (add-climbing)

## Why
The jump reaches 1.2 m and nothing taller can be climbed: a 1.6 m yard fence shuts the player in
or out (#281), and cars, sheds and low roofs cannot be used to get away or get a better view.
Human, 2026-12-29: "Jump climb fence, jump climb low buildings, jump climb onto cars, etc."

## What Changes
- Jump, and while in the air hold the stick towards something: the player catches its edge and
  climbs. There is no new button. Letting go of the stick, or pointing away, is a normal jump.
- What can be climbed, by the height of its top above the player's feet when they jump:
  - **Over:** fences, hedges, low walls and barriers. The player lands on the other side.
  - **Onto:** cars, vans and trucks, sheds, garages and other low buildings, containers, porch roofs
    and raised ground. The player stands on top.
- The player reaches 2.6 m: a jump plus an arm's reach. A taller roof is reached in steps, for
  example from the ground to a car to a shed roof.
- A parked or nearly stopped vehicle can be climbed; a moving one cannot. If it drives off with the
  player on top, they slide off.
- Officers on foot climb fences and low walls between them and the player, a little slower than the
  player. A player on a roof they cannot reach is watched and shot at from below, as today.

## Impact
- Affected specs: `climbing` (new)
- Affected code: `game/actors/player/player.gd`, `player_config.gd/.tres`, the police officer's
  movement, `RemotePlayer`, `docs/controls.md`
- Animation: `ClimbUp_1m` from Universal Animation Library 2 (CC0), stretched for taller edges; a
  vault over a fence is made from it and the jump
- Performance: a few physics queries only while a player is in the air and pushing; officers test at
  most once per stuck check. No rendering work, so `deck` and `high` are the same
- Authority: each peer owns its player's climb, and its position and pose replicate as walking does;
  a vehicle climbed onto keeps its owner. The host owns officers. When a peer leaves mid-climb its
  player goes with it, as today
