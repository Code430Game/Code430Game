# Change: Cleaner issue reports (AI title and summary up top, a simpler form)

**Status: proposed 2026-12-09.** The human, reviewing the in-game reports: keep "Report:" at
the start of every title so they still filter together, then the AI's headline and the place;
put the classifiers and the screenshot at the top of the issue, then the AI's summary, with the
player's own words and the play log folded away, since the AI writes a clearer report than can
be typed on the Deck and a player's swearing should not be what the issue shows; make sure the
summary has no bad language; and, as a scheduled second stage, clean up the form itself:
toggles instead of drop-downs, more icons and less text, after some design work.

## Why
- **Titles say nothing.** Every report is titled like
  `Report: Roads and junctions · Annoying · parking (x -154, z -1370) · Police`. The AI's
  one-line summary ("Police officers can walk and shoot through the hospital's walls") is what
  the developer needs to see in the issue list.
- **The issue page leads with the wrong things.** It opens with the player's raw text and a
  table of machine details; the screenshot and the AI's clearer summary come later or in a
  comment.
- **The areas are wrong and the AI's corrections go nowhere.** Of the last 39 reports, 28 were
  filed as "Roads and junctions" (police, gang, pickup and ambulance reports among them). The
  AI suggested a different area on 13, but 7 of those were "Other", because the list has no
  place for police, fights, gangs, pickups or the HUD; and a suggestion is only a line in a
  comment, never a label. `needs-triage` is on all of them, closed ones included, so it means
  nothing.
- **The form is a wall of drop-downs and words**, slow on a controller.

## What Changes
### Stage 1: the issue page
- **Title:** `Report: <AI headline> · <road> (x, y, z)`. The relay still files the
  game-made title; the summary step renames the issue once it has a headline, and only while
  the title is still the game-made one, so a title a person edited is never overwritten. With
  no AI headline (no model reachable, a possible prompt injection) the game-made title stays.
- **Issue body, top to bottom:** one line of classifiers (area, severity, tags; icons where
  GitHub shows them), the screenshot, the AI summary (what is wrong, what happened, to
  reproduce, unclear), one line of facts (where, build, tone), then folded sections closed by
  default: the player's words, the diagnostics, the play log, the log tail. The summary moves
  from a comment into the body, between markers, written by the summary step; the player's
  words stay unedited, only folded.
- **No bad language in anything the AI writes:** the model is told to write plainly without
  swearing, and our code checks every summary field and the headline against a word list and
  masks what slips through. The player's words are not changed, only folded away.
- **Areas that match the game,** and the AI sets the label: police, fights and gangs (with
  weapons and pickups), and the HUD (with controls and menus) join the list. The AI's area
  becomes the `area:` label; the player's pick is kept in the summary as "filed as".
  `needs-triage` is dropped: an issue being open is the triage state.
- **An answer key first:** the last 39 reports get the area they really were (most are fixed,
  so the fix says which), the human skims the list, and the AI's area pick is measured against
  it, with free models only, before it is allowed to set labels.

### Stage 2: the form (scheduled after stage 1, design first)
- Drop-downs become toggles and icon buttons: severity as three icons, tags as icon toggles,
  the screenshot and reporter id as switches; the area picker becomes optional or goes, since
  the AI sets the area.
- More icons, less text: one short line of help at most; the fields that will be sent stay
  viewable but folded.
- Design work first: two or three mock-ups for the human to choose from before it is built.

## Impact
- Affected specs: issue-reporting (form, relay labels and title, new: summary on the issue).
- Affected code: `tools/issue_summary/` (headline, profanity check, body edit, area label,
  retitle), `tools/report_relay/src/report_relay/render.py` (body order and folding, labels),
  the report schemas and `game/ui/report/` (new areas; stage 2 the form),
  `docs/report-format/`.
- The relay redeploys on merge; the summary workflow runs on new reports and by hand for old
  ones.
