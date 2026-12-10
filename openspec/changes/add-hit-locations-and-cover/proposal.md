# Change: Where a shot lands: headshots, and cover that stops shots

**Status: proposed 2026-12-10 (human, after playing on the Deck: parked beside the gang and was shot
dead in the car; "could we just expand the idea that the car is cover and you could crouch behind one
... if it's below the waist then it's counted as cover"; and "headshots should count as more damage.
I shot multiple gang members in the face, which feels like a one shot kill vs a 3-4 shot kill.")**

## Why
A shot that lands does the same damage wherever it lands, and nothing between the gun and the body
stops it once it is rolled as a hit. Sitting in a car gives no protection (the gang shot the player
dead in a parked car), a head shot takes as many hits as a body shot (a gang member takes three to
four), and there is no way to duck behind anything.

## What Changes
- **Hit locations.** Every landed shot has a place on the body: head, torso or legs.
  - The player's shots already trace a ray to the point they hit, so the place is where they aimed.
  - NPC shots (gang, police) are rolled as hits or misses (ShotOdds); a hit now also picks a place,
    mostly the torso, sometimes the legs, rarely the head (weights in config, by shooter skill).
- **Damage by location.** Per location multipliers in config: the head ×3 (one shot downs an ordinary
  member, two a leader at the default damage), the torso ×1, the legs ×0.7. In clean a head hit still
  only tags out, with no gore; the multipliers only change how many hits that takes.
- **Cover stops shots.** A landed shot travels from the muzzle to its place on the body; if something
  solid is in the way (a car's body, a wall, a low wall), the shot hits that instead: its mark, any
  car damage, and no harm to the person.
  - **In a car,** the doors and body cover a driver below the window line, so shots at the legs and
    lower body hit the car; the head and shoulders, behind glass, can still be hit (glass does not
    stop a shot in this change).
  - **Crouching** (new): a crouch button lowers the body. Behind a car or a low wall most of it is then
    covered; what rises above the cover can still be hit. Crouched, the player moves at a walk.
- **The same rules for everyone:** officers and gang members are hit by location and covered by what
  stands between them and the shooter; NPCs choosing to crouch behind cover is a later change.
- **Play log:** `player_hit` and `person_hit` gain `location`; a shot stopped by cover is
  `shot_covered` (who was shot at, by what).

## Not in this change
- NPCs seeking cover or crouching on their own.
- Glass that stops or slows shots; damage to the person in a car through the door.
- Leaning or blind fire.

## Impact
- Affected specs: combat (ADDED Hit Locations, ADDED Cover Stops Shots), player-character (ADDED
  Crouching).
- Affected code: `game/actors/combat/shot_odds.gd` (picking a place, the cover ray), `shooter.gd`
  (the player's hit point to a location), `faction_manager.gd` and `police_manager.gd` (damage by
  location; their shots against the player through cover), `play_testbed.gd` (the player's damage),
  `player.gd` (crouch: input, lower body, collision, the camera), the weapons/combat config, the
  controls data and `docs/controls.md`, `events.json` and the report schema.
