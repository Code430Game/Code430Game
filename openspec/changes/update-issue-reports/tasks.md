## 0. Answer key
- [x] 0.1 Label the last 39 in-game reports with the area they really were (from their fixes);
      a table in this change for the human to skim (`answer-key.md`)
- [x] 0.2 The new area list (police; fights and gangs with weapons and pickups; HUD with
      controls and menus) checked against the key: every report has a fitting area
- [x] 0.3 Replay the key through the summary step with free models (`--dry-run`); record how
      often its area matches; the threshold for letting it set labels agreed with the human

## 1. Stage 1: the issue page
- [x] 1.1 Summary schema gains `headline` (short, no full stop); the instructions say plain
      language, no swearing
- [x] 1.2 Word-list check on the headline and every summary field; masked words; tests
- [x] 1.3 Retitle `Report: <headline> · <road> (x, y, z)` only while the title is the
      game-made one; tests
- [x] 1.4 The relay's body order: classifiers, screenshot, a summary placeholder, facts, then
      folded player's words, diagnostics, play log, log tail; it trims the log to leave room for
      the summary under GitHub's 65,536-character limit; tests
- [x] 1.5 The summary step edits the original issue: the summary goes into the body between
      markers (no comment), re-running replaces it, and the edit keeps the report-id marker
      (the relay's duplicate check) and the report data the summary step reads back; tests
- [x] 1.6 New areas in the game, the report schemas and the relay; the AI's area becomes the
      `area:` label, "filed as" kept; `needs-triage` no longer added; `area:unsure` under 0.85
      confidence (the summary schema gains `confidence`); tests
- [x] 1.7 Re-run the summary on the open reports; `scripts/ci-local.sh`; relay deploy
- [x] 1.8 **Stop: the human files a report from the Deck and reads the issue** (2026-12-12: six reports from v0.4.0 on the Deck, #362–#367, each summarised and retitled)

## 2. Stage 2: the form (scheduled)
- [ ] 2.1 Two or three mock-ups (toggles, icon buttons, less text); the human picks one
- [ ] 2.1a No area chosen by default: the form opens on "Roads and junctions" every time (why 27
      of the first 39 reports were filed as roads; the human: "I forget to update these
      sometimes"); the area starts unset and may be left so, since the AI's area is the label
- [ ] 2.2 Build the chosen form; every control on a controller; tests
- [ ] 2.3 Screenshots in each tone; `scripts/ci-local.sh`; Deck build
- [ ] 2.4 **Stop: the human files a report with the new form on the Deck**
