## 1. Building entrances
- [ ] 1.1 Importer: each building's main entrance (point on the footprint edge facing the nearest
      street, outward direction) in the pack; schema; tests on fixture footprints
- [ ] 1.2 `BuildingBuilder.Building.entrance`; packs rebuilt; the For Lease doors use it where it
      agrees with the bay; tests

## 2. Roles and routes
- [ ] 2.1 Crew roles in faction data (`patrol`, `guard_door`, `inside`, `driver`, with counts and
      a route kind); the schema; the default reproduces today's crew; tests
- [ ] 2.2 Routes: around the turf, around the hideout, a loop to a nearby point and back, a post;
      members follow theirs while on patrol and return to it after a fight; tests
- [ ] 2.3 A one-member gang patrolling outside works from data alone (a test fixture)

## 3. Hideout
- [ ] 3.1 Hideout picked per turf by its rule; door drawn in the gang's colour and tag; minimap
      mark; backup can use the door; tests
- [ ] 3.2 Hideout room kit (like the back room); entering fades in, `inside` people are there,
      the fight follows the tone; leaving and returning keeps who's beaten; tests
- [ ] 3.3 Contents as a list with typed slots (people now; captive and stash reserved and kept
      across visits, unused); tests
- [ ] 3.4 Cleared per place: street and hideout tracked apart; the hideout's longer clear and a
      drop; tests
- [ ] 3.5 Co-op: the host owns the hideout's people; entering per the interiors' rule
- [ ] 3.6 Play log `hideout_entered`, `hideout_cleared`

## 4. Check
- [ ] 4.1 Screenshots of a hideout door and room in each tone; `scripts/ci-local.sh`; Deck build
- [ ] 4.2 **Stop: the human finds a hideout, beats the crew outside and inside, on the Deck**
