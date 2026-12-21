# Design: Adopting the Quaternius kit

## Licensing (checked 2026-10-10)
- The downloads are public Google Drive folders (and itch.io pages) linked from quaternius.com.
  The site is GitHub Pages, `Quaternius/quaternius.github.io`.
- Each download carries a `License.txt` that reads "CC0 1.0 Universal (CC0 1.0) Public Domain
  Dedication". For example, Ultimate Modular Women (April 2022, Drive folder
  `1720N9IGyQHXYvtvZJzazhxtTTlz-y2Vf`). The pack pages and itch.io pages say CC0 too.
- `quaternius.com/license.html`, the Quaternius Asset License v1.0, was added on 2026-08-28 (commit
  "new kit, added license"). It forbids redistributing the assets standalone, but section 7 says
  it does not apply retroactively, and a CC0 dedication can't be revoked.
- **Rule:** take a pack only when its own downloaded `License.txt` says CC0, and keep that file,
  the link and the download date in the pack folder. Check each pack, the Downtown City MegaKit
  (May 2026) included, at download time. Anything under the QAL stays out: it can't sit in an
  open repo as files anyone can copy.

## Sizes
- Download sizes (all formats): Downtown City MegaKit 223 MB (free tier), Universal Base
  Characters 122 MB, Stylized Nature MegaKit 99 MB, Ultimate Gun Pack 7 MB. The modular men and
  women, Cars and Simple Buildings are smaller and older.
- We commit only the glTF models in use, as `.glb` with shared palette textures; about 40–80 MB
  across all stages. The repo is about 38 MB today. No Git LFS: its free bandwidth quota would be
  eaten by clones. The CI size budget catches growth, and the files are picked and converted
  once, not re-saved.

## Assembly
- **Vehicles (built 2026-10-10):** `tools/vehicle_kit/build_vehicles.py` runs in Blender over
  `recipes.json`. It takes the unmodified sources from `art/quaternius/cars`, swaps the kit
  wheels (1,680 triangles a car) for 16-sided ones named `Wheel_FL` and so on, renames the body
  paint `Paint` (accents `PaintAccent`), scales to the recipe's length and exports to
  `game/assets/vehicles/<id>.glb`. Derived vehicles keep the SUV's cab (cut behind the front
  doors, or behind the rear doors for the pickup, the cut capped) and add a bevelled box or a
  bed with wheel arches cut by a boolean; every number is in the recipe so they can be nudged
  without opening Blender. The measured dims go into the catalogue (`apply_dims.py`).
  `kit_vehicle.gd` rebuilds a model into VehicleMesh's four surfaces (paint white so the tint
  shows, the rest in the kit colours, lights on their own surfaces), so traffic, parked cars
  and the player's car need no other change; LOD1 stays the generated body.
- **Where files live:** unmodified sources in `art/<source>/<pack>/` (outside the Godot
  project, so they aren't imported or exported), built models in `game/assets/`.
- **People (built 2026-10-11):** the plan was the kit's skeleton (capped near 24 bones) and its
  animations. Built instead: the kit parts moved onto the game's eleven-bone rig, because the
  procedural walk, the crowd's walk shader, held-weapon and kick poses and the ragdolls all
  run on that rig, and moving the meshes changes none of them. `tools/people_kit` (Blender,
  `recipes.json`) takes the master `.blend` of each pack (Ultimate Modular Men, Feb 2022, and
  Women, Apr 2022; their own `License.txt` says CC0), lowers the T-pose arms, bakes that pose
  and gives each vertex the rig bone with most of its kit weight (fingers to the forearm, the
  foot to the shin), written in the vertex colour. Each kit material becomes a colour role
  (skin, hair, eye, stubble, top, accent, bottom, shoes) or keeps its kit colour. Parts are
  decimated to budgets (face 500, hair 700, top 1,300, legs 500, feet 300 triangles): a person
  is at most about 3,600 triangles. The output is one `.glb` per body with every part, plus
  `people.json` (pivots, per-bone extents for ragdoll shapes, eyes for glasses, the names of
  the choices). `KitCharacter` assembles a profile's parts into `CharacterMesh`'s one surface;
  the pivots replace the primitive body's, so the crowd shader, skinned rigs and ragdolls
  follow. The profile gains `outfit` (eight per body, the same count in both); hair, beard and
  hat keep their indices and take the kit's names per body (women's beards are "none"). A hat
  replaces the hair with the short hair that shows below it. Glasses stay primitive, placed at
  the kit's eyes. The kit's own animations (run, punch, death) are left for later.
