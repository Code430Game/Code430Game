# Change: The player's state in every report

**Status: proposed 2026-12-08 (human: "along with the logs we include a set of base statistics. Like stars, police see (icon is the eye), speed (car, foot), in game time, and then also we do x, y, z, can we also include ground height distance? That could help these guesses").**

## Why
A report says where the player was (x, y, z, the nearest road, the time) but not what was
going on. The summary cards (#270) misread "they… captured" as pedestrians, not a police
arrest, and could not tell a report from an underground garage from one on the street above
it: y alone does not say whether that is below the ground. The game knows all of this when the
report form opens.

## What Changes
- **A `state` block in the diagnostics**, captured when the form opens:
  - `wanted_stars` (0 to 5) and `seen` (the eye badge: an officer can see the player);
  - `speed_kph` and `vehicle` (the catalogue id, `helicopter`, or empty on foot);
  - `health`;
  - `above_ground_m`: the player's height above the terrain under them (negative below it:
    an underground garage, an underpass); null when the map has no terrain there;
  - `road_level`: `tunnel`, `bridge` or `street` from the nearest road, or empty;
  - `garage`: the garage the player is in (its id), or empty.
- **The relay** accepts the block (optional, so older builds still file), and the issue's
  diagnostics table gains a State row. It deploys before a build that sends it.
- **The summary card** passes the state to the model, and its game guide explains it.

## Impact
- Affected specs: `issue-reporting` (Report Diagnostics).
- Affected code: `game/core/report/diagnostics.gd`, `game/scenes/play_testbed.gd`;
  `tools/report_relay` (schema, render); `tools/issue_summary`; tests in
  `game/tests/test_report_form.gd` or `test_diagnostics`, `tools/tests/test_report_relay.py`,
  `tools/tests/test_issue_summary.py`.
