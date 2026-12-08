## 1. Base pack
- [x] 1.1 `game/content/base/pack.json`: id `code430.base`, type `story`, data-only, `version` tracking the game; a `content` index listing `ads.v0.json`. Make sure the export includes `content/` (`export_presets.cfg` include filters, if any).
- [x] 1.2 `game/content/base/ads.v0.json`: about ten original parody ads (no real brands, people or logos), each with clean, gritty and dystopia variants within the content policy (`AGENTS.md`, `docs/` content policy), passing `ads.schema.v0.json`.
- [x] 1.3 `PackLocator.search_dirs()` adds the built-in directory last, so an installed `code430.base` shadows it. `PackLoader` always loads `code430.base` (listed as built-in, not toggleable).

## 2. Registry precedence
- [x] 2.1 `PackLoader.items(type)`: one item per `id`; precedence active map, then its districts, then other enabled packs, then base; items without an `id` are kept. The order of the result stays deterministic (billboards pick by session seed).
- [x] 2.2 A content entry's `"base": "replace"` drops the base pack's items of that type when that pack is loaded. The manifest schema (`docs/pack-format/pack.schema.v1.json` or the current one) and `tools/pack_tools` validation allow it.
- [x] 2.3 Tests (gdUnit):
  - base ads load with no pack ads;
  - a pack ad with a base ad's id replaces it;
  - `"base": "replace"` removes the base ads;
  - precedence between the map and another pack;
  - tone filtering still applies;
  - the proving ground gets billboards.
  Tests for the validator in pytest.

## 3. Docs and checks
- [x] 3.1 `docs/pack-format/README.md`: base content, precedence, override by id, `"base": "replace"`.
- [x] 3.2 `scripts/ci-local.sh --quiet` exits 0; `openspec validate add-base-content --strict`.
- [x] 3.3 Mac screenshot of a billboard on the proving ground and in the Glebe (they have none today).
  - 2026-12-01 reviewer: `screenshots/proving-ground-and-glebe.jpg`. Proving ground: 11 boards from the 10 base ads ("SNOWCLASP LOCKS, Skip the broken window." in gritty). Glebe: 509 boards from 18 ads (base plus Centretown's); the shot catches a board from behind.

## 4. Deck
- [x] 4.1 **Stop: the human sees billboards in the Glebe and on the proving ground on the Deck.**
  - 2026-12-08, maintainer: "There are billboards."