- **Plants (built 2026-12-10):** `tools/nature_kit` converts the CC0 Ultimate Nature Pack's
  OBJ and MTL files to one indexed, vertex-coloured surface per model. The broadleaf set pairs
  a CommonTree with the wider BirchTree_1. BirchTree_2 and BirchTree_5 have narrower silhouettes
  for columnar trees. The vegetation seed picks among models and the pack still sets height and
  crown radius. Plants are batched per 64 m cell of a chunk: a cell can draw up to 10 kit
  batches in range or up to five procedural impostor batches beyond it (the plant caps stay per
  chunk). Godot measures a batch's visibility range from its bounds' centre; chunk-wide batches
  left trees beside the player as impostors (seen on the Deck, 2026-12-11), so the cells keep
  every plant within ~45 m of its batch's centre. Deck switches at 192 m from that centre and uses
  a 0.45 bias for Godot's generated mesh LODs. High switches at 400 m with the default 1.0 bias
  and canopy sway. Impostors draw to 1,400 m, including in distant chunks. The headless Deck-preset
  Centretown build took 205 ms before and 223 ms after (median of seven warm runs, 244 chunks
  built as near). The Deck frame-time benchmark is pending.
  Ground snow switches shared meshes in place. BushBerries_2 and Plant_4 use the kit's snow colour
  on upper foliage because the pack supplies no snow twins for those models. Autumn is left for
  later. Door shrubs use two per-chunk kit batches with box collision proxies. Hedges keep their
  existing box strips and use the kit green, retaining the frontage gaps with no extra draws.
