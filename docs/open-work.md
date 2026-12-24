# Open work

Every change below is ready to pick up: an OpenSpec change in `openspec/changes/<id>/` with a
`proposal.md`, `tasks.md` and spec deltas that pass `openspec validate --strict`. Read
`CONTRIBUTING.md` first, then the change's folder. Claim a change before starting
(`CONTRIBUTING.md`, Claiming work).

Updated 2026-12-24.

## Ready to build

Medium:

| Change | What | Depends on | Touches |
|---|---|---|---|
| `add-world-menu` | a Testing tab (behind Tester options) for weather, time and day length, and "Go to" a place from the map legend, so any feature can be checked in minutes | nothing | pause menu, weather, clock, map legend, testbed, co-op sync |
| `add-play-log` | the game logs what happened (ambulance arrived, rain started, traffic lights at night) so Deck checks are confirmed from the log; testers can attach it to reports | nothing | new `game/core/playlog/`, one-line calls in the gameplay systems, `tools/playlog`, the report form |
| `update-parking` | lot layout passes, street-side parking lanes | the maintainer's lot screenshots for the layout half | importer parking, lot builder, lanes and markings |
| `add-district-edge` | proper closures and a fog fade at the map edge | nothing | importer barriers, edge builder, traffic |
| `add-underpass-interiors` | lights, retaining walls, tone-gated shelters | nothing | underpass builder, pedestrians, content modes |
| `add-skywalks-and-building-parts` | footbridges and buildings over roads | nothing | importer pedestrian/buildings, building builder |
| `add-fire-response` | small fires and fire trucks | ambulance dispatch (merged) | new `fires.gd`, emergency dispatch, crash hook |

Large:

