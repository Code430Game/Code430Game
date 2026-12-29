## 1. Player
- [ ] 1.1 Find the ledge while in the air: a wall ahead in the stick's direction, its top within reach, headroom, and standing room beyond; tunables in `PlayerConfig`; tests on a fence, a hedge, a wall too tall, no room beyond, stick released, and stick pointing away
- [ ] 1.2 The move: up, over and down with `ClimbUp_1m` mapped to the 11 bones; no aiming or shooting during it; a hit or a net ends it on the nearer side
- [ ] 1.3 Cannot be used to get inside a building, through a border or into a closed garage; test
- [ ] 1.4 Remote players show it; `player_climbed` play log event; `docs/controls.md`

## 2. Police
- [ ] 2.1 Officers on foot climb a fence in their way; test that a chase crosses a yard

## 3. Check
- [ ] 3.1 `scripts/ci-local.sh`
- [ ] 3.2 **Stop: the human climbs fences on the Deck** <!-- planned playlog: player_climbed -->