- Part 1 of **building facades** (4.3, 2026-12-19) uses `facades.json` to map non-house styles
  to kit families and seeded window patterns. Outer walls split at reserved openings and shared
  spans, then fit whole 2 m bays, joined for 4 m windows, to the remaining width. Storeys divide
  the real height evenly. A seeded leaf and frame sit at the mapped entrance, storefront spans
  get shop pieces, and garage portals stay clear. Vacant bays at a kit entrance use the same
  parts for the interior exit. Shared faces use plain panels. Glass towers
  keep the generated curtain wall and get kit entrances, shopfronts and cornices. Convex corners
  get trim, and rectangular flat roofs use kit asphalt tiles within the configured tile limit.
  Other roof shapes use the generated roof. Each piece batches by its placement in a 64 m cell
  of the owning chunk, with a 28-batch budget and slots reserved for doors and frames. The
  replaced wall panels fade to the generated shader facade using the same cell bounds as the
  kit. Deck switches at 112 m with a 12 m margin and High at 224 m with a 20 m margin. Roofs,
  short walls and other generated surfaces back the kit where needed. The original building
  extrusion still supplies collision, the far chunk tier and the static GLB cache. The kit
  lineup uses the same tiler for a 12 × 8 m sample of each style.
  - **Streaming follow-up (2026-12-19).** The map loads the generated extrusions and indexes
    footprints. The streamer queues a kit job when a near chunk enters the preset's kit
    range plus its fade and prefetch margins. A worker builds that chunk's kit and split
    walls together. The streamer shares the chunk worker slots and installs up to eight
    facade instances per frame within a 6 ms streaming budget. It switches the visuals together. Layouts stay cached for re-entry. The generated panel LOD can
    stay visible after the kit batches release. The spawn ring can supply collision before
    the kit arrives. Generated balconies stay off kit-dressed buildings at both distances.
  - **Glass and trim.** One opaque material replaces the glass and backing surfaces.
    A window's building variant, storey and bay choose the same pattern in the kit and in
    the generated panel it fades to. The distant chunk extrusion uses the same bay grid and
    style weights. DayNight supplies the night factor and reflected sky tint. The weights
    favour lamp, curtains and TV light in homes, and cool office light in offices and
    institutional buildings. Shops get dark glass by day and warm, cool, or closed looks
    at night, selected per building. The shop kind in instance data could later select
    a shop-category interior card from a small atlas. Style trim colours share a textured
    material in batches, with each building's variant selecting a palette colour.
  - The eager version measured 23.0 s to load Centretown on the Mac and did not finish the
    Deck run within 40 s. On the proving-ground Deck lap it added 0.93 ms on average and
    raised p99 from 30.8 to 33.3 ms. The follow-up moves layout work out of startup and
    removes transparent kit glass draws. Deck frame-time and visual checks are pending.

  - **Disk cache follow-up (2026-12-19).** The Deck's streamed kit run held Centretown's
    first playable time near main (5.30 s vs 5.35 s), but p99 rose from 37.1 to 47.5 ms.
    The proving-ground lap had two physics spikes over 139 ms. The working hypothesis is
    CPU contention during cold tiling. The cache stores multimesh buffers and split wall
    surfaces per chunk, with keys covering the ordered districts' geometry and borders, the
    generator and layout versions, and the kit data hashes. The Deck and High share the
    layout because their distances and upload budgets affect rendering only. A successful
    write publishes the file atomically and removes the pack's old key. Cache hits unpack
    data on the worker. Misses share one low-priority tiler in the streamer. The main thread
    uploads bounded wall surfaces and kit batches with a 2 ms Deck budget (3 ms on High),
    and counts any indivisible upload that takes a frame's work over budget. The testbed's
    headless prewarm fills the same cache used by normal play, including joined districts.
    Deploy warms the installed test packs and the benchmark warms its selected pack before
    starting the timer. Benchmark logs include cache hits, misses, worst tiling and attach
    times, and frames over budget. Deck frame-time verification is pending.

  - **Wall rework after the first Deck play test (2026-12-19).** The human found three
    problems on the Deck in Centretown:
    - buildings flash between the kit look and the old look;
    - short walls keep the old skin;
    - the windows read as side or upper windows, not shopfronts.
    All three come from tiling whole 2 m kit panels:
    - **Short walls:** a wall shorter than a bay had no piece, so it kept the generated mesh.
    - **Batch cap:** once a cell used its 28 batches, the pieces after that were dropped.
    - **Far look:** the far mesh is the old generated facade, a different brick and window
      grid, so the switch at 112 m is a visible style flip that dithers for 12 m.
    The rework separates the wall from what sits on it:
    - **Walls.** Every outer wall is the generated extrusion, at any length. Kit-dressed
      buildings draw it with the kit's own tileable textures (`T_RedBrick` and the pale
      brick, trim and metal sets). The texture repeats in world space, 2 m by one storey,
      aligned to the bay grid. Near and far use the same mesh and material, so distance
      changes no style. Glass towers keep the curtain wall.
    - **Openings on top.** The kit build tool derives window-only pieces from the kit's
      window panels: frame, sill, lintel and glass, without the surrounding wall face. They
      are placed over the wall at bay positions on every wall wide enough for one window
      (at least 1.2 m). Doors, frames and cornices are placed as before. Corner columns and
      cornices stretch to short walls instead of skipping them.
    - **Far windows.** Past the kit distance the wall shader draws the same windows at the
      same bay and storey positions, with the same per-window looks. Only the frames' relief
      drops out.
    - **Shopfronts.** Ground floors with a storefront span, and edge-to-edge frontages on
      primary, secondary and tertiary streets, get a generated storefront across the span:
      - continuous large glazing with thin mullions every 1.5 to 2 m;
      - a fascia (sign band) above, which the shop sign sits on;
      - a low kick plate below;
      - the mapped door set into the glazing.
      Frame and fascia use the family's trim material; the glass uses the shop window look,
      and `add-window-interiors` will later show rooms through it. Side walls and upper
      floors keep the small framed windows.
    - **Batches.** Walls drop out of the per-piece batches, so a cell holds windows, doors,
      frames, corners and cornices only. The cap now applies to optional dressing, never to
      a wall or a window.
    - The cached permanent chunk mesh uses one facade shader with the texture family
      encoded per surface. Flat panes project the kit glass triangles onto the extrusion
      with their original UVs and window inputs. The opaque relief covers those panes
      up close and its existing Deck and High fades reveal them. Chunk workers load the
      permanent mesh with the other chunk geometry. The separate facade upload budget
      applies to the relief batches.
    - The facade cache also covers the existing storefront bay positions so older packs
      can supply their spans at runtime. Street class and frontage alignment come from
      the road graph when neighbouring party walls indicate an edge-to-edge frontage.
      The storefront gap divides the glazing around a mapped door, with equal mullion
      spacing within each available run. Short runs that cannot fit the spacing range
      use the closest even spacing.
    - Courtyards use kit textures and permanent panes in the chunk mesh. Party walls
      suppress windows and trim only where a neighbour overlaps their height. Facade
      dressing shares the extrusion's road clearances, including cuts open to the sky
      on low buildings. Textured cut walls carry the same authored tint as the facade.