| Change | What | Depends on | Touches |
|---|---|---|---|
| `adopt-art-kit` | Quaternius CC0 kit for vehicles, people, trees and props, and building facades, in four stages | nothing (licence receipts first) | third-party assets, vehicle catalogue, character pipeline and walk shader, vegetation, building builder |
| `update-combat-and-movement-feel` | readable incoming hits, tone-specific impacts and shooter confirmation, pooled effects, more responsive on-foot movement and co-op cues | maintainer review, existing play log and co-op paths | player, rig, combat effects, police, factions, pedestrians, testbed, HUD, co-op sync |
| `update-houses-and-yards` | house types with doors and porches, front lawns, fenced backyards | nothing | importer buildings and a new yards stage, building builder, dressing |
| `update-commercial-buildings` | office facades with a base and a top, business signs (generic names), posters by tone | nothing | importer businesses, building builder and shader, dressing, content modes |
| `add-landmarks` | custom landmark models replacing generated buildings; Parliament first | nothing | pack format, a landmark builder, building builder, vegetation |
| `add-hover-cars` | dystopia flying cars | helicopter (merged) | new hover car, catalogue, controls, traffic, police |
| `add-two-wheelers` | bicycles and motorcycles | nothing | importer bike lanes, traffic, vehicles, character rig |
| `add-bus-routes` | numbered routes, signs, shelters | nothing | importer routes, traffic, bus mesh, dressing |
| `add-rail` | the Confederation Line with trains | nothing | importer rail, track builder, trains, co-op |
| `add-character-features` | more clothes and hair, crowd LODs | `add-character-detail` (built, awaiting its Deck try) | character profile/mesh/rig, pedestrian shader |
| `add-story-pack` | the first mission, "First Ride", with the Double Cross crew as the antagonist | `add-pack-loader` (merged #100), `add-hostile-gang` (merged #97) | missions, markers, co-op |
| `add-pack-repositories` | (Ottawa moved to Code430Packs/Location-OttawaOnCa, pinned in packs.lock.json; left: ads-generic, same-id replacement, placements, install-pack.sh, Deck) each location (city, one pack per district), story and ads pack in its own repository in `Code430Packs` (`Location-OttawaOnCa`); the game pins them in a lock file; install a pack from a repository | organisations created and the game moved (`Code430Game/Code430Game`); `add-pack-loader` (merged #100) | CI, packaging, pack tools, docs; moves `packs/ottawa-centretown` out |
| `add-district-stitching` | neighbouring districts of one city played as one map: chunks from the district that owns them, roads joined at borders, one minimap | `add-pack-repositories` (shared origin, borders on the chunk grid) | `PackLoader`, `MapPack`, chunk streamer, road graph, lane paths, wayfinding, importer |
| `update-audio-pass` | positional city sound, engine per class | the maintainer schedules an audio round | audio, traffic, emergency managers |

## Files several changes touch

Coordinate (or land one before the other) when two changes share these:

- `game/actors/character/character_rig.gd`: `add-two-wheelers`, `add-character-features`,
  `adopt-art-kit`, `update-combat-and-movement-feel`.
- `game/actors/combat/shooter.gd` and `combat_effects.gd`: `add-vehicle-and-building-damage`,
  `update-combat-and-movement-feel`. Coordinate `shooter.gd` with `add-police-combat`.
- `game/core/net/world_sync.gd` and `player_sync.gd`: `add-coop-multiplayer`,
  `add-vehicle-and-building-damage`, `update-combat-and-movement-feel`.
- `tools/osm_import/elevation.py`, `barriers.py`, `bridges.py`, `pack.py` and the golden
  fixture: `update-junction-surfaces`, `add-district-edge`, `add-skywalks-and-building-parts`,
  `update-parking`, `add-bus-routes`, `add-rail`. Any of these re-exports the pack, so build
  one at a time, rebase, and regenerate the pack and golden last.
- `game/world/traffic/lane_graph.gd` and `marking_builder.gd`: `update-parking`,
  `update-junction-surfaces`, `add-two-wheelers`, `add-bus-routes`.
- `game/scenes/play_testbed.gd`: almost everything; keep edits small and rebase often.

## Waiting on the maintainer's Deck try

Built and merged; each is archived once its Deck checks pass. Run
`scripts/deck-bench.sh --change <id> --task <n.n>` for benchmarks with the Deck on the network
and the game closed. After a play session, run `scripts/deck-playlog.sh` to see which annotated
tasks have matching events. Pass `--tick` to record that evidence in OpenSpec. The maintainer
still checks appearance, feel and routes that the log does not capture.
- `add-road-shoulders` 3.2 (now with the 1.4 infill and gores)
- `update-garage-polish` 2.1 (NAC drive, logged) and 2.2 (minimap)
- `update-garage-entrances` 5.1 (entrance review), 5.2 and 5.3 (garage drives, logged)
- `update-junction-surfaces` 3.1 (Deck benchmark)
- `add-pack-loader` 4.3 (pack toggle, logged) and 4.4 (palette after restart)
- `update-traffic-headlights` 2.2 (night drive, logged) and 2.3 (visibility)
- `add-world-menu` 3.2 (Testing tab and Go to picks, logged)

`add-coop-multiplayer` still needs:
- the tone sent on join (1.3);
- mission state (3.4), once missions exist;
- a hosting profile (5.1);
- a four-player session (5.2).

## To propose

Ideas the maintainer wants on the list, with no OpenSpec change yet:
- **Game website:** `Code430Game/Code430Game.github.io` on GitHub Pages; later a pack directory
  from the `code430-*` topics in `Code430Packs`.
- **Real traffic lights** (maintainer, 2026-12-24): today's are a plain pole and one coloured
  head per approach (`signal_heads.gd`). Wanted: mast arms over the roadway with separate red,
  amber and green lenses; on larger roads one head per lane; pedestrian signals. Placed from
  the ~1,100 junctions mapped as `traffic_signals`.
- **Highway signs** (maintainer, 2026-12-24): overhead and roadside guide signs on the 417 and
  its ramps (exit numbers, destinations) from OSM `destination`/`junction:ref` tags, generic
  names only, with gantries.
- **Street furniture** (2026-12-24): street lights every ~30 m that glow at night, post boxes,
  fire hydrants, benches and bins. Few are mapped in OSM, so use mapped ones where they exist and
  place the rest by a seeded rule. Kit models with LODs, inside the Deck budget.
- **Street trees and the street surface** (maintainer, 2026-12-24): Bank Street's trees are real
  (mapped from the city inventory) but sized like park trees. Ash is "columnar" at 10-18 m (it
  reads as birches out of the sidewalk); lilac and crabapple aren't in the species list and
  become 7-14 m broadleaf trees. Wanted: per-species sizes with small ornamentals, a height and
  crown cap tied to the sidewalk's width, and a tree grate or pit at the base. Manhole covers and
  drains in the road with the same pass. Needs a pack re-export.

## Small fixes (no proposal needed, open a `fix/` PR)

- **Signs (billboards) in the middle of roads:** check the rule from `19d8c7f` holds wherever
  the human reports more.
- **On-screen keyboard on the Deck:** resolved 2026-10-08, the human reports Steam's keyboard now shows for the report form; no Steamworks dependency needed. Re-open only if it stops.
- More in `docs/backlog.md`.

## Maintainer feedback with no change yet

- The proving ground's turf (2026-12-08, after `add-hostile-gang` was archived): six on one
  across a huge open area is not fair. It needs more obstacles and better terrain. "Go to" now
  lands outside a corner of the turf. The first fights were easier than they should have been:
  a line-of-sight bug hid the player from the crew, and a recent round of combat fixes removed
  it. The crew seeing the player is now correct, so the fairness work is cover and numbers.

## Deck checks without a person

`scripts/deck-run.sh --name <label> --seconds N -- <game flags>` runs the build on the Deck
with testbed flags and brings back the output, the last frame at 1280x800 and the play log to
`build/deck-run/`. Use it for "does this place look right" and "does this event fire". Allow
about 25 s of the run for the joined Ottawa districts to load.

For a police firefight with nobody playing, add `--wanted=3 --holdout`: the game builds a
walled corridor with a raised dock where the player stands, officers come up the corridor and
shoot, and the player returns fire on a timer.

## Genre features with no change yet

Things games of this kind have that no spec or open change covers (review of 2026-12-08). Each
becomes a proposal when it is picked up; the first two come before the rest because pickups,
skills and missions all need them.

- **Saving:** the player's progress, cash, weapons and skills kept between sessions.
- **Money:** one wallet shared by pickups, skills and missions, and things to spend it on.
- **Grenades** (maintainer, 2026-12-08): a thrown weapon for a crowd, with a paint grenade as
  the clean variant. Wanted for the gang fight, where six on one on foot is a swarm.
- **Ways into a gang fight:** driving in and running members down before getting out, so the
  fight is not only walking in on foot.
- **Safehouses:** a place to save, keep cars and change clothes.
- **A player waypoint** on the map with a route line on the minimap.
- **Ways to lose the police:** a respray shop, changing cars out of sight, roadblocks, more
  than three stars.
- **Side jobs** on systems that exist: taxi fares, ambulance runs, bus routes, deliveries,
  street races with the lap timer.
- **Things to find:** hidden items, stunt jumps off the bridges and ramps, landmarks.
- **Shooting from a car.**
- **Robbing a shop till** (with building interiors).
- **Mission rewards and chains** (the first story pack leaves both out).
- **A stats page** from what the play log already records.
- **Turf takeover.**
- **Street events** that happen without the player: a chase, a crash, a fight.
