## 1. Importer
- [x] 1.1 Lots from the street in `yards.py`, with the fallback; tests on a straight block, a block corner, a bend, a semi and terrace row, and a triangular block
- [x] 1.2 Counts of square, angled and fallback yards in the validation report
- [x] 1.3 Regenerate the playground; before and after maps; at least 85 % of its back yards square-cornered
  - 2026-12-29: 1713 of 1961 (87 %); 24 houses keep the land nearest them; every house that had a yard still has one
  - A house its neighbours' lots leave short chooses its own (shallow) lot first; still short, it keeps the land nearest it. Without this 754 Ottawa houses lost their yard
- [x] 1.4 Try it on the cached Ottawa and Rive-Nord data without committing the packs; report the counts
  - Ottawa Centretown, 2026-12-29: 6868 yards (6867 before, none lost); back yards 6206 (6482 before), 74 % of the pieces square; 728 houses keep the land nearest them
  - Rive-Nord riverfront: 270 yards, none lost; the 65 houses with a street all follow the new rule. The other 205 have no street within reach (most stand 700 m or more from the map's roads) and keep the land nearest them

- [x] 1.5 The human's review of the maps (2026-12-29): the playground's suburb houses stand only on a block's two long sides, their yards meeting on one centre line; land no lot covers joins the nearest yard. Straight property lines matter, exactly square corners do not, so the 85 % target no longer applies

- [x] 1.6 One rear line per row, halfway between the two streets (the human: lots "all meet along a line behind the houses which will be shared")
- [x] 1.7 Attached houses get one lot as a whole, divided at the party walls afterwards (the human's rule); every house of a row must keep its share. Ottawa: 6868 yards, none lost; attached houses' back yards 7.1 corners on average (8.1 before the change)
- [x] 1.8 Review fixes: a row's rear line carries on past a gap in the row behind, no yard under a neighbour's house or past 30 m, land across a lane goes to the house there; results no longer depend on the machine's last bit

## 2. Check
- [x] 2.1 `scripts/ci-local.sh`
- [ ] 2.2 **Stop: the human looks at the suburbs on the Deck**
