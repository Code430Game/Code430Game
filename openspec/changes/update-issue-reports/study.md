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

The player's pick is often just the default: the form opens on Roads and junctions every time (task 2.1a).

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

## Every model on all 50 (same day, same key)
| Model | Right | When 0.85+ sure | Cost |
|---|---|---|---|
| Gemini Flash-Lite alone | 43 (86%) | 34 of 36 | free |
| OpenRouter Nemotron 3.5 VL (`:free`) | 43 (86%) | 25 of 27 | free |
| Jev 1.13, with the screenshot | 39 (78%) | 26 of 28 | $0.010 |
| **Jev 1.13, text only** | 40 (80%) | **27 of 27** | $0.005 |

Gemini Flash couldn't run all 50 (its free daily quota); in the first run it got 17 of its 18.
Jev (TypeSafe's decision model on OpenRouter) answers a `choice` question with a probability per
area and writes no text, so it could only ever set the label, not write the card. Its first pass
was cold, with the same descriptions the LLMs got; the screenshot didn't help it. Its
probabilities were the most honest: every answer it gave at 0.85 or above was right, against 2
wrong for each LLM. Rows: `study-lite.json`, `study-or.json`, `study-jev.json`,
`study-jev-text.json`.

## The rule (agreed 2026-12-11)
- The AI's area **always** becomes the `area:` label: it beats the player's pick 86% to 56%.
- Under **0.85** confidence it also adds `area:unsure`, so those few get a look; the issue still
  says what the player filed.

The human: "even the Nemotron is pretty accurate. And more accurate than the players… when we
have more accurate issues we can re-evaluate." So the free models' area sets the label, with
`area:unsure` under 0.85. Jev waits: it would need tuning (tune on one half of a key, score on
the other), and is worth another look once the form starts blank (task 2.1a) and the key has
reports in the areas it lacks (audio, performance, crash).
