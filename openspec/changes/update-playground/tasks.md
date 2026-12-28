## 1. Highway and map size (first PR)
- [ ] 1.1 Grow the map to the south and east; terrain, river and greenbelt follow; the committed pack regenerates byte-identical
- [ ] 1.2 Both-way ramps at the city exits; the west exit as a diamond
- [ ] 1.3 The trumpet with East Road; the cloverleaf with Cross Boulevard
- [ ] 1.4 The rail corridor, its two station sites, level crossing and two bridges; the old rail stub removed
- [ ] 1.5 Tests: every interchange can be left and joined from both carriageways; the lap's points and start line unchanged; nothing built in the corridor
- [ ] 1.6 Autodrive every ramp on the Mac with no falls or bumps; screenshots of each interchange
- [ ] 1.7 Deck loop benchmark against main
- [ ] 1.8 **Stop: the human drives the interchanges and the lap on the Deck**

## 2. Areas (second PR)
- [ ] 2.1 Measure and record each block's built frontage today
- [ ] 2.2 Downtown: smaller blocks, continuous shops, towers
- [ ] 2.3 Downtown residential: apartments, terraces, corner shops
- [ ] 2.4 Suburbs: the southern extension, curving streets, a strip mall
- [ ] 2.5 Tests: built frontage and block size per area; the existing dressing and overlap checks still pass
- [ ] 2.6 Deck loop benchmark against main; screenshots of each area

## 3. Features (third PR)
- [ ] 3.1 The car tunnel, the pedestrian underpass, one of each garage kind
- [ ] 3.2 Signals on wide, one-way, skewed and narrowing approaches
- [ ] 3.3 The feature checklist test covers each of them

## 4. Tests (fourth PR)
- [ ] 4.1 List the suites that load a real map as moving, staying or splitting, with the reason
- [ ] 4.2 `# ci: real map`, `run-game-tests.py --maps`, and when `ci-local.sh` and GitHub ask for it; nightly and release runs always do
- [ ] 4.3 Move the generic suites with their assertions unchanged; record CI time before and after
- [ ] 4.4 CONTRIBUTING.md: which map a new test should use
