# Change: Firefights reward cover

**Status: proposed 2026-12-07 (human, after Deck play: "I don't overly think it should be fair in the open. So when I am facing all the cops it's, get in a car, get out. Or run down an alley so there's less. I think maybe they should check to make sure they do not shoot each other so running down an alley actually works. However, I wonder if we update the proving area to be more of a block of buildings. Add some tree or park area … a little strip mall with some fastfood style buildings").**

## Why
Every gang and police shot that is fired hits. Measured headless on 2026-12-07: a player standing
in the open 12 m from a gritty crew of six is down about 4 s after the first hit. That is
meant to be dangerous; the trouble is that the ways out do not work. Officers fire whenever
the player is within 22 m, with no line of sight and no check for another officer in the
way, so they shoot through walls and through each other, and an alley gives no cover. Gang
members do check for a friend in the line, but still never miss. The proving ground's turf,
where the gang is tested, is a 200 × 150 m block with one apartment building and a corner
store: open ground with nowhere to go.

## What Changes
- **Line of fire (police):** an officer fires only with a clear line of sight to the player
  (the gang's sight ray) and no other officer within 0.8 m of the line, as gang members
  already check. Officers who cannot fire move to get a line, as they already chase.
- **Misses (gang and police):** each shot rolls a hit chance that falls with distance
  (configured, about 0.7 at 7 m to 0.25 at the fire range) and with the player's speed
  across the shooter's view (running or driving lowers it). A miss is still heard and seen
  (muzzle flash, sound, a ricochet puff near the player) but does no damage. The open stays
  dangerous; a car or an alley is the way out.
- **The proving ground's turf block:** rebuilt from open ground into a dense block: buildings
  around its edges with two service alleys through it, a small strip mall with three
  fast-food style buildings facing a parking lot, and a pocket park with trees. The turf and
  its crew keep their place; the generator and the committed pack are regenerated.
  The generator also writes a storefronts input for its shops and food places (it never had
  one), so the fast food and the rest of the proving ground's shops get signs.
- **Stray shots (added 2026-12-07; human: "Killer. That's awesome"):** a miss is a real shot
  that carries on past the player along the missed line to the weapon's range: it hits the
  first thing there. A pedestrian is knocked down (an ambulance comes, people nearby flee), a
  car takes bullet damage, a wall or window takes a mark, a gang member hit by a police stray
  is hit as by any shot, and an officer hit by a gang member's stray turns the police on that
  member (crossfire). People and cars are found through the world occupancy grid, since most
  pedestrians have no physics bodies: the grid gains a query along a line. The
  friend-in-the-line check stays on each side's own list (a handful of nodes).
- **Aim settles (added 2026-12-07; human: "aiming when you're moving it's worse and gets
  better as you stand still is a good idea"):** each shooter's aim starts poor when they first
  get a line on the player and improves while the line holds; the player moving across their
  view, or breaking the line, sets it back. The same settling applies to the player's own aim
  (spread while moving, tightening while still), sized so a still, settled player aims as
  true as today. Shooter skill (police steadier than the gang, the leader better than the
  crew) scales both.
- **Not in this change:** cover-seeking AI for officers or members, a shooter cap, the
  Ottawa Market turf, player skills and perks (add-player-skills).

## Impact
- Affected specs: `combat` (line of fire, misses, stray shots, aim settling), `proving-ground` (the turf block).
- Affected code: `game/actors/police/police_manager.gd`, `police_config.json`;
  `game/actors/factions/faction_manager.gd`, `faction_config.json`; `tools/proving_ground/`
  (`layout.py`, `dressing.py`) and `packs/proving-ground` regenerated; tests in
  `test_police.gd`, `test_factions.gd`, `tools/tests/test_proving_ground*.py`.
