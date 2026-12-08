Work one stage at a time. Each implementation stage is a single Codex job with focused gdUnit4 tests and a passing `scripts/ci-local.sh --quiet` before the Deck handoff. Attach before-and-after Mac screenshots at 1280×800 for visual changes, using the rendered testbed, `--mute` and a deterministic hit or pose capture. The maintainer records a result in clean, gritty and dystopia at each Deck stop before the next stage starts. Play-log annotations are for evidence tasks only. Activate the planned annotations when their events are registered.

## 0. Review and record the baseline

- [x] 0.1 Review the open questions in `proposal.md`. Record the maintainer's choices and approval before building.
- [ ] 0.2 Record the source values alongside measured timings for a full-stick walk and sprint, a partial-stick walk, release, reversal, a standing turn, a 20° slope, curb, stairs and landing. Use a fixed route, seed, controller trace and preset. Capture how current police shots or nets and gang shots or paint read in each tone. Save baseline Mac screenshots with `--mute`, the Deck benchmark numbers from the same version, and the traces for replay.
- [ ] 0.3 **Deck stop.** The maintainer tries the baseline hit and route scenes in all three tones and records which hits are missed and where walking, turning or the camera feels abrupt.

The maintainer waived the 0.3 Deck baseline and limited stage 1's baseline to Mac hit captures. The first Mac captures showed oversized particle billboards. Re-run `scripts/capture-incoming-hits.sh` on a windowed Mac to check the revised droplets, sparks, smoke and dust. It writes paired 1280×800 PNGs with muted audio under `build/incoming-hits/`. The headless replay verifies the hit outcomes in all three tones.

## 1. Make incoming hits readable

- [x] 1.1 Carry the hit context from police shots and nets, gang hits and wreck blasts. Route applied damage and non-lethal outcomes once. Add directional light/heavy reactions, body marks, camera kick, direction indicator and impact sound. Preserve current damage, net duration and respawn. Add gdUnit4 cases for four directions, missing direction, rapid and lethal hits, clean net/paint, tone and respawn cleanup, and a shot ray unchanged by the rendered kick.
- [x] 1.2 Implement and test low-health entry, the 0.85 speed factor, recovery, clean-mode isolation and vehicle transitions. Register and test `player_hit` and `player_low_health` in the play log. Exercise the HUD against bright and dark backgrounds, with kick strength at zero and audio muted. Capture Mac screenshots for front/rear hits, clean paint and net, gritty blood and injury state, and dystopia scorch and injury state.
- [ ] 1.3 Deck evidence in clean. Land one gang paint tag and one police net on the player. <!-- playlog: player_hit tone=clean impact=paint, player_hit tone=clean impact=net -->
- [x] 1.4 Deck evidence in gritty. Take a bullet from the front and rear and reach low health. <!-- playlog: player_hit tone=gritty impact=bullet direction=front, player_hit tone=gritty impact=bullet direction=rear, player_low_health tone=gritty entered=true -->
  - 2026-12-07 playlog: 20261205T212204-093-fd9b6e63160d00f1 (player_hit at 02:55.233, player_hit at 02:55.114, player_low_health at 02:58.434)
- [x] 1.5 Deck evidence in dystopia. Take an energy hit and reach low health. <!-- playlog: player_hit tone=dystopia impact=energy, player_low_health tone=dystopia entered=true -->
  - 2026-12-07 playlog: 20261204T152403-284-4fe0a7dc12914095 (player_hit at 01:10.950, player_low_health at 01:16.937)
- [ ] 1.6 **Deck stop.** In each tone, does getting hit read clearly on the 7-inch screen in daylight and darkness, including with audio muted? Check direction while moving and aiming, then check the hit sound and camera comfort with normal settings. Try clean restraint and escaping at low health in the lethal tones.

## 2. Make outgoing hits read and pool the effects

