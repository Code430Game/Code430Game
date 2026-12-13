## 1. Format
- [x] 1.1 `mission.schema.v1.json`, README section; validator: schema, generic descriptor and variant checks, positions inside the dependency map's bbox; tests
- [x] 1.1a `stories.schema.v1.json`; validator: gates name known ids, no cycles, at most one main story per pack; tests
- [x] 1.2 `packs/code430-story-the-bone`: manifest (v1, story section, dependency on the Ottawa pack, `supported_modes` all three), one main story with "The Bone" (clean, gritty and dystopia variants); validator green
- [x] 1.3 The Alley Cats: the pack's `factions.v0.json` (gritty street gang, dystopia Alley Cat Recovery, clean cats) and their turf in Centretown; validator green (data done; the cat bodies arrive with 1.4 and 1.5)
- [x] 1.4 The dog: Quaternius's Pug (Farm Animals Animated, CC0) with its receipt; the cat: J-Toastie's Cat (CC-BY, credited in `LICENSE-ASSETS`), animated by us in Blender: walk, run, pounce, flinch, leap, sit; the inner ears recoloured from purple to a natural pink, and a few coat colours so a gang isn't identical (`scripts/build-animals.sh`, `tools/animal_kit/`; five coats; sources in Art-Sources `farm-animals-pug-v1` and `jtoastie-cat-v1`)
- [x] 1.5 Animal crews: cats trip (tumble, no damage, the item drops, counts as a tag); paint and water make a cat flinch and dodge, then run after a few; a paint balloon nearby sends cats leaping to a clean spot to pause; tests (`FactionManager`: a variant's `"body": "cat"`, `_trip`, `_dodge`, `_sit_out`, `startle()`; the balloon calls `startle()` once thrown weapons land; a guest sees cats walk, run and sit but not the one-shot clips yet)

## 2. Runner
- [x] 2.1 `mission.gd`: parse a definition, pick the variant, step evaluators with unit tests on a fake world (positions, driving, timer, deadline, abandonment) (`follow` is evaluated and tested; the runner feeds it traffic positions when a mission first uses it)
- [x] 2.2 `mission_runner.gd`: registry load, giver placement with `PlacedCharacter`, interact and dialogue, HUD line and countdown, success and failure, re-offer; `--mission=` flag; tests
- [x] 2.3 Markers: map renderer overlay, minimap edge-clamped ring, overview map ring, world beam; tests on the clamping maths (drawn by the minimap and overview map over the renderer's texture; givers show as small blue rings)
- [x] 2.3a `grab` and `escape` steps; the item drops when its holder is busted or downed; tests (in single player, busted alone fails the mission: everyone is caught)
- [x] 2.3b `story_progress.gd`: gates, story-complete card, play-log event, `story_completed` signal, `user://progress.json`; tests
- [x] 2.4 Co-op: host-owned state, reliable `mission_state`, `mission_interact`, holder-leaves fails; test with two sessions in the existing coop test harness (host and guest runners joined in `test_mission_coop.gd`, plus a real host and guest on the Mac; as the design says, a holder who leaves drops the item where they were and the others can finish)

## 3. Verification
- [ ] 3.1 Mac screenshots: the owner and dog, dialogue box, beam over the turf, minimap ring, the story-complete card; the same mission in all three tones
- [ ] 3.2 Deck: package, deploy, benchmark unchanged; the route from the park to the turf and back checked with `--autodrive`
- [ ] 3.3 **Stop: human plays The Bone end to end on the Deck, then once more in `clean`, and once in co-op with one player busted**

## 4. Later
- [ ] 4.1 The cat's nose reshaped (the human: "we need to edit the nose — we can do that phase 2")
