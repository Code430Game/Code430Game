## 1. Bundled and library packs
- [ ] 1.1 `bundle` in `packs.lock.json` and its schema (absent = true); `pack_tools lock check` refuses a bundled pack that depends on a library one; Rive-Nord locked with `bundle: false`
- [ ] 1.2 `package-linux.sh` / `package.sh` ship only bundled packs and write `res://library.json` (`pack_tools lock library`, with zip sizes)
- [ ] 1.3 `deploy-deck.sh --with <id>[,...]` installs library packs into the Deck's user pack folder and prewarms their cache
- [ ] 1.4 Tests: pytest for the lock field, `library.json` and the dependency rule; a packaging dry run lists the right packs

## 1b. Cities and districts
- [ ] 1b.1 Optional `map.city` ({id, name}) in pack schemas v0/v1, the importer (from the region), docs and the pack template
- [x] 1b.2 Grouping in PackLoader (shared origin/grid); the Packs list shows city rows with districts folded under them, each on or off for the next load
- [ ] 1b.2b Group by `map.city` when given; the Library shows the same rows and installs or updates a whole city
- [ ] 1b.3 (first two done with 1b.2) Tests: Ottawa's three districts group under one row; a lone pack stays its own row; districts without `city` but one origin group

## 2. Install pipeline
- [ ] 2.1 `PackZip`: safe unpack (absolute, `..`, drive letters, backslashes, links, extensions, size and entry caps); gdUnit tests with crafted zips
- [ ] 2.2 `PackLibrary`: download to staging with progress and cancel, sha256, unpack, PackLoader checks, `tree_sha256` for listed packs, shadowing rules, atomic move, reload; failures leave nothing behind
- [ ] 2.3 Update (old folder kept until the rescan succeeds) and remove (trash or confirm; not bundled, not the map in play; its facade cache too)
- [ ] 2.4 Tests against a local fake release server: listed install, tampered zip refused, path escape refused, update rollback, remove

## 3. Catalog
- [ ] 3.1 Listed rows from `library.json`; installed rows from PackLoader; Update when the listed version is newer
- [ ] 3.2 Found rows: topic search and releases, one row per `<folder>-v<version>` (newest), "not reviewed", hour cache, rate-limit message; Add from GitHub (`owner/repo[@tag]`)
- [ ] 3.3 Network rules: allowed hosts and redirects, generic user agent, `library_online` setting; tests

## 4. Packs tab
- [ ] 4.1 Library page: rows with name, kind, version, size, source (listed / found / installed), Install / Update / Remove, progress and Cancel; controller and on-screen keyboard
- [ ] 4.2 Custom packs: Open pack folder (Deck: show the path), Install from file (desktop), Rescan
- [ ] 4.3 `pack_tools zip <pack>`; docs: `docs/pack-format/README.md` "Sharing a pack", CONTRIBUTING, the pack template README
- [ ] 4.4 add-pack-repositories tasks 3.1-3.2 point here; add-coop-multiplayer section 6 gets the missing-pack task

## 5. Verification
- [ ] 5.1 `scripts/ci-local.sh`
- [ ] 5.2 Deck: a build without Rive-Nord; install it from the Library on the Deck and drive it
