## 1. Fences and walls (first PR)
- [ ] 1.1 Find the edge while in the air; tunables in `PlayerConfig`; tests on a fence, a hedge, a wall too tall, no room beyond, stick released, stick pointing away
- [ ] 1.2 The move over, with `ClimbUp_1m` mapped to the 11 bones; no aiming or shooting during it; a hit or a net ends it
- [ ] 1.3 Remote players show it; `player_climbed` play log event with what was climbed; `docs/controls.md`

## 2. Cars and low buildings (second PR)
- [ ] 2.1 Onto cars, vans and trucks: standing, walking and sliding off when it drives away; tests per vehicle kind
- [ ] 2.2 Onto sheds, garages, containers, porch roofs and low buildings; test each roof kind holds a player
- [ ] 2.3 Climbing in steps: ground to car to roof; test
- [ ] 2.4 Never inside a building, past the district's edge or into a closed garage; test

## 3. Police
- [ ] 3.1 Officers on foot climb fences and low walls in their way; test that a chase crosses a yard

## 4. Check
- [ ] 4.1 `scripts/ci-local.sh`, and a Deck benchmark of a foot chase through back yards
- [ ] 4.2 **Stop: the human climbs fences, cars and low roofs on the Deck** <!-- planned playlog: player_climbed -->