- [x] 2.1 Extend accepted `Shooter.hit()` paths to play directional flinch, stagger into an existing fall, or the clean tag-out or shove. Add per-tone body and nearby surface marks and shooter confirmation. Test officers, gang members and pedestrians, projectile/melee/hitscan, ineligible and repeated hits, a surface behind an actor versus a blocked or open background, and clean absence of blood, gore and scorch. Keep gameplay outcomes and existing wanted, backup and responder timing covered.
- [x] 2.2 Add the five shared pooled effects, data-driven tone selection and safe fallback, eviction priorities and both preset caps. Register and test `person_hit`. Cover warm pool reuse, saturation, tone swaps, actor or chunk removal, and loss of a ragdoll slot in gdUnit4. Capture Mac screenshots with `--mute` for body impact, rear surface mark, stagger before fall or tag-out, and reticle confirmation in all three tones.
- [ ] 2.3 Deck benchmark at 1280×800. Run three 40-second repeats per tone of a seeded on-foot three-star firefight with officers, gang members and pedestrians in range and a burst that saturates the pool. Use an on-foot testbed override for the runner's default `--autodrive`, and compare the same trace with character-hit presentation disabled. Record peak active particles and draw delta, paced frame percentiles and measured render CPU/GPU and physics times against the design budget. Record the regular main/stage comparison from `scripts/deck-bench.sh` separately.
- [ ] 2.4 Deck evidence. Confirm officer, gang member and pedestrian hits in clean. <!-- playlog: person_hit tone=clean target_kind=officer confirmed=true, person_hit tone=clean target_kind=gang confirmed=true, person_hit tone=clean target_kind=pedestrian confirmed=true -->
- [ ] 2.5 Deck evidence. Confirm officer, gang member and pedestrian hits in gritty. <!-- playlog: person_hit tone=gritty target_kind=officer confirmed=true, person_hit tone=gritty target_kind=gang confirmed=true, person_hit tone=gritty target_kind=pedestrian confirmed=true -->
- [ ] 2.6 Deck evidence. Confirm officer, gang member and pedestrian hits in dystopia. <!-- playlog: person_hit tone=dystopia target_kind=officer confirmed=true, person_hit tone=dystopia target_kind=gang confirmed=true, person_hit tone=dystopia target_kind=pedestrian confirmed=true -->
- [ ] 2.7 **Deck stop.** In each tone, can the maintainer tell a hit from a miss, see the correct splash and reaction, and keep the target visible when several effects fire together? Verify the benchmark and check clean tag-outs and lethal knock-downs.
  - Maintainer, 2026-12-04: paint balls and splatters read well on people; aim arms/gun did not follow the aim (fixed in this change).
