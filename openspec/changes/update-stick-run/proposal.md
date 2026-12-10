# Change: Run by pushing the stick all the way

**Status: proposed 2026-12-10 (human, after playing on the Deck: "for the controller, we should add a run feature. When the joystick is full tilt just run, no click to hold running.")**

## Why
On foot the player walks unless they hold sprint (L3 on the pad, Shift on the keyboard). Holding a
stick click down while steering with the same stick is awkward on the Deck, and most games run when
the stick is pushed all the way.

## What Changes
- **The left stick near full tilt runs.** Past a configured tilt (`run_stick_tilt`, 0.9 of the
  stick's travel) the character moves at the run speed; below it they walk, as now.
- **Sprint still runs.** L3 and Shift keep working. Keyboard movement keys always read as full
  tilt, so the stick rule reads the stick itself, not the movement vector: keyboard players walk
  unless they hold Shift, as now.
- The controls screen and `docs/controls.md` say the stick runs at full tilt.

## Impact
- Affected specs: player-character (MODIFIED On-Foot Movement).
- Affected code: `game/actors/player/player.gd` (`_move`), `player_config.gd` / `.tres`
  (`run_stick_tilt`), `docs/controls.md`, the controls data label for sprint.
