# Pack format

Every pack is a folder with a `pack.json` manifest at its root. Packs load into their own namespace and never overwrite base game files. Schemas in this folder are validated in CI by `tools/pack_tools`.

## Pack types

| Type | Contains | Code allowed |
|---|---|---|
| `map` | Road graph, terrain, generated city meshes, points of interest | No |
| `character` | Models, animations, voices, behavior parameters, routines | No |
| `story` | Characters placed on a map, dialogue, missions (declarative) | No |
| `system` | New mechanics, vehicles with custom logic, tools | Yes, marked trusted |

## Data-only rules (map, character, story)
Data-only packs may contain **only** these file types:

- Data: `.json`, `.yaml`, `.yml`, `.txt`, `.md`, `.csv`
- Models: `.gltf`, `.glb`, `.bin`
- Textures: `.png`, `.jpg`, `.jpeg`, `.ktx2`, `.webp`
- Audio: `.ogg`, `.wav`

Anything else is rejected, in particular Godot resource formats (`.tres`, `.res`, `.tscn`, `.scn`), scripts (`.gd`, `.gdshader`, `.cs`), and archives (`.pck`, `.zip`). Godot resources can embed executable scripts, which is why they are banned rather than scanned.

## System packs
System packs ship as a `.pck` next to their `pack.json`, must set `"trusted": true`, and the game warns the player before enabling them. Data-only packs must not set `trusted` to true.

## Manifest versions

Two manifest schemas exist. `pack.schema.v0.json` is frozen: a v0 manifest keeps validating
and loading unchanged. `pack.schema.v1.json` is v0 plus a `content[]` index and the
`character` and `story` sections, with `supported_modes` and `max_descriptors` required. The
loader picks the schema by `schema_version` and refuses any other value, naming the folder
and the version. A v0 pack gets a synthesised content index from its known file names
(`ads.v0.json` is `ads`, `vehicles.v0.json` is `vehicles`, and so on), so systems that read
the content registry see v0 and v1 packs alike.

### v1 additions

| Field | Required | Meaning |
|---|---|---|
| `schema_version` | yes | `1`. |
| `supported_modes` | yes | As in v0, now required. |
| `max_descriptors` | yes | As in v0, now required (may be `{}`). |
| `content` | no | Index of the pack's content files: `[{"type": "ads", "path": "ads.v0.json"}, ...]`. Types: `ads`, `brands`, `vehicles`, `weapons`, `factions`, `turf`, `lap`, `radio`, `music`, `palettes`, `presets`, `missions`. Every path is relative to the pack folder, inside it, and must validate against the type's schema. |
| `character` | character packs | `palettes` (path of a `character-palettes.schema.v1.json` file) and optional `presets` (`character-presets.schema.v1.json`). List the same files in `content[]` as `palettes` and `presets`. |
| `story` | story packs except `code430.base` | `map` (id of the map pack the stories are placed on, also declared as a dependency) and `missions` (paths, add-story-pack). |

### Namespaces and the registry

Every file a pack refers to is addressed as `pack_id:relative/path` and resolved by the
loader only inside that pack's folder; `..` and absolute paths are refused. Nothing in a
pack is ever copied under the game's own files, and a pack never overwrites another pack's.
The content registry (`PackLoader.items(type)`) serves items from the loaded packs, tagged
with their `pack_id` and `source` file. It filters items by the active tone mode's descriptor
limits and then keeps the first item of each id. The active map comes first, followed by its
districts (sorted by id), other enabled packs (in dependency order, with ties by id), and the
base pack. The registry keeps every item without an id.

### Built-in base content

The game bundles the data-only `code430.base` pack under `res://content/base/`. Keep its
manifest version aligned with the game release. An installed pack with this id shadows the
bundled folder. The Packs tab lists this slot as built-in and it stays enabled, including
when the session pins a pack list.

