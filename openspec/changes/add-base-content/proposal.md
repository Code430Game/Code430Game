# Change: Base content in the game, which packs can override

**Status: approved 2026-12-01 (human, after a Centretown re-export dropped its ads: "I feel
like we need one at the base level with the option for the packs to override it.")**

## Why
Billboard ads only come from packs. `play_testbed._setup_billboards` returns early when
`PackLoader.items("ads")` is empty. So:
- the Glebe, Hintonburg and the proving ground have no billboards at all (none of them ships an
  `ads.v0.json`);
- Centretown's boards went blank on the Deck when a re-export lost its `ads.v0.json`.

The registry (`PackLoader.items`) concatenates every loaded pack's items. Nothing matches ids,
so a pack can't replace an item another source provides.

## What Changes
- **A built-in base pack, `code430.base`, ships inside the game.** It lives in
  `res://content/base/`, with a `pack.json` and `ads.v0.json`. It's discovered after every
  other search directory, so any installed pack with the same id shadows it. It's always
  loaded, like the active map.
- **Base ads.** About ten original parody ads, each with clean, gritty and dystopia variants
  that follow the content policy. Every map gets billboards, whatever its pack ships.
- **Override by id.** `PackLoader.items(type)` keeps one item per id. The precedence is:
  1. the active map and its districts;
  2. other enabled packs;
  3. the base pack.
  A pack overrides a base ad by shipping one with the same id. Items without an id are kept
  as today.
- **Replace the whole base set.** A content entry may say
  `{"type": "ads", "path": "ads.v0.json", "base": "replace"}`. The pack's items of that type
  are then used instead of the base pack's, for a map that wants only its own ads.
- **Docs and schema.** `docs/pack-format/README.md` covers precedence, override by id and
  `"base": "replace"`. The manifest schema allows the `base` key on content entries.

## Impact
- Specs: project-foundation (ADDED: Built-in Base Content).
- Code:
  - `game/core/packs/pack_loader.gd` (discovery of the built-in folder, precedence, override
    by id, replace);
  - `game/world/packs/pack_locator.gd` (the built-in directory last);
  - `game/content/base/` (new);
  - the pack manifest schema and its validator in `tools/pack_tools`;
  - docs and tests.
- The car radio's built-in stations (`core/audio/radio/radio.v0.json`) could move into the
  base pack later. Not in this change.
- No pack re-export or release is needed. Centretown's ads keep working, and win over the base
  set by precedence.
