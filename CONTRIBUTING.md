# Contributing to Code 430

Code 430 is built mostly by AI agents, and contributions from anyone, written by you, your
agent or both, are welcome. A PR is judged on its spec, its tests and CI, not on who or what
wrote it (see `AGENTS.md`).

## Start here

1. Read `VISION.md` (what we're building), `AGENTS.md` (the rules every contributor and agent
   follows) and `openspec/AGENTS.md` (how changes are specified).
2. Set up the project with the README: Godot 4.7.2 (pinned in `.godot-version`), Python 3.11+
   with `uv`, and the OpenSpec CLI (`npm install -g @fission-ai/openspec@latest`).
3. Pick something from `docs/open-work.md`. Every item there is a ready OpenSpec change under
   `openspec/changes/<id>/` with a proposal, tasks and spec deltas, written so an agent can pick
   it up cold.

If you use an agent, point it at this file, `AGENTS.md` and the change folder, and have it
start from a fresh context for each change.

## Claiming work

Open an issue titled `claim: <change-id>` (or comment on an existing one) before you start,
so two people don't build the same thing. If a claim sits for two weeks with no draft PR, it is
free again. Bug fixes don't need a claim; just open the PR.

New ideas start as a proposal: run `openspec` to scaffold a change in
`openspec/changes/<id>/`, make sure `openspec validate <id> --strict` passes, and open a PR
with only the proposal. The maintainer approves the direction before code is written.

## Making the change

- **Branch:** `change/<id>` for a change, `fix/<topic>` for a bug fix.
- **Tasks:** work through `tasks.md`. Tick a task only when its tests pass, and write what you
  found under it. Leave Steam Deck benchmarks and the maintainer's play gates open until the
  Deck pass supplies evidence.
- **Tests:** every behaviour gets a test. gdUnit4 for the game (`game/tests/`, no orphan nodes),
  pytest for the tools (`tools/tests/`). Run `scripts/ci-local.sh` before every push; set
  `GODOT_BIN` if `godot` isn't on your path. CI runs the same steps. Agents: use
  `scripts/ci-local.sh --quiet`. It prints one line per step, and on a failure the failing
  tests with their messages, the log under `build/ci/` and the command to rerun just that.
  While working, run single test files rather than the whole suite. The game tests run in three
  processes at once (`scripts/run-game-tests.py`; `CI_GAME_TEST_JOBS` changes that), each with
  its own `user://`, so a test must not rely on another suite having run before it. A suite
  that only steps physics can add `# ci: fast clock` to run without waiting for real time; never
  one that waits on audio, a loading map or other worker threads.
- **Screenshots:** anything visible needs before and after screenshots in the PR. The testbed
  takes them from the command line:
  ```
  godot --path game --resolution 1280x800 -- --benchmark=8 --preset=deck \
    --camera=px,py,pz,tx,ty,tz --screenshot=/tmp/shot.png
  ```
  Useful flags:
  - `--spawn=x,z`, `--time=HH`, `--tone=clean|gritty|dystopia`
  - `--traffic=0 --peds=0` to clear the streets
  - `--wanted=N` (plus `--police-log`) for chases
  - `--weapon=1|2 --shoot=N` for weapons, `--wheel=N` for the weapon wheel open on entry N
  - `--knockdown-every=S` (plus `--ambulance-log`) for ambulances
  - `--gang=N` (plus `--turf-log`) for a crew of N and a leader on a turf round the player, in any pack
  - `--packs=id,id` pins the enabled non-map packs for the run (the saved set in `user://packs.cfg` is untouched); `--menu=packs` opens the Packs tab