Billboards draw from the registry, so a map with no ads gets the base ads. Give an ad the
same id as a base ad to override that one ad and keep the rest. To suppress the entire base
set for a content type, add `"base": "replace"` to a v1 content entry in a loaded pack.
For example, `{"type": "ads", "path": "ads.v0.json", "base": "replace"}` suppresses all base
ads while keeping ads from the loaded map, districts and other enabled packs.

### Character packs

A character pack ships palettes (`skin`, `hair_colour`, `cloth`, `shoes`: named colours in
0..1 RGB) and named presets (profiles whose colour fields index the pack's palettes). Profiles
store indices, so a pack that replaces the palettes keeps the built-in colours first, in the
built-in order, and appends; a saved character then still looks right. With no character pack
enabled the game uses its built-in palettes. The first-party `code430-characters` pack is the
reference.

### Story packs

A story pack is placed on one map (`story.map`, which is also a dependency) and lists in
`content[]` its `stories` file (`stories.schema.v1.json`), its `missions` files
(`mission.schema.v1.json`) and, if its missions need them, its own `factions` and `turf`.

- **Missions** are data, never scripts: a giver (a character preset or a seeded random person,
  at local `x`/`z`, optionally with a companion animal), an ordered list of typed objectives
  (`go_to`, `enter_vehicle`, `follow`, `deliver`, `survive_until`, `grab`, `escape`) and fail
  conditions (`deadline_s`, `abandon_radius_m`). Every text the player sees is in `variants`,
  keyed by tone mode with a required `fallback`: the title, the giver's name and lines, one HUD
  text per objective id, the item's name and the success and failure lines.
- **Positions** are local metres on the story's map, as the HUD prints them (x east, z south of
  the map's origin), so a mission can be authored from a drive. The validator checks every
  giver, objective and turf corner lies inside the map pack's bbox when that pack is validated
  alongside.
- **Stories** group missions: at most one `main` story per pack, any number of `side` stories,
  each with an ordered mission list (each mission in one story) and `gates.requires`, the story
  or mission ids that must be complete before the story is offered. The validator refuses
  unknown ids and gate cycles. When a story's last mission succeeds the game shows a
  story-complete card and records `story_complete`.
- A `grab` objective's `guarded_by` names a faction (the pack's own or the base game's) whose
  turf covers the place.

The first-party `code430-story-the-bone` pack is the reference.

### Enabled packs

`user://packs.cfg` lists the enabled pack ids; first-party packs are enabled by default and a
newly found pack is enabled and announced once. Map packs are not toggled there: the active
map is chosen by `--pack=<id>`, the `[map] pack` setting, or the Ottawa default, and the
other map packs stay available. On the Packs tab in the pause menu, A twice on another map
pack saves it as the `[map] pack` setting and restarts the game on it outside co-op. A toggles
optional data packs and those changes apply at the next load. In co-op, the session uses the
host's enabled set. `hello` and `welcome` carry every enabled pack's id, version and content
hash. A join is refused with the name of the first pack that differs or is missing on either side.

## Manifest fields (`pack.schema.v0.json`)

| Field | Required | Meaning |
|---|---|---|
| `schema_version` | yes | Always `0` for this schema. |
| `id` | yes | Unique id, lowercase with dots, for example `code430.ottawa-centretown`. |
| `name` | yes | Display name. |
| `version` | yes | Semantic version, for example `0.1.0`. Bumped by the rules in [Pack versions](#pack-versions). |
| `type` | yes | `map`, `character`, `story`, or `system`. |
| `engine_api` | yes | Pack API major version the pack targets. Currently `0`. |
| `license` | yes | SPDX identifier for the pack's own content. Map packs derived from OpenStreetMap use `ODbL-1.0`. |
| `attribution` | yes | Credit lines shown in-game. Map packs under `ODbL-1.0` (OpenStreetMap data) must include `© OpenStreetMap contributors`. |
| `description` | no | Short text. |
| `authors` | no | List of names or handles. |
| `dependencies` | no | Packs this pack needs: `[{"id": "...", "version": "^1.0"}]`. |
| `trusted` | system only | Must be `true` for system packs and absent or `false` otherwise. |
| `homepage` | no | URL. |
| `map` | map only | `crs` (for example `EPSG:32618`), `origin` (`easting`, `northing`, `lat`, `lon`), optional `bbox`, optional `grid_rotation_deg` (the grid turned clockwise about the origin; absent = 0, x east and z south). |
| `build` | no | Written by the importer with `--build-stamp`: `importer` (the game commit it ran from, `-dirty` when `tools/osm_import` had local changes) and `inputs` (per layer, the OpenStreetMap snapshot time or the input file's name), so a diff shows whether the data or the code changed. |

| `supported_modes` | no | Tone modes the pack's content supports, for example `["clean", "gritty", "dystopia"]`. The game warns when the active mode is missing. |
| `max_descriptors` | no | Strongest level per content descriptor anywhere in the pack, for registry filtering. |

## Tone modes and content descriptors
The same world plays in different tones. Modes are data (`game/core/content/modes/*.json`,
schema `tone-mode.schema.v0.json`): each lists the maximum level per descriptor, mechanic
flags, and the variant key items use. Descriptors are the closed list in
`game/core/content/content-descriptors.v0.json`; every level is `none`, `mild` or `strong`
(`stylized` is an alias of `mild` for violence). Content never leaks upward: a `clean`
session never shows anything above the `clean` maximums. The validator rejects unknown
descriptors and any variant whose descriptors exceed the mode it is keyed to, and warns
when a supported mode would hide an item entirely.

Items carry `variants` keyed by mode plus a required `fallback`. The game picks the active
mode's variant when it exists and is allowed, else the fallback when allowed, else hides the
item (a billboard goes blank). First item type: billboard ads in `ads.v0.json`
(schema `ads.schema.v0.json`): text, a background colour and descriptors per variant.

Shop sign brands live in `brands.v0.json` (schema `brands.schema.v0.json`, add-shop-signs).
Each brand is a chain `parody` (listing the Wikidata ids of the chains it stands in for) or a
`set` brand of one category, with an icon, a style (background, text colour, sign form and
font) and per-mode variants holding a name, a slogan and optional colours. The base pack also
holds the kind weights, form weights, a palette, the vacant sign and the mad-lib word lists; a
pack ships only `brands` to add local brands or override a base one by id. Every colour pair
needs 4.5:1 contrast, and names are original: never a real business name.

## Map pack files
| File | Required | Contents |
|---|---|---|
| `road_graph.v0.json` | yes | Nodes and edges with polylines, plus pedestrian ways with kind and width; schema `road_graph.schema.v0.json`. |
| `terrain.json` + `terrain/*.png` | yes | 256 m chunks of 65×65 height samples at 4 m, height in the R and G bytes, min/max per chunk. |
| `water.v0.json` | no | Pre-triangulated water polygons with a surface height; schema `water.schema.v0.json`. |
| `buildings.v0.json` | no | Building footprints with height and ground height, roof pre-triangulated. Houses carry a `house` hint (type, front wall, door, setback, party walls). New exports carry `entrance` and `reserved` for facade openings and a per-building `facade`. Schema `buildings.schema.v0.json`. |
| `ads.v0.json` | no | Billboard ads with per-mode variants; schema `ads.schema.v0.json`. |
| `parking.v0.json` | no | Parking lots (rings, kind, capacity, operator, stall direction, aisles inside, entrances, ground height) and street-side bays along edges; schema `parking.schema.v0.json`. |
| `showroom.v0.json` | no | A race track's paddock lots (ids from `parking.v0.json`) that show every vehicle once, in filling order; schema `showroom.schema.v0.json` (add-race-tracks). |
| `yards.v0.json` | no | Per house: front lawn, backyard and side-yard polygons, a path from the door, the lawn's frontage along the street; fence lines where backyards meet; schema `yards.schema.v0.json` (update-houses-and-yards). |
| `storefronts.v0.json` | no | Store-width bays on building street faces: shops from the map, filler stores inside shopping clusters (between mapped shops under 60 m apart on the same side of a street, or inside `landuse=retail`), and vacant shops. Each bay has a category, the chain's Wikidata id when it has one, `mapped`/`filler`/`vacant`, a seed and the street it faces; the game turns these into joke brands. No real business name is stored. Schema `storefronts.schema.v0.json` (add-shop-signs). |
| `border.v0.json` | no | A district with `map.border`: where each road leaves it (position on the border line, heading out, lanes out and in, class, width, way id), for the game to join to the neighbouring district's matching crossing; schema `border.schema.v0.json` (add-district-stitching). The importer cuts the road graph and the footways at the border; a district owns its west and north border lines, and roadblocks at the cut ends carry `border_side` in `barriers.v0.json`. |
| `retaining_walls.v0.json` | no | Retaining walls where the ground rises steeply beside a road (an underpass's abutments, a cutting): the wall's foot line in `points`, its height above each point in `tops_m` (the same length as `points`, interpolated between them), `height_m` the tallest, and `side` and `cap_m` (which side the held-back ground is on, and how far behind the face the wall's solid top reaches); the pack's terrain is shaped to them (at the foot in front of a wall, raised to its top behind); the game builds them as solid concrete walls with a level top and collision, and one from before this file ignores it; schema `retaining_walls.schema.v0.json` (add-retaining-walls). |
| `vehicles.v0.json` | no | Vehicles merged after the base catalogue (same id replaces): body class, dimensions, mass and handling, palette, spawn weights by road group and hour, liveries with per-mode variants; schema `vehicles.schema.v0.json`. Any pack type may ship one. |
| `turf.v0.json` | no | Ground a faction holds: rings in local metres, optionally the faction id and a centre; schema `turf.schema.v0.json` (add-hostile-gang). |
| `pickups.v0.json` | no | Items placed for the player to take: an id, a kind (`health`, `armour`), a point (`[x, z]` on the ground or `[x, y, z]`) and an optional `respawn_s`; schema `pickups.schema.v0.json` (add-pickups). What each kind looks like follows the tone. |
| `factions.v0.json` | no | Factions merged after the base game's (`game/core/content/factions.v0.json`, same id replaces): crew size, look, car, per-mode weapon variants by weapon id, threat and heat tunables; schema `factions.schema.v0.json`. Any pack type may ship one. |
| `overrides.json` | no | Hand fixes applied on top of generated data. A `turf` key (the same shape as `turf.v0.json`'s `turfs`) is written to `turf.v0.json` at export. `building_entrances` and `building_facades` set authored entrances and facades by building id. Schema `overrides.schema.v0.json`. |
| `chunks/*.glb` + `chunks/build.json` | no | Pre-built meshes from the Godot pack builder. `build.json` holds a hash of the inputs; the game ignores chunks whose hash no longer matches and generates meshes at load instead. |

When exporting a map with `osm_import --pack-out`, authored files carry over from the matching
pack under `packs/`. Use `--previous DIR` to choose a different source or `--no-previous` to
start fresh. The importer reports each copied file and fails if previous indexed content is
missing from the output.

A building `entrance` carries `point` and `outward` as `[x, z]`, a zero-based `edge`, and a
`source` of `osm` (a door mapped in OpenStreetMap, the default wherever one is mapped),
`house_hint`, `storefront`, `street` or `override` (which beats `osm`). To place one by hand, add
`{"building_entrances": {"w123.0": {"edge": 2, "offset_m": 3.5}}}` to `overrides.json`.
Edges run from `rings[0][edge]` to the next vertex, wrapping to the first vertex on the last edge.
`reserved` spans are `[edge, from_m, to_m, kind]` measured along that same direction. A garage
portal takes precedence over an entrance, and an entrance over the storefront span it occupies.
At close range, a non-house facade centres a kit door and frame on the entrance point and faces
them along `outward`. Storefront spans get kit shopfronts and garage portals remain open.
Packs can omit `entrance` and `reserved`. The game defaults to a null entrance and an empty list.

A building's `facade` contains `style`, `source`, `colour` and `variant`. Styles are
`brick_row`, `stone_heritage`, `apartment_block`, `office_glass`, `office_precast`,
`institutional`, `industrial` and `house`. The importer chooses the first applicable source in
this order, `override`, `tag`, `use`, `place`, `default`. The variant is an integer seed
derived from the building id. It selects brick or pale brick for kit apartment facades.
A `#rrggbb` colour tints generated walls, including the distant facade and glass curtain
walls. Close kit pieces use their family materials. A null colour uses the style's palette.
Packs can omit `facade` and the game infers it from house hints, storefronts and height.

Use `{"building_facades": {"w123.0": {"style": "stone_heritage", "colour": "#ac9c84"}}}` in
`overrides.json` to set a facade. Omit `colour` to keep the OSM tint, or give it a null value
to use the style palette. The district validation report includes counts by facade style and source.

## Validating locally
```
cd tools
uv run python -m pack_tools.validate ../packs
```
Exit code is non-zero on any error. Each error names the pack and the field or file.

The validator also checks sizes against GitHub's limits: a file over 40 MB is a warning and one
over 90 MB an error (GitHub refuses files over 100 MB), and a pack over 250 MB is a warning.
`chunks/` isn't counted. When a district gets near these, split it.

## The lock file (`packs.lock.json`)
The game repository pins the pack releases it builds and tests with (schema
`packs-lock.schema.v0.json`): each entry names the pack `id`, the `folder` under `packs/`, the
pack's `repo`, release `tag`, the tag's `commit`, the release `asset` and its `sha256`.
`scripts/fetch-packs.sh` (`python -m pack_tools lock fetch`) downloads each zip, checks the
hash, and unpacks it, keeping the folder's `chunks/` cache; `python -m pack_tools lock check`
fails when a locked pack is missing, stale, or doesn't match its entry. Fetched folders are
ignored by git.

The optional `tree_sha256` records the unpacked release's file digest. New downloads also
keep the verified ZIP under `packs/.fetched/`. Before contacting the Deck,
`scripts/deploy-deck.sh` compares the staged packs with the locked releases. It reports the
version check for changed packs and stops on removed IDs or missing content files. Pass
`--allow-pack-changes` when deploying an intentional removal.

## Pack versions
A pack's `version` tells packs built on it what changed. Compare with the last release:

| Bump | When |
|---|---|
| major | Something a pack built on this one can break on: an id is removed or renamed (buildings, turf, ads, parking, yards, ...), the map origin moves or its grid turns, or `engine_api` changes. |
| minor | New ids, nothing removed: a re-export with more buildings, a new ad. |
| patch | Files changed but no ids were added or removed: a wrong height, a moved bench. |

While a pack is `0.x`, the minor number counts as the major one, as semver's `^0.2` does: a
breaking change goes from `0.2.x` to `0.3.0`, anything else from `0.2.0` to `0.2.1`. Packs that
depend on a map name a range (`"^0.2"`) so they get its fixes and new content but not its
breaking releases. Changing only `version` or `build` in `pack.json` isn't a content change.

```
cd tools
uv run python -m pack_tools version check ../packs/centretown --ref centretown-v0.2.0 --tag centretown-v0.2.1
```
`--ref` is the last release's git tag (or `--old DIR` a copy of it); leave both out for a first
release. `--tag` checks the tag being made reads `<pack folder>-v<version>`. It fails when the
pack changed without the bump it needs and says which version would do.
