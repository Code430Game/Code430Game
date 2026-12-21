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
- [ ] 4.0a Mapped doors first (human, 2026-12-19: OSM doors are the default): `entrance=*` nodes downloaded as their own layer, snapped to the outline and used before every inferred placement, an `osm` entrance source in the schema and report, mapped doors in the proving ground; tests on fixtures; Centretown counts by source
- [x] 4.1 Facade style per building from OSM, with authored overrides, district counts, legacy pack fallback, batched shader treatments and street-aware inference for low untyped buildings. The regenerated proving ground has 2,518 buildings (brick_row 209, stone_heritage 0, apartment_block 104, office_glass 3, office_precast 315, institutional 3, industrial 15, house 1,869) from use 2,517 and place 1 (tag 0, override 0, default 0).
- [x] 4.2 Imported 47 Downtown City MegaKit Standard pieces across all 16 roles (11 brick, 8 pale brick, 14 metal, 14 trim), adding 13.3 MiB with shared 1024 px base color, normal and ORM textures.
- [ ] 4.3 Facade tiling for everything but houses: bays and floors per wall, corner pieces, doors and shopfronts on the reserved spans, cornices and roofs; pieces batched per chunk (MultiMesh per piece or merged); LOD1 stays the generated extrusion; proving ground screenshots and Deck benchmark, then the Ottawa packs re-exported, downtown screenshots and Deck benchmark
  - 2026-12-19, part 1: implemented runtime kit facades and the style lineup, with headless
    checks for the proving-ground entrances, geometry, and batch budget. Proving-ground and
    Ottawa visual and Deck checks, plus the Ottawa re-export, are pending.
  - 2026-12-19, part 1 follow-up: kit and split-wall layouts stream per chunk and are cached
    for re-entry. Kit and generated windows share opaque day and night looks, shops have their
    own lighting flag, and style palettes tint trim without new batches. Headless checks
    cover the handoff, cache reuse and material setup.
  - 2026-12-19, part 1 follow-up 2: added disk-backed kit layouts, split wall uploads,
    headless prewarming after Deck deploy and before benchmark runs, and per-run facade
    timing counters. Headless checks cover cache round-trips, invalidation, serialized
    misses, attachment across frames, and proving-ground prewarm coverage.
  - 2026-12-19, Deck benchmark (deck preset, medians of 3, against main 5002b75 in the same
    session, layouts prewarmed): proving-ground loop avg 13.95 -> 14.56 ms, p99 30.6 -> 31.7 ms,
    GPU 11.74 -> 12.20 ms, first play 3.3 -> 3.8 s. Centretown avg 18.69 -> 19.14 ms, p99
    38.7 -> 41.6 ms (a later session: 39.6 -> 46.7 ms), GPU 5.51 -> 6.04 ms, first play 5.3 ->
    6.6 s. Every facade chunk came from the cache; facade attachment ran over its 2 ms budget on
    1 to 4 frames per Centretown run (slowest single part 3 to 8 ms, small cornice batches and
    wall uploads, not the large window batches; splitting large batches was tried and did not
    help). The Centretown p99 gap is left for part 2 with a frame-time trace. Prewarm on the
    Deck: Centretown 332 chunks in 60 s once per build.
  - [x] 4.3b Wall rework from the 2026-12-19 Deck play test (design: "Wall rework"): kit-textured
    tiled walls on the extrusion near and far, window-only pieces derived from the kit panels
    and placed on top, generated storefronts with large glazing on shop frontages, stretched
    corners and cornices on short walls, the cell cap limited to optional dressing; tests,
    proving-ground and Centretown screenshots, Deck benchmark
    - Implemented permanent kit wall surfaces and matching glass projections, window-only
      kit meshes, generated storefronts with fascia-mounted signs, and optional-only
      batch limits. The layout cache stores the permanent surfaces and relief batches.
  - [x] 4.3c Daytime windows: sky reflection and some curtains or blinds visible by day. The
    reflection streak follows the view's reflected ray and glints toward the sun (human,
    2026-12-19: a fixed streak looked cheap). Human Deck play test 2026-12-19: wall wrap and
    storefront placement much better. Deck benchmark (Centretown, deck preset, medians of 3,
    against main 6532c84, shipped packs): avg 19.14 -> 19.50 ms, p99 45.9 -> 49.7 ms (main was
    noisier this session), GPU 5.80 -> 6.16 ms, first play 5.3 -> 6.4 s; facade attachment never
    over budget (max 1.8 ms, 186 to 192 cache hits per run)
  - [x] 4.3d Centretown, Glebe and Hintonburg re-exported with OSM entrances and facade styles
    before the next Deck play test
  - [x] 4.3e Address PR #423 review findings with regression coverage for courtyard panes,
    party-wall and road-cut heights, textured cut tint, cache staging and storefront sign clearance.
- [ ] 4.4 Houses from kit-style pieces on the house hints (`update-houses-and-yards` 2.1 to 2.3 build on this): door on the hint's front wall, porch, windows by storey; Glebe and Sandy Hill screenshots; Deck benchmark
  - Built the five hinted house forms with shared rooflines and finishes, world-space slate and wall textures, generated clapboard, projected kit windows, painted doors, porches and stoops with collision, and yard paths to the steps. Chimneys, High-only shutters and railings use the facade cell budget. Screenshots and Deck timing remain pending.
  - Deck, 2026-12-20 (Centretown route, deck preset, median of 3, back to back): #423 alone
    19.47 ms avg, p99 46.2 ms, GPU 6.19 ms, first play 6.4 s; with houses 19.70 ms, p99
    49.4 ms, GPU 6.23 ms, first play 6.2 s (main the same morning: 18.94 ms, p99 40.5 ms, GPU
    5.46 ms, 5.3 s). Fixed on the way: the first chimney compiled its material mid-drive (92 ms
    frame; materials now compile behind the loading screen, slowest facade part 2 ms); the
    houses made the load-time building build 4.4 s longer on the Deck (the map's extrusions
    now load from the facade cache: map load 27.5 s against main's 28.4 s); porch boxes join
    one collision trimesh per chunk. The ~95 ms physics frame seen in some runs happens on
    main too. Benchmark clock note: it runs while the map loads, so a slower load meant less
    driving in the window (the houses build first drove 148 m against main's 253 m).
- [ ] 4.4a Yards in the kit's style (human, 2026-12-10: "maybe we look at how we can update the yards with these packs"): the yard builder's fences, hedges, shrubs and door paths take kit pieces where a kit has them (Downtown City MegaKit fences and street pieces; bushes from the nature kit of stage 3), keeping today's yard polygons, collision and one draw per chunk; proving ground and Glebe screenshots
- [ ] 4.5 Roads, sidewalks and terrain restyled to the kit palette; screenshots
- [ ] 4.6 **Stop: the human walks a downtown street, a residential street and the proving ground on the Deck**

## 5. Verification
- [ ] 5.1 Human drives and walks Centretown on the Deck after each stage