- [x] 2.8 Aim the local player's weapon arm and head at the reticle target within data-driven limits. Preserve shot and projectile calculations and layer the existing combat poses. Test pitch, yaw, clamping, lowering and firing, and provide a muted capture replay for each tone.
- [x] 2.9 Make the clean police net visible and escapable. Add configured tap and immunity timing, restraint and arrest events, focused tests, and a muted clean capture replay.
  - Maintainer, 2026-12-04: the net works and is fun; 20 nets in ~2 min, 11 escaped in 1–3 taps; officers jumped with the player (#247, fixed in this change).
  - [x] Ground officer and gang pursuits, test an officer jumping a step, and cover the net expiry tap count, final-tick escape and netted arrest at expiry.
  - [x] Verify pursuit and cover during restraint and log officer proximity and cover state at net landing.
  - [x] Reject officer jumps with insufficient headroom or a walkable ramp beneath the approach.
- [x] 2.10 **Deck check.** In clean, check the flight and wrap at 1280×800 with the sound muted. Tap A to break free, let a net expire with officers out of range, then let a nearby officer complete an untapped netted arrest. Verify the matching play log. <!-- playlog: player_netted refreshed=false, net_escaped, net_expired, busted netted=true -->
  - 2026-12-07 playlog: 20261205T212204-093-fd9b6e63160d00f1 (player_netted at 10:58.640, net_escaped at 10:59.210, net_expired at 11:02.538, busted at 24:09.331)
  - Maintainer, 2026-12-04: aim pose reads well on the Deck. Police net read as being hit by a car: invisible, inescapable, certain arrest (fixed in this change).
- [x] 2.11 Add the arrest reach, play-log coverage of completed and escaped arrests, and a muted clean capture replay with front-three-quarter and side views.
  - Maintainer, 2026-12-04: officers looked frozen while netted; the arrest had no visible action. Reach pose added; no arrest bar wanted.
- [x] 2.12 Shorten the standard and netted arrest thresholds and test completion, escape, and the transition when restraint ends.
  - Maintainer, 2026-12-04 (Deck, e048646): officers stood beside a netted player and the net ran out before the 2 s arrest; arrest 1.5 s, 1.0 s while netted.

## 3. Improve on-foot movement and camera

- [ ] 3.1 Add analog speed scaling, tuned acceleration, braking and reversal, and ground following with checked stair ascent and descent. Test measured speeds and stop distance, camera-relative input, walkable and blocked fixtures, jump, net restraint and wading. Replay the baseline trace and record before/after numbers.
- [ ] 3.2 Add procedural step-off, planted pivot, braking, turn lean, sprint and landing blends. Smooth camera follow and spring-arm recovery. Test pose transitions and priorities with aim, kick and hit, camera obstruction and look-behind, both kit and primitive rig builds, and resets on placement and vehicle transitions. Capture matching Mac screenshots with `--mute` for walk, sprint, turn and landing poses.
- [ ] 3.3 Register and test the `on_foot_trial` completion event. Save the Deck trace and compare timing, stair contacts, and the regular Deck benchmark with the baseline.
- [ ] 3.4 Clean route completed. <!-- planned playlog: on_foot_trial tone=clean finished=true -->
- [ ] 3.5 Gritty route completed. <!-- planned playlog: on_foot_trial tone=gritty finished=true -->
- [ ] 3.6 Dystopia route completed. <!-- planned playlog: on_foot_trial tone=dystopia finished=true -->
- [ ] 3.7 **Deck stop.** In each tone, does walking feel better with the stick? Walk slowly, sprint, release and reverse, turn on the spot and at speed, use a slope and stairs in both directions, land from a jump, and aim by a wall. Check that the camera settles, the feet read clearly and an incoming hit is still visible while moving.

## 4. Show the same cues to co-op guests

- [ ] 4.1 Extend `PlayerSync` and `RemotePlayer` for replicated facing, gait and public hit cues. Test that remote health, input, camera, local HUD and injury audio are not driven by playback. Check repeated or stale messages and peer departure.
  - `PlayerSync` carries no aim pitch. Add replicated held-gun aim when the remote pose and aim state are available.
  - `PlayerSync` carries no net restraint. Replicate the public net flight and wrap through the stage 4 presentation path. The target peer owns the timer, taps and HUD.
- [ ] 4.2 Extend the existing world snapshot and gang report paths for nearby accepted NPC reactions, expiring marks, and guest gang-hit confirmation. Test stable identity when relevance changes, authoritative confirmation, duplicate suppression, late join, tone change, and host departure. Capture host and guest Mac screenshots with `--mute`; compare the shared world cues and owner-only HUD in all three tones.
  - Police pursuits and officer poses currently run on the target peer. Include the arrest reach in stage 4 presentation when an officer replica can carry the pose. The target peer owns the countdown and play log.
- [ ] 4.3 **Deck stop.** Use a Deck and a second peer, swap host and guest roles, and repeat in each tone. Each peer judges the readability of their own hits and the guest's walking and reactions at a distance. Check that a guest sees a host-accepted gang or pedestrian impact and gets confirmation on an accepted gang hit. Record the result with the matching log events and final benchmark evidence.
