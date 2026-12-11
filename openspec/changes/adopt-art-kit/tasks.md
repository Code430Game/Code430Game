## 0. Licence and pipeline
- [x] 0.1 `art/quaternius/<pack>/` (unmodified sources) with `SOURCE.md` (licence, links, date, sha256 list) and the pack's `License.txt` or a receipt section; built models in `game/assets/` beside a `SOURCE.md`; `scripts/check-third-party.sh` (`tools/third_party_check.py`: CC0 receipt, listed hashes, 120 MB budget) in `scripts/ci-local.sh`; `LICENSE-ASSETS` third-party section; tests on the check. The Cars Pack's own `License.txt` is still to add: its Drive folder was over quota on 2026-10-10, so the `.glb` files came from Poly Pizza (CC0, by Quaternius) and the receipt links the pack, itch.io and Poly Pizza pages

## 1. Vehicles
- [x] 1.1 Cars Pack imported; `tools/vehicle_kit` (Blender script from `recipes.json`: light wheels, `Paint` material, scale, and the ambulance, van, box truck and pickup derived from the kit SUV) with `scripts/build-vehicles.sh` and `apply_dims.py`; `model` in the catalogue and schema; `kit_vehicle.gd` rebuilding a model into VehicleMesh's four surfaces at LOD0 (traffic, parked cars, the player's car); tests. The bus waits for the Public Transport pack (Drive quota); the player's wheel nodes keep the cylinder wheels
- [x] 1.2 Screenshots before and after (lineup and street): done 2026-10-10 on the Mac (frame avg 19.1 vs 18.8 ms, draw calls 1,309 both); Deck benchmark against main below. One branch run had a single 2 s physics hitch that three more runs of the same build did not repeat (render cpu 1.76 / gpu 12.21 ms, physics mean 13.06 ms, max 25 ms, against main's 1.73 / 12.05 / 12.28)
  - 2026-10-10 Deck benchmark (scripts/deck-bench.sh, median of 2, `--benchmark=40 --autodrive --preset=deck`): main c2500cb: render cpu 1.73 / gpu 12.05 ms measured, physics mean 12.28 ms (max 27.92), frame avg 13.62 / p99 23.13 ms (paced), first playable 869 ms; change/adopt-art-kit-vehicles 1cfa903: render cpu 1.88 / gpu 12.57 ms measured, physics mean 22.71 ms (max 1017.93), frame avg 14.24 / p99 24.97 ms (paced), first playable 897 ms.
- [ ] 1.3 Round 2 (the human): nudge the derived vehicles in `recipes.json` (taller cab, box from the skirt); the Public Transport bus; kit wheels on the player's wheel nodes

## 2. People
- [x] 2.1 Modular men and women imported (master `.blend` per pack with its `License.txt`; the Cars Pack's `License.txt` added too); `tools/people_kit` (Blender, `recipes.json`) moving faces, hair, beards, hats and eight outfits per body onto the game's rig (see design.md: not the kit skeleton or animations) with `scripts/build-people.sh`; `kit_character.gd` assembling a profile's parts in `CharacterMesh`, kit pivots for the rig, crowd shader and ragdolls; `outfit` in the profile and creator, kit names for hair, beards, hats and outfits; officers in the uniform, paramedics in work clothes, the gang in its named outfit (`look.outfit`); tests
- [ ] 2.2 The crowd pools, walk shader and ragdolls already wear the kit through 2.1 (same rig, kit pivots). Left: the kit's own animations (run, punch, death) where they beat the procedural ones, and a lighter crowd level of detail if the Deck needs it; tests
- [ ] 2.3 Prints and recolours; police, paramedic and gang looks; the creator on kit parts; children per the open question; screenshots in each tone; Deck benchmark with `--peds` at the cap

## 3. Trees and props
- [x] 3.1 Kit trees, bushes and door shrubs (2.94 MB). LOD0 triangles per model (dry/snow) are broadleaf CommonTree_4 1,351/1,405 and BirchTree_1 1,704/1,804, columnar BirchTree_2 1,566/1,610 and BirchTree_5 1,734/1,806, conifer PineTree_4 1,694/1,694 and PineTree_5 1,566/1,566, bush_round Bush_1 364/460, Bush_2 266/338 and BushBerries_2 795/795, and bush_low and door shrubs Bush_2 266/338 and Plant_4 512/512.
- [ ] 3.1a Kit street props (lamp posts, benches, hydrants, bins) in the dressing, tests, screenshots and Deck benchmark for stage 3

## 4. Buildings
Every building, in Ottawa and on the proving ground, gets kit facades, in passes (human,
2026-12-10: "We want the building art pack for all buildings … the ottawa buildings should have
these updated facades and so would the playground"; several passes chosen over one). Each pass
is its own PR, proving ground first, then the Ottawa packs.
- [x] 4.0 Entrances and reserved spans (done 2026-12-11: `buildings.v0.json` carries `entrance` and `reserved`; Centretown 13,218 of 13,322 buildings have one, the rest mostly garages and sheds; vacant storefront interior doors use an entrance that sits in their bay; the data is there for the hideout doors to come): every building's main entrance and the wall spans facades must leave open (entrance, storefront bays, garage portals), from `add-gang-hideouts` 1.1 and 1.2, so no facade covers a door the game uses (For Lease and later interior doors, the gang hideout door, garages)
- [ ] 4.1 Facade style per building from OSM (see design.md, Facade styles): importer field, schema, counts per district in the validation report; the current facade shader reads it so the styles show before the kit pieces arrive; tests on fixtures
- [ ] 4.2 The kit (the human downloads Downtown City MegaKit [Standard], the free tier, from itch.io; its `License.txt` must say CC0): `art/quaternius/downtown_city/` with `SOURCE.md`; `tools/building_kit` (Blender, `recipes.json`, like `tools/vehicle_kit`) picking wall, window, door, shopfront, corner, cornice and roof pieces per style and exporting them to `game/assets/buildings/`; the size budget holds; tests
- [ ] 4.3 Facade tiling for everything but houses: bays and floors per wall, corner pieces, doors and shopfronts on the reserved spans, cornices and roofs; pieces batched per chunk (MultiMesh per piece or merged); LOD1 stays the generated extrusion; proving ground screenshots and Deck benchmark, then the Ottawa packs re-exported, downtown screenshots and Deck benchmark
- [ ] 4.4 Houses from kit-style pieces on the house hints (`update-houses-and-yards` 2.1 to 2.3 build on this): door on the hint's front wall, porch, windows by storey; Glebe and Sandy Hill screenshots; Deck benchmark
- [ ] 4.4a Yards in the kit's style (human, 2026-12-10: "maybe we look at how we can update the yards with these packs"): the yard builder's fences, hedges, shrubs and door paths take kit pieces where a kit has them (Downtown City MegaKit fences and street pieces; bushes from the nature kit of stage 3), keeping today's yard polygons, collision and one draw per chunk; proving ground and Glebe screenshots
- [ ] 4.5 Roads, sidewalks and terrain restyled to the kit palette; screenshots
- [ ] 4.6 **Stop: the human walks a downtown street, a residential street and the proving ground on the Deck**

## 5. Verification
- [ ] 5.1 Human drives and walks Centretown on the Deck after each stage
