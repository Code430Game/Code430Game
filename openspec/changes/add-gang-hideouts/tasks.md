## 1. Building entrances
- [x] 1.1 Exported and validated entrances, overrides and reserved spans. Street placement prefers regular streets, searches up to 80 m for buildings that need an entrance, and can use the clear part of a mostly shared wall. The regenerated proving ground has 2,518 entrances (1,869 house hints, 210 storefronts, 439 street placements, 0 overrides) and 0 missing.
- [x] 1.2 Loaded entrances and spans with legacy defaults and used the entrance inside its vacant bay. The rebuilt proving ground has 2,518 entrance spans, 551 storefront spans and 0 garage portal spans, with 210 overlapping storefront spans trimmed. The Park Road For Lease door uses its building entrance.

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
