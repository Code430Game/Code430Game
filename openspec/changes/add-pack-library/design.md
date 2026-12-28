# Design: the pack library

## Catalog
One list, three kinds of row, in this order:

| Kind | Where it comes from | Verified against | Shown |
|---|---|---|---|
| Installed | `user://packs` and the bundled `packs/` (PackLoader) | already validated | always |
| Listed | the lock's `bundle: false` entries, copied into the build as `res://library.json` by packaging | the lock's `sha256` (and `tree_sha256` after unpacking) | always (offline: no download) |
| Found | GitHub topic search + each repository's releases | the release's own `<asset>.sha256` | after "Find more", online only, marked "not reviewed" |

`library.json` is generated, not edited: `pack_tools lock library` writes it from the lock at
package time, adding each zip's size from the release. A listed pack therefore always matches a
version this build was tested with; a newer game build may list a newer version, which shows as
**Update** on the installed one.

Found packs come from `GET /search/repositories?q=topic:code430-location+fork:true` (and the
other topics), then `GET /repos/<owner>/<repo>/releases?per_page=10`. A release is a pack release
when it has a `.zip` and a matching `.zip.sha256`. One repository can hold several packs (a city's
districts): each `<folder>-v<version>` tag is one row, newest version per folder. Unauthenticated
API limits (about 10 searches and 60 calls per hour per address, as documented in 2026) are
enough for a person browsing; results are cached in `user://library_cache.json` for an hour, and
a 403 for rate limits says so and keeps the cached list.

## Install pipeline
All in `PackLibrary`, off the main thread (a `WorkerThreadPool` task for hashing and unzipping;
`HTTPRequest` with `download_file` for the transfer):

1. Download to `user://library/staging/<id>.zip` (progress from body size). Cancel removes it.
2. sha256 of the file against the expected value. A mismatch deletes it and reports
   "the download doesn't match its published checksum".
3. Unpack with `ZIPReader` into `user://library/staging/<id>/`, entry by entry. Refuse the whole
   zip on any entry that is absolute, contains `..` after normalising, has a drive letter or a
   backslash, is a link, or whose extension isn't in `PackLoader.ALLOWED_EXTENSIONS` (plus
   `pack.json`). Cap the unpacked size (`library_max_unpacked_mb`, default 2048) and the entry
   count, against zip bombs.
4. The zip holds one folder with a `pack.json` (the pack repositories' CI layout); a zip with
   `pack.json` at its root is also accepted. Run PackLoader's manifest checks and data-only
   safety on it. For a listed pack, its `tree_sha256` must match the lock's.
5. Refuse a map whose id is installed in another folder, or a bundled pack's id (a library pack
   can't shadow the build), unless this is an update of the same folder.
6. Move into place: rename the staged folder to `user://packs/<folder>`; an update renames the
   old one to `user://library/old/<folder>-<version>` first and removes it after the rescan
   succeeds, so a failed update keeps the old pack.
7. `PackLoader.reload()`; the new pack is enabled like any newly found pack.

The facade cache keys on pack id and content, so an installed map builds its cache on first play
behind the loading screen (update-cache-build-loading).

## Removing
Refused for bundled packs and for the map being played. Otherwise `OS.move_to_trash` (desktop),
else delete after a confirm dialog naming the pack and its size. Its facade cache folder goes too.

## Custom packs
- Open pack folder: `OS.shell_show_in_file_manager(ProjectSettings.globalize_path("user://packs"))`
  on desktop; on the Deck (no file manager in game mode) the full path is shown with a hint to use
  desktop mode or `scp`.
- Install from file: `FileDialog` (desktop only) on a `.zip` or a folder; same pipeline from step
  3 (a folder is copied into staging first, with the same entry rules).
- Rescan: `PackLoader.reload()`.
- `pack_tools zip <pack dir>` writes `<folder>-v<version>.zip` and `.sha256` in the layout the
  pack repositories' CI uses, so friends can trade files.

## What the game may fetch
- Hosts: `api.github.com` and the hosts GitHub redirects release downloads to (`github.com`,
  `objects.githubusercontent.com`, `release-assets.githubusercontent.com`). Redirects to any
  other host are refused.
- When: only from a player action on the Library page; never at startup or in the background.
- What is sent: the request URL and a `Code430/<version>` user agent. No ids, no player data,
  no token (scripts may pass `GITHUB_TOKEN`; the game never reads one).
- Off switch: `library_online` in settings (default on); off hides Find more and Add from GitHub.
- Failure: offline or GitHub down shows "can't reach GitHub" and keeps the installed and listed rows.

## Packaging and CI
- `fetch-packs.sh` fetches every locked pack (tests need them).
- `package-linux.sh` / `package.sh` copy only `bundle != false` packs, and write `library.json`.
- `deploy-deck.sh --with id,...` copies the named library packs (fetched locally) into the Deck's
  `~/.local/share/godot/app_userdata/Code 430/packs/` after the build, and prewarms their cache.
- `pack_tools lock check` validates `bundle` and refuses a bundled pack depending on a library one.

## Cities and districts
- Grouping key: `map.city.id` when given; else districts sharing origin, CRS and grid rotation
  (DistrictSet's rule) group under the words their names share ("Ottawa Glebe", "Ottawa
  Centretown": "Ottawa"), or the first one's `name`.
- In the Packs list A plays a city (a second press confirms); Right and Left show and hide its
  districts, where A turns one on or off for the next load. A city itself has no off switch.
- The city row shows the city name, district count, total size and the newest state of its
  districts (installed / update / partly installed). Expanding it lists the districts.
- The importer copies `city` from the region file into `pack.json`; the pack template's region
  README documents it. Ottawa's and Rive-Nord's regions gain it on their next re-export.

## Decided
- Ottawa stays bundled (113 MB unpacked, 17 MB zipped in 2026-12): the primary area and the demo.

## Open questions for review
- Should the Library also offer a game update when a listed pack needs a newer `engine_api`?
  (Proposed: show "needs a newer game" and stop there.)
