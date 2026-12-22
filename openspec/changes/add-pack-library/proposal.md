# Change: A pack library, so builds carry only the core and players add the rest

**Status: proposed 2026-12-22 (human, after the Rive-Nord map: "We should figure out a sort of pack library / download method. One so not every pack needs installed with every game update, and also so that users can add their custom ones easier. That should probably be figured out before we do the next pack addition." The older install plan in add-pack-repositories section 3 "would be an old plan, so we should feel free to expand on it.")**

## Why
Every pack in `packs.lock.json` ships inside every build (217 MB today, most of it Ottawa), and each
new city would add 50-100 MB to everyone's download, including personal maps like Rive-Nord that
only one player wants. Players who make their own packs have no path but copying folders into a
hidden directory. A build should carry a small core; everything else should come from a library
the player browses and installs from inside the game, and their own packs should be one step to add.

## What Changes
- **Bundled and library packs.** Each `packs.lock.json` entry gains `bundle` (`true` or `false`;
  absent means `true`, so today's lock is unchanged). Packaging ships only bundled packs. CI still
  fetches every locked pack, so library packs are tested against the build that lists them.
  Split (human, 2026-12-22): bundled = the base content, characters, the first story, the
  proving ground and **Ottawa**, the primary area: the map tuned from real knowledge and the
  demo for new players ("we leave it in for now"); library = every other map and story,
  starting with Rive-Nord.
- **Cities and their districts.** The Packs list and the Library show a city as one main row
  (Ottawa) with its districts as sub-rows (Centretown, the Glebe, Hintonburg), so which
  districts a city includes can change without the menu changing. A district names its city
  with an optional `map.city` in `pack.json` (`{"id": "ottawa", "name": "Ottawa"}`; additive,
  absent = its own row), written by the importer from the region file. Districts that share an
  origin and grid but give no city still group, under the first one's name. Installing or
  updating a city row fetches all its districts; a district row can be installed on its own.
- **The library catalog.** Two sources, shown together on a new **Library** page of the Packs tab:
  - **Listed packs:** the lock's library entries, built into the game (id, name, repository, tag,
    size, sha256). They work offline as a list, are pinned to versions tested with this build, and
    their downloads are checked against the lock's own sha256.
  - **Found packs:** "Find more" searches GitHub for the pack topics (`code430-location`,
    `code430-story`, `code430-characters`, `code430-ads`) and reads each repository's latest
    releases. They are marked "not reviewed", checked against the release's published sha256,
    and validated like any pack.
  - **Add from GitHub:** an `owner/repo` (and optional tag) typed with the on-screen keyboard,
    for a friend's pack that isn't tagged or is new.
- **Installing, updating, removing.** Install downloads the release zip into a staging folder in
  `user://`, checks its sha256, unpacks it with strict path rules (no absolute paths, no `..`, no
  links, only the loader's allowed file types), runs the loader's manifest and safety checks, then
  moves it into `user://packs/<folder>` in one step and rescans. A progress bar and Cancel; a
  failure leaves nothing behind and says why. An installed pack whose catalog entry is newer shows
  **Update**; nothing updates by itself, and the map being played is never replaced mid-session.
  **Remove** moves the folder to the trash where the platform has one, else deletes it after a
  confirm. Bundled packs can't be removed (they are part of the build), only disabled.
- **Custom packs, made easy.**
  - **Open pack folder** opens `user://packs` in the system file manager (desktop), or shows its
    full path (Steam Deck game mode).
  - **Install from file** takes a pack `.zip` or a folder (desktop file dialog), with the same
    checks as a download.
  - **Rescan** picks up a folder copied in while the game runs.
  - `pack_tools` gains `pack_tools zip <pack>`, which makes the same zip and sha256 the pack
    repositories' CI publishes, so a hand-made pack installs like a released one.
- **What the game may fetch** (new: the game has never used the network). Only on a player's
  action (opening Find more, Install, Update, Add from GitHub): GitHub's API for topic search,
  repository releases, and release asset downloads. No background checks, no telemetry, no
  account. Requests carry a generic `Code430/<version>` user agent. A **Library: online** setting
  (default on) turns all of it off; listed packs still show, marked "download needs online".
- **The Deck.** `scripts/deploy-deck.sh --with <pack-id>[,...]` installs library packs into the
  Deck's `user://packs` alongside the build, so a personal map reaches the Deck without being
  bundled. The in-game Library works there too.
- **Supersedes** add-pack-repositories tasks 3.1-3.2 (`install-pack.sh` and the "Add from GitHub"
  stage). `scripts/install-pack.sh` stays as a thin wrapper over the same steps for scripts and CI.

## Authority model (co-op)
Packs are local files on each machine; nothing here is replicated. A co-op session needs every
peer to have the host's map (same id and version) and enabled story packs. Until networking
lands, single player is the only path. The gap: a joining peer missing a pack should be offered
it from the Library (listed or by repository); task added to add-coop-multiplayer section 6.

## Impact
- Affected specs: packs (ADDED: Bundled And Library Packs; ADDED: Cities And Districts; ADDED: The Pack Library; ADDED:
  Installing A Pack; ADDED: Updating And Removing Packs; ADDED: Custom Packs; ADDED: What The
  Game May Fetch).
- Affected code: `packs.lock.json` and its schema, `scripts/package-linux.sh`, `package.sh`,
  `deploy-deck.sh`, `fetch-packs.sh`; `tools/pack_tools` (lock `bundle`, `zip`); new
  `game/core/packs/pack_library.gd` (catalog, download, verify, unpack, install) and
  `pack_zip.gd` (safe unpack); the Packs tab (`game/ui/pause/pause_menu.gd`) gains the Library
  page; settings gain `library_online`; tests with a local fake release server.
- Pack format: an optional `map.city` in map manifests (additive, like `facade` and
  `grid_rotation_deg`); `packs.lock.json` gains an optional `bundle` (additive).
- Size: the Linux build drops Rive-Nord (55 MB) now, and every future library pack.
- Not in this change: a registry service of our own, ratings or comments, paid or private-only
  packs beyond a token from the environment for scripts, system (code) packs, automatic updates.
