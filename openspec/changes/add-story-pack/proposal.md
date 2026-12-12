# Change: Stories and the first mission, "The Bone"

**Status: proposed 2026-10-02 (human asked for a slate of proposals that other agents can pick up in fresh contexts). Depends on `add-pack-loader` (built). Revised 2026-12-12 with `add-trailer-scenarios` and approved for building the same day (the human: "Let's do the code work for getting the stories into the game."): the first mission is "The Bone", the trailer's mission, and stories gain main and side lines, gates and a story-complete event. The human: "I feel like this should also be the first example mission. That would introduce missions and story to the game. That way we don't need to tell everything in the trailer. We would need to add mainline stories and sideline stories with gates and then a story complete type event." On the bone: "Simple is best. That works in a hilariously easy way."**

## Why
Phase 4 ends with "first story pack with one complete mission". Until a mission runs from pack
data, the platform promise is untested: a story author has no schema to write to, no runner to
evaluate it, no way to place a character on the map or put a marker on it. One mission,
declared entirely in JSON, proves the whole path and gives the city its first reason to drive
somewhere. It is also the trailer's story (`add-trailer-scenarios`): the same mission in all three
styles shows what a story pack is, so the trailer doesn't have to explain it.

## What Changes
- **Mission schema** `docs/pack-format/mission.schema.v1.json`: `id`, `title`, `descriptors`,
  `variants` keyed by mode plus `fallback` (title, giver lines, objective texts, item name), a
  `giver` (character profile or `random` with a seed, local `x`/`z`, facing), an ordered
  `objectives[]` of typed steps (`go_to`, `enter_vehicle`, `follow`, `deliver`, `survive_until`,
  and two new ones, `grab` and `escape`),
  each with a position and radius where it applies, HUD text and a marker, and `fail` conditions
  (`deadline_s`, `abandon_radius_m`). No rewards yet.
- **`MissionRunner`** (`game/core/missions/mission_runner.gd`, a node the testbed adds): loads
  `items("missions")` from the registry, places each mission's giver through the character
  pipeline (`CharacterRig` with the profile, idle, an interact prompt within 2.5 m like vehicle
  entry), opens a text dialogue box on interact (`game/ui/missions/dialogue_box.gd/.tscn`,
  controller-driven: accept to continue, cancel to decline), then evaluates objectives against
  world state each physics tick: player positions from `Players.all()`, driving state from
  `Player.is_driving()`, traffic agents for `follow`, a timer for `survive_until` and the
  deadline. Success and failure show a HUD line for a few seconds; the mission is offered again
  by the giver.
- **Markers:** the current objective draws on the minimap and the overview map
  (`map_renderer.gd` gains an overlay layer; `minimap.gd` and `overview_map.gd` draw it) and as
  a world marker (a tall thin beam, `Label3D` distance text) that is visible from the deck
  preset's draw distance. The HUD shows objective text and the countdown.
- **New steps:** `grab {x, z, radius_m, guarded_by}` picks up the mission item at a place a
  faction holds (its members guard it as on any turf); `escape {}` is done when the holder has no
  wanted level and no gang heat and is outside the turf. If the holder is busted or downed, the
  item drops where they fell and any other player can pick it up.
- **Stories:** a story pack's `stories.v1.json` groups missions into **stories**, each `main`
  (the line the pack is about) or `side` (optional), with an ordered mission list and **gates**:
  a story or mission is offered only once the stories or missions it names are complete. When a
  story's last mission succeeds, the game raises a **story complete** event: a full-width HUD card
  with the story's title, a play-log event, and a signal scenarios can wait for. Completed stories
  and missions are saved (the host's save in co-op), so gates hold across sessions.
- **First story pack** `packs/code430-story-the-bone` (type `story`, v1, depends on
  `code430.ottawa-centretown`): one main story with one mission, "The Bone". A dog's bone has been
  stolen; get it back. It is a bone in every style, and the thieves are **the Alley Cats** in
  every style, which is the same joke: a human street gang called the Alley Cats in `gritty` (the
  fallback, `crime: mild`), Alley Cat Recovery, a clinic's repo-men, in `dystopia`
  (`dystopia_tech: mild`, `crime: mild`), and actual alley cats in `clean`. Steps: meet the dog's owner,
  `go_to` the thieves' turf, `grab` the bone, `escape`, `deliver` it back to the dog. In co-op,
  the mission fails only if every player is busted or downed; the trailer's bad ending (one
  player busted) and good ending (the other gets the bone home) are this mission played out.
- **Co-op:** the host runs mission state (offered, active, step index, timer) and sends it to
  peers reliably on every change; any peer inside an objective's radius completes that step; the
  dialogue is shown to the peer who talked to the giver, others see the HUD line. A mission
  with no allowed variant for the session mode is not placed at all.
- **Not in this change:** checkpoints and retry from a step,
  rewards or economy, cutscenes, voice, NPC vehicles that drive for the player, mission scripting
  beyond the typed steps, an in-game mission list.

## Impact
- Affected specs: `missions` (new, with stories, gates and the story-complete event), `wayfinding`
  (new requirement: Mission Markers), `factions` (ADDED Animal Crews).
- Affected code: `game/core/missions/mission_runner.gd`, `mission.gd` (parsed definition and
  step evaluators), `game/ui/missions/dialogue_box.gd/.tscn`, `mission_hud.gd` (new),
  `game/ui/map/map_renderer.gd`, `minimap.gd`, `overview_map.gd`, `game/actors/character/`
  (a placed idle NPC built from `CharacterRig`), `game/scenes/play_testbed.gd` (`--mission=id`
  starts a mission at spawn for screenshots), `game/core/net/world_sync.gd` (mission state RPC),
  `docs/pack-format/mission.schema.v1.json`, `stories.schema.v1.json` and README,
  `tools/pack_tools/validate.py` (mission files through the generic descriptor checks plus
  position-inside-map-bbox; gates name stories and missions that exist), `game/core/missions/story_progress.gd`
  (gates, completion, the save), `game/ui/missions/story_card.gd`, `packs/code430-story-the-bone/`,
  tests (`test_missions.gd`, `test_story_progress.gd`, validator tests).
- **The Alley Cats** (the pack's own `factions.v0.json` and turf, the first gang turf in Ottawa):
  a faction whose `clean` variant uses cat bodies. Cats **trip** the player instead of throwing
  paint: a slapstick tumble, no damage, the carried item flies out of their hands and lands
  nearby, and the tumble counts as a tag (enough tags and the player is tagged out, as with the
  paint crews). The player's paint and water never mark a cat: a hit cat **flinches and dodges**,
  pausing for a moment, and after a few dodges it runs; a paint balloon landing near cats sends
  them **leaping to a clean spot**, where they pause before coming back. The Double Cross stays
  as it is, including its human paint crew in clean.
- Animals: the dog is Quaternius's Pug (CC0); the cats are J-Toastie's Cat (CC-BY, credited), animated by us in Blender.
- Performance: one placed NPC with a rig, one marker, a few distance checks per tick. No
  measurable cost expected; Deck measured.
- Authority: host-owned mission state, as `coop-session` Host-Owned World already requires.
  Tone: variants through `ContentMode.pick_variant`; the runner never reads mode ids.
