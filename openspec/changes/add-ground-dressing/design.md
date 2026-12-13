# Design: ground dressing

## Models
From *Ultimate Nature Pack* (`Ultimate Nature Pack by Quaternius`, CC0, June 2019), sizes as
exported (metres, before per-item scale):

| Group | Models | Size | Triangles |
|---|---|---|---|
| Rocks | `Rock_1`–`7`, `Rock_Moss_1`–`7`, `Rock_Snow_1`–`7` | 0.5–1.25 m across, 0.6–1.0 m high | 70–190 |
| Logs | `WoodLog`, `WoodLog_Moss`, `WoodLog_Snow` | about 2.6 × 0.7 m | 280–610 |
| Stumps | `TreeStump`, `TreeStump_Moss`, `TreeStump_Snow` | about 1.4 × 1.0 m | 230–260 |
| Water | `Lilypad` | 1.2 m | 370 |
| Ground cover | `Grass`, `Grass_2`, `Grass_Short`, `Flowers` | 0.3–0.6 m, up to 1.2 m high | 190–410 |

Mossy versions go in woods, parks and shores; plain ones by roads and paths; snowy ones replace
both in snow. Bollards (a 0.9 m post, 0.15 m across) and concrete blocks (1.2 × 0.6 × 0.6 m) are
made in code like the barriers, in the barriers' concrete colour.

## The pack file
`dressing.v0.json`: `{"schema_version": 0, "units": "m", "items": [[x, y, z, model, yaw, scale,
kind, source], …]}`, sorted by chunk and then by priority (`osm`, `shore`, `trail`, `cover`), like
`vegetation.v0.json`. `kind` is `solid` (rocks, logs, stumps, bollards, blocks) or `cover`
(grass, flowers, lily pads). Deterministic by seed: the same extract gives the same file.

## Placement rules
All rules keep items off roads, sidewalks, buildings, parking and each other, as vegetation does,
and drop a rule item within 3 m of a mapped item that does the same job.

**Mapped items.** Each `barrier=bollard`, `barrier=block`, `barrier=boulder` and `natural=stone`
node is one item at its position (a stone is a large rock, scale from `height` if tagged). A
`barrier=bollard` or `block` way gets items along it every 1.5 m. `natural=bare_rock` areas get
rocks scattered at a low density (Poisson spacing about 4 m), mossy near water.

**Shore rocks.** Walk each water polygon's edge in 1 m steps. A step qualifies when the land
just outside is open (no building, wall, parapet, guardrail or retaining wall within 3 m), not
much higher than the water (a car could roll in: the bank drops under about 1.5 m), and within
reach of a road (a drivable edge within 60 m, so it isn't the middle of a wood). Qualifying runs
longer than 6 m get a row 1–2 m back from the edge: rocks at 1.2–1.6 m centres with jitter, a
log every 8–12 m, gaps between items under 1.4 m (narrower than a car) but at least 0.5 m where a
path reaches the water. Canal edges with walls and bridge decks are skipped by the wall test.

**Trail ends.** Where a `footway`, `path` or `cycleway` meets a drivable road and runs into a
park, a wood, grass or open ground (not along the road as a sidewalk, not into a building or a
parking lot), place a blocker 2–4 m in from the road: two rocks either side of the path, or a row
across it with a 1.2 m walking gap, or bollards at 1.4 m centres if the config says so. A path
already blocked by a mapped bollard or block within 15 m gets nothing.

**Ground cover.** Grass clumps and flowers in parks, gardens and the land side of shore rows,
at a density per area kind; lily pads on still water (`water=pond`, `lake`, `basin`, river edges
with no current tag) within 6 m of the shore; logs and stumps in woods and parks, sparse.

## In the game
`ground_dressing.gd` loads `dressing.v0.json` per chunk (like `VegetationBuilder.load_by_chunk`)
and builds one MultiMesh per model per chunk. Solid items are drawn in the near and mid tiers;
cover in the near tier only, fading out over the last 20 m. Solid items get a box or cylinder
collider in the near tier, and register with `PedestrianManager.obstacles` so walkers go around.
Per-chunk caps per preset (deck lower, high higher) keep the file's priority: mapped items are
never dropped before rule items. In snow, each model with a `_Snow` version swaps to it; lily
pads and flowers hide.

## Budget
Rocks are 70–190 triangles; a chunk with 200 rocks and 400 grass clumps is about 120k triangles in
a dozen draw calls before caps. The Deck preset starts at half the high preset's caps; the Deck
frame time on the Ottawa route (`--holdout`) must stay within the existing budget.

## Open questions
1. Bollards at trail ends, or rocks only? (Rocks by default; bollards are what Ottawa uses on
   many paths.)
2. Should a car push a small item (a grass clump, a flower) flat, or drive through it? (Through.)
