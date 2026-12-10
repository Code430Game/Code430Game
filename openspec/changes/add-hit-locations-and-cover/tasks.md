## 1. Hit locations
- [x] 1.1 A shot's place on the body (head, torso, legs) from the player's hit point; NPC hits pick a
      place by configured weights and skill; tests
- [x] 1.2 Damage multipliers by place in config (head ×3, torso ×1, legs ×0.7) for members, officers,
      walkers and the player; clean still tags out without gore; tests
- [x] 1.3 Play log `location` on `player_hit` and `person_hit`

## 2. Cover
- [ ] 2.1 A landed shot rays from the muzzle to its place; anything solid in the way takes the shot
      (mark, car damage) instead of the person; `shot_covered`; tests
- [ ] 2.2 A driver is covered below the window line by their car; head and shoulders still exposed;
      tests
- [ ] 2.3 Crouch: an input, the body lowered, its collision and the camera lowered, moving at a walk;
      covered behind a car or low wall; tests

## 3. Check
- [ ] 3.1 `scripts/ci-local.sh`; Deck build
- [ ] 3.2 **Stop: the human fights the gang from a car and from behind one, and lands headshots, on the
      Deck**
