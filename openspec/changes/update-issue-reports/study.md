# Study: the AI's area on the new list (task 0.3)

Run 2026-12-11 with `python3 -m issue_summary.study` over the 50 reports in `answer-key.md`,
using the summary step's free models (Gemini Flash for 18, Flash-Lite for 32 once Flash's
free quota ran out) with the new area list and a confidence from 0 to 1. Nothing was posted.
Rows: `study.json`.

## Result
| | Right |
|---|---|
| **The AI** | **43 / 50 (86%)** |
| The player's pick | 28 / 50 (56%) |
| Reports with a play log | 21 / 24 (87%) |
| Reports without | 22 / 26 (84%) |

The player's pick is often stale: the form keeps the last report's settings (task 2.1a).

Per area: roads 22/23, police 5/6, vehicles 4/5, controls 4/4, traffic 2/2, visuals 3/5,
combat 1/3, pedestrians 1/1, world 1/1. Nothing in the key is audio, performance or crash yet.

## Calibration (is "0.9 sure" right 9 times in 10?)
| Confidence | Right |
|---|---|
| 0.95–1.00 | 13 / 13 |
| 0.85–0.95 | 22 / 24 (91%) |
| 0.70–0.85 | 8 / 11 (72%) |
| 0.50–0.70 | 0 / 2 |

Close to honest: at 0.85 and above it was right 35 times in 37 (95%); below, 8 in 13.

## Misses
- #174 traffic (0.6), key vehicles: a car drawn as only its wheels
- #220 traffic (0.8), key roads: parked cars off the asphalt
- #247 pedestrians (0.8), key police: officers jumping onto things
- #261 police (0.9), key visuals: the helicopter's searchlight cone misplaced
- #274 police (0.6), key combat: the ambulance catching fire, the helicopter can't be damaged
- #290 world (0.8), key combat: a gang member through a wall in a fight
- #292 world (0.9), key visuals: a yellow mark and a green object look wrong

Mostly borders between areas (who is in the picture against what is wrong), and three were
reports the key itself calls close.

## Proposed rule (for the human to agree)
- The AI's area **always** becomes the `area:` label: it beats the player's pick 86% to 56%.
- Under **0.85** confidence it also adds `area:unsure`, so those few get a look; the issue still
  says what the player filed.
