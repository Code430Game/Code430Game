# Change: Climb over fences (add-fence-climbing)

## Why
Back yards are fenced at 1.6 m and the jump reaches 1.2 m, so a player on foot is shut in or shut
out. Reported in #281 for the player and the police. Square yards (`update-yard-lots`) make more
straight fences to cross.

## What Changes
- Jump, and while in the air hold the stick towards a fence: the player catches the top and climbs
  over. There is no new button. Letting go of the stick, or pointing away, is a normal jump.
- Works on yard fences, hedges and low walls whose top is between the step height (0.35 m) and
  2.0 m above the ground, with room on the other side.
- Officers on foot climb a fence between them and the player, a little slower than the player.
- Not in this change: climbing onto cars, sheds and low buildings. The rules are the same, so they
  can follow.

## Impact
- Affected specs: `fence-climbing` (new)
- Affected code: `game/actors/player/player.gd`, `player_config.gd/.tres`, the police officer's
  movement, `RemotePlayer`, `docs/controls.md`
- Animation: `ClimbUp_1m` from Universal Animation Library 2 (CC0, licence kept with the download)
- Performance: a few physics queries only while a player is in the air and pushing; officers test at
  most once per stuck check. No rendering work, so `deck` and `high` are the same
- Authority: each peer owns its player's climb, and its position and pose replicate as walking does.
  The host owns officers. When a peer leaves mid-climb its player goes with it, as today