## Houses (4.4, planned 2026-12-20)
Houses are most of the residential districts (Glebe 5,734 of 6,458 buildings; Centretown
10,015 house styles). Today every house is the same beige extrusion with a black hip roof, flat
dark window squares and no door, porch or chimney. The kit has no house pieces, so houses use
the 4.3b approach: generated walls and roofs drawn with tileable textures, with kit and
kit-style pieces placed on top. This covers `update-houses-and-yards` 2.1 to 2.3.
- **Shapes from the house hint** (`house.type`, `storeys`, `front_edge`, `party_walls`):
  - detached: front gable, ridge running back from the street;
  - semi: one roof over the pair, ridge along the street, hipped at the free end;
  - terrace: ridge along the street and one continuous roof line along the row, with no
    eaves on party walls;
  - bungalow: one storey, hip or side gable by footprint ratio;
  - cottage (1.5 storeys): side gable with a front dormer.
  Footprints the pitched rules reject (L shapes, low fill) keep today's roof. Eaves overhang
  0.3 m. Storey height stays 2.9 m.
- **Roofs.** The kit's only pitched roof is its slate set (`T_RoofSlate`, neutral dark grey
  tiles), so house roofs use it with a 2 m × 3.16 m repeat measured from the kit's slope UVs.
  The generated slate roof supplies the ridge and hips at all ranges. Clockwise top faces
  and a thin lined underside keep the overhangs visible from the street in the same chunk draw. The kit pieces are
  complete steep slopes and corners, so adding them here would duplicate roof surfaces and
  require extra batch uploads. Black was the first step away from flat light grey (human, 2026-12-20: "if there
  are other roofs in the pack use them"); a seeded tint per house now gives the real mix of
  charcoal (40%), weathered grey (25%), brown (20%) and muted green or red (15%). A row or
  pair shares one roof.
- **Walls.** Tiled world-space textures, the same near and far: red brick (about 45%), pale
  brick (15%), painted clapboard (30%) and painted stucco from the trim set (10%). Clapboard
  is a new texture set of our own (base colour, normal, ORM, 1024 px) generated by a tool
  script under the project licence, painted in a small palette of muted colours. Rows share
  one material per run; brick houses sometimes take a lighter clapboard in the gable. Stucco
  samples the neutral plaster section of the trim atlas with a mirrored repeat. Buildings
  over 250 m², buildings above three storeys and apartments use brick or stucco. Recognized OSM
  wall materials take priority where suitable, and tagged paint maps to the nearest muted colour.
- **Windows.** The 4.3b window-only kit pieces, with sills and lintels, by storey: the
  front wall gets windows balanced around the door, side walls every other bay, rear walls
  sparse, party walls none. Past the kit distance the wall shader draws the same windows
  with the existing house looks (lamps, curtains, TV light at night).
- **Door, porch and stoop.** The kit door (`Door_1`/`Door_2`) in `DoorFrame_Trim` at the
  pack entrance, with a seeded matte door colour. A mapped entrance off the front wall gets a stoop.
  Detached, semi and cottage houses set back at least 3 m get a front porch: a deck 1.8 m deep across half to all of the front, kit concrete
  steps, plain painted square posts and a shed roof in the roof material. Porch posts, railings,
  stoop brackets and residential window frames share a pale paint palette. The deck and door
  sit above the sampled terrain at the entrance. Low landings use one or two concrete treads. Terraces and
  shallow setbacks get a stoop: steps and a small canopy. Porches get box collision; the
  yard path meets the bottom step for front-wall entrances. Off-front mapped entrances still
  use the existing yard path pending 4.4a.
- **Chimneys** on about half of detached houses and on party walls of rows: a brick box
  through the roof.
- **Presets.** Deck shows door, step, post, chimney and window relief within the 112 m kit
  range. High adds porch railings and shutters and extends the kit range to 224 m. Porch
  decks and shed roofs are part of the permanent chunk geometry.
- **Batching and cache.** Same pipeline as 4.3: pieces batched per 64 m cell, walls and roofs
  in the cached chunk mesh, the facade disk cache keyed by `LAYOUT_VERSION`. Both presets
  share the disk layout. Deck skips the High-only batches during upload. The static GLB cache version also advances for the
  revised extrusions and path endpoints.
- **Budget.** Measured on a dense Glebe street and the Centretown route against `main`
  on the Deck: average frame time within 0.5 ms, p99 no worse than 4.3 in Centretown.

## Mapped doors first (added 2026-12-19)

The human, 2026-12-19: OSM doors should be the default, which is the reason for having door
data at all. The importer downloads `node["entrance"]` for the bbox, a layer of its own, because
the buildings query returns outlines without their nodes' tags. Each usable door snaps to the
nearest wall of a building within 1.5 m; the best by kind (`main`, then `yes`/`home`/`shop`, then
`secondary`) and then by OSM id wins. A door too near a corner slides along the wall until the
1.2 m opening fits; one on a shared wall or a garage opening is skipped. The road class for the
facade style comes from the street nearest the door.

Coverage is thin: Centretown had 251 entrance nodes on 2026-12-19 (164 `yes`, 68 `main`) for
13,322 buildings, so most buildings still get the inferred door. Mapping more doors in OSM
improves the game directly. The proving ground maps a `main` door on every apartment block and
an `emergency` and a `yes` door on the hospital. House yards still draw their path to the
house hint's door; a mapped door elsewhere on a house leaves that path, a follow-up for 4.4a.

## Facade styles from OSM (added 2026-12-10)
OSM rarely says what a facade looks like. In the cached Centretown extract (13,321 buildings)
`building:material` is on 140, `building:colour` on 121, `heritage` on 21 and `start_date` on
10; `building:levels` is on 14% and addresses on 91%. So a building's style comes from tags
where they exist and from what the map says about the building otherwise, in this order:
1. Tags: `building:material` (brick, stone, glass, concrete, wood), `building:colour`,
   `heritage` or `historic` (the stone or brick heritage style), an override in `overrides.json`.
2. Use: shops, amenities and offices inside or on the footprint (shopfront ground floor, an
   office building), the building kind (`apartments`, `commercial`, `office`, `retail`, `church`,
   `school`, `industrial`, the house kinds).
3. Place: use the road class selected for the entrance. An untyped building under 9 m or with
   1–3 tagged levels and 30–250 m² gets a house facade on a residential, living or unclassified
   street. Primary, secondary and tertiary street frontages with storefront bays get brick row
   facades. Untyped low buildings on these streets get house facades when small and apartment
   facades when larger if they lack shop evidence. Tower heights or levels still select glass
   where stronger evidence is absent. Footprints under 30 m² and garages or sheds use an
   industrial facade in place of an inferred brick row facade. Footprint size and a name
   (institutional) provide other place evidence. The height and size fallback keeps a facade
   on buildings with no usable street evidence.
4. A seed from the id picks among the pieces a style allows, so a block varies.
Styles to start: brick row (main-street shops below), stone heritage, apartment block, office
glass, office precast, institutional, industrial, house. Every building gets one, so every
building gets kit pieces.

## The building kit (checked 2026-12-10)
Downtown City MegaKit [Standard], the free tier (itch.io, 223 MB zip, sha256 `5b1a9455…35da`);
its `License_Standard.txt` reads CC0 1.0 Universal. What it has and lacks for us:
- Facade pieces on a 2 m (some 4 m) bay and a 3 m storey, 0.2–0.4 m deep, in four families:
  red and pale brick, metal and concrete, painted trim. Walls, windows, ground-floor shop and
  door frames, doors, corner columns, cornices, slate mansard roof pieces, flat roof tiles,
  entrance steps and rails. 2 to 1,137 triangles a piece; 2.1 MB of geometry in all.
- Textured (base colour, normal, ORM at 2048 px; 142 MB for all), unlike the flat-colour cars and
  people. Taken at 1024 px; the five sets we use come to about 14 MB.
- Missing: glass curtain walls for towers, house pieces, fences, hedges and shrubs. Towers keep
  the generated curtain wall restyled to the kit (4.3); houses (4.4) and yards (4.4a) need
  kit-style pieces of our own or the nature kit.
- Real heights are kept: pieces stretch to the building's storey height (heights over levels),
  and edges are split into whole bays with the bay width stretched to fit.

## Open questions
1. Is a stylised low-poly look the final direction for the base game? (The human: "I think its
   realistic enough for me.")
2. Children: decimate Universal Base Characters' teen bodies, or scale the modular bodies?
