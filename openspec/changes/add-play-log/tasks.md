## 1. The log
- [x] 1.1 `PlayLog` autoload: session header, `event(kind, fields)`, the minute sample (position, frame times), JSON Lines under `user://playlog/`, last 30 kept, flushed on quit and every 10 s; `events.json` with each kind's fields; tests (header, an unknown kind refused, rotation, a crash leaves a readable file)
  - 2026-12-02 Four writer tests passed for metadata, schema validation, timed and quit flushes, rotation, and co-op roles. A headless game killed after a scheduled flush left a readable log.
- [x] 1.2 Events in the game: ambulance dispatched and arrived, busted, wasted, wanted level, police helicopter spawned, sight lost and chase lost, gang spawned and fight started, weather changed, vehicle entered, garage entered, radio station, legend place picked, pack toggled, the night headlight count; co-op: world events from the host only; tests per event on the existing scenes
  - 2026-12-02 The existing proving-ground testbed emitted every registered kind in the integration test, including garage entry, the Testing tab, Go to, and nighttime headlights.

## 2. Checks
- [x] 2.1 `tools/playlog`: read logs, `check` against `<!-- playlog: ... -->` notes in the active changes' `tasks.md` (an event kind, or kind with field conditions, or all of a list), print seen or not seen with the evidence, `--tick` to tick and note; tests on fixture logs and a fixture tasks file
  - 2026-12-02 Ruff and the fixture checks passed for event matches, field comparisons, same-session requirements, crash tails and dated task updates.
- [x] 2.2 `scripts/deck-playlog.sh [host]`: copy the Deck's logs into `build/playlog/`, then run the check
  - 2026-12-02 Shell syntax, dry-run host resolution, and simulated SSH transfer, failure and evidence checks passed locally.
- [x] 2.3 Playlog notes on today's open Deck tasks; split each feel question from its factual half; `CONTRIBUTING.md` and `docs/open-work.md` say how a Deck check is confirmed now
  - 2026-12-02 The repo annotation test passed. Ten factual checks now have event conditions, with separate tasks for appearance, feel and routes the log cannot confirm.
- [ ] 2.4 Deck: package, deploy, benchmark against main (unchanged within noise)
- [ ] 2.5 **Stop: the human plays a session on the Deck without notes, and the check reports what happened**

## 3. Testers (stage 2)
- [x] 3.1 Setting "Share play logs with bug reports" (off by default); the report form says when the log goes with it; the relay accepts and attaches it (size cap); reporter id rule unchanged; tests on the payload with the setting off and on
- [x] 3.3 Drop the setting: every report attaches the log; the send button says so; the old settings key is removed on save; tests
  - 2026-12-07 The setting sat in the pause menu's Settings tab, away from the report form, and none of the 40 in-game reports carried a log. Report form, settings and pause menu suites passed (45 cases).
- [ ] 3.2 **Stop: the human sends a report with the log attached and reads it on the issue**