- **Performance:** the Steam Deck is the baseline (`AGENTS.md`, performance budget). Run
  `--benchmark=40 --autodrive --preset=deck` on main and on your branch, back to back on the
  same machine, and quote both in the PR. If you have a Deck, say so and include its numbers;
  otherwise the maintainer runs the Deck pass before the change closes. Ignore baseline
  numbers written in older `tasks.md` files.
  With a Deck on the network, `scripts/deck-bench.sh` does the Deck pass in one command:
  - it packages and deploys, runs the benchmark in Game Mode, and prints the measured render
    times (the line to quote; frame times on the Deck sit on gamescope's pacing steps);
  - `--ref main --ref <branch>` compares two builds back to back;
  - `--change <id> --task <n.n>` writes the medians under that task in `tasks.md` without
    ticking it;
  - `--dry-run` shows the plan.

  It refuses while the game is running on the Deck.
- **Deck play checks:** After playing and quitting on the Deck, run
  `scripts/deck-playlog.sh [host]` to copy local logs into `build/playlog/` and report the
  annotated tasks it saw. Use `--dry-run` to preview the commands and `--tick` to record the
  session and elapsed event times beside seen tasks. To recheck existing copies, run
  `cd tools && uv run python -m playlog check` (add `--tick` to update the tasks).
  The game samples position and frame times once a minute and counts nearby traffic headlights
  in each nighttime sample. Give those checks a minute in play. Co-op hosts supply the world events. Guests log their own
  actions and samples.

  Add a `<!-- playlog: … -->` comment on an open task or the line immediately below it.
  Write an event from `game/core/playlog/events.json`, optionally with field comparisons such
  as `weather_changed kind=rain` or `traffic_night_headlights count>=1 driving=true`.
  Join requirements with commas to require all of them in a single session. Use `session.tone`
  for a session-header field. Keep questions about appearance, feel and fairness as separate
  tasks for the maintainer.
- **Map data:** changes under `tools/osm_import` mean re-exporting the Ottawa pack (command in
  the README) and regenerating the golden fixture in `tools/tests/golden/`. Overpass can be
  slow or fail. Set `CODE430_OSM_CACHE` to a directory of your choice to cache its responses
  between runs. They also mean regenerating the proving ground: `scripts/regen-proving-ground.sh`
  rebuilds `packs/proving-ground` (and the inputs under `regions/proving-ground`) from the
  generator in `tools/proving_ground`, offline; commit the result. CI rebuilds it in
  `tools/tests/test_proving_ground_pack.py` and fails when the committed pack differs, so a
  stale pack shows up as a failing test. `scripts/regen-proving-ground.sh --check` is the same
  check from the shell.
- **Trying a change quickly:** the proving ground has one of everything within a short drive.
  `godot --path game -- --pack=code430.proving-ground --drive` starts on its start line;
  `scripts/deck-bench.sh --route loop` benchmarks a lap of it on the Deck.
- **Content:** original content only, with generic names (no real brands or trademarks).
  Anything that differs by tone reads `ContentMode` instead of hard-coding a tone.
- **Shared files:** some files are touched by several open changes (listed in
  `docs/open-work.md`). Keep edits there small and rebase often.

## Make a region or write a story pack
Packs live in their own repositories in the
[Code430Packs](https://github.com/Code430Packs) organisation, or in your own account. Start from
[PackTemplate](https://github.com/Code430Packs/PackTemplate) (**Use this template**); its README
covers names, layout, versions and releases.

- **A region** is a city: `Location-<City><Subdivision><Country>`, one pack per district,
  sharing the city's pinned origin and its chunk grid. Build districts with this repository's
  importer (`tools/osm_import`, see the README's "Build a map pack").
- **A story pack** depends on a map and never copies it. Don't publish real people's names or
  where they live: put characters near a park, a shop or a landmark. A personal story with
  friends' homes is for sharing offline (a folder, or a private repository).
- To try a pack in the game, put it in `user://packs` or under `packs/`; to make the game
  build and test with a new release, update `packs.lock.json` and run `scripts/fetch-packs.sh`.

## Opening the PR

- Title in Conventional Commits form with the change id, for example
  `feat(add-unarmed-combat): punches and kicks (1.1-1.2)`.
- In the body say:
  - what changed and why;
  - which tasks are done;
  - the tests you added;
  - the local CI result;
  - benchmark numbers (main against your branch);
  - before and after screenshots.
- CodeRabbit (an AI reviewer) runs on a free plan with a limited number of reviews, so the
  maintainer chooses which PRs it reviews by adding the `review` label (`.coderabbit.yaml`).
  It reviews a labelled PR once; later pushes don't trigger another. It answers comments
  only from maintainers, so ask in the PR if you'd like it to look again after your fixes.
- The maintainer reviews, plays it on the Deck when it needs that, and merges. Once a change
  is fully done and tried, it's archived with `openspec archive <id>`.

## Releases

The game is released in small steps: when 10 game changes have merged since the last tag, or
after 2 weeks with any. `scripts/release-due.sh` says whether one is due, and
[docs/releasing.md](docs/releasing.md) has the version rules and the steps.

## Reporting bugs

Use the in-game reporter (it files a GitHub issue with a screenshot, the place and
diagnostics) or open an issue with the x, z from the HUD. Field notes that aren't changes yet
live in `docs/backlog.md`.
