# Change: Make on-foot combat and movement easier to read

## Open questions for the maintainer

Decided 2026-12-03:
1. **Camera kick:** a tunable value in `PlayerConfig` (angle and recovery time), starting at 2° over 180 ms. The maintainer tunes it on the Deck. The direction indicator stays readable with the kick at zero.
2. **No armour shimmer.** The game has no armour, so dystopia hits use sparks, pale smoke and scorch only. Armour, if added, belongs to a separate equipment change.
3. **Low-health slowdown:** also a `PlayerConfig` value (threshold 30%, speed factor 0.85), so it can be tuned or set to 1.0 to switch it off.

## Why

The testbed receives police and gang damage as a number. It subtracts health, updates the small heart counter and calls the wasted and respawn flow at zero. The surviving player gets no directional cue, victim impact sound, flinch or body mark. Gang muzzle flash and firing audio, clean gang tag counts and police net restraint, and the separate wreck-blast flash, boom and impulse already give some feedback. [Testbed damage handler](../../../game/scenes/play_testbed.gd#L600)

On foot, releasing the stick or reversing direction makes speed change sharply, and light stick pressure requests the same speed as full pressure once outside the deadzone. Sprinting speeds up the walk cycle. Turns and stops lack a planted step, a hard landing looks like continued walking, and the camera inherits the height jump at a curb. The design records the source values and the baseline checks to run before tuning. [Design](design.md)

## What Changes

1. **Being hit.** Show a short flinch or a bigger directional stumble, one bounded camera kick, a high-contrast direction indicator and a separate impact sound on a confirmed hit. Put a short-lived mark on the part of the body that was hit. In lethal play, low health adds an edge vignette, heavier breathing and a slight reduction in walk and sprint speed. Keep the indicator readable at 1280×800 on the Deck's 7-inch display, in daylight and at night, with audio muted or the kick disabled.
2. **Hitting others.** Give officers, gang members and pedestrians a tone-appropriate reaction, impact puff and body mark. An eligible hit can mark a nearby surface behind the target. Officers and gang members already stagger on non-final hits, and pedestrians already show paint and can fall through `CharacterRagdoll`. Build on those paths and let a finishing hit read as a short stagger into the existing knock-down. The shooter gets a reticle mark and short confirmation sound on an accepted person hit. Preserve the existing knock-down and clean tag-out rules, wanted outcomes and backup.
3. **Shared effects.** Add one pooled set of paint splat, blood, sparks, smoke and dust. The Deck preset allows up to 96 active GPU particles and 20 additional draw calls for character-hit feedback. High increases the pool size and mark lifetime limits. Benchmark a repeatable three-star firefight, including saturation and an effects-off comparison on the same build.
4. **Movement.** Use analog speed, separate acceleration and braking curves, a planted turn in place, and a more deliberate turn with lean at speed. Add start, stop, landing and sprint poses, keep contact over walkable slopes and stairs, and smooth camera follow over height changes. Keep the procedural rig. The current `adopt-art-kit` people stage puts kit meshes onto its eleven bones, which the weapon overrides, crowd shader and ragdolls already use.
5. **Co-op and evidence.** Sync the short world-space reactions and visible movement cues through existing player and world sync paths. Register play-log events, add gdUnit4 coverage and take before-and-after Mac screenshots with `--mute`. Each stage ends with a human Deck stop gate in all three tones.
6. **Police net.** Show an opening net from the officer’s muzzle, a body wrap, and a time bar with the Jump prompt. Taps shorten the hold and a brief immunity window prevents repeated nets. Log the hold, release and arrest state.
7. **Grounded pursuit.** Officers and gang members follow the surface under their feet. Officers can jump onto a reachable step while chasing the on-foot player. Both presets use the same staggered physics probes, with no extra rendering work.

## Tone

| Tone | Pose and sound | Body and nearby surface |
|---|---|---|
| Clean | Comic shoulder recoil or two-step stumble and a soft pop. A police net uses a snag pose, a cloth snap and a short escapable restraint. | Bright paint splash and stain for paint hits. Dry dust on shoves and nets, with the net as the restraint cue. No blood, gore, scorch, lethal vignette or heavier injury breathing. |
| Gritty | Sharp directional flinch or weight-shifting stagger and a dull impact thud. | Small blood puff and clothing stain for allowed lethal bullet or blade hits. A nearby surface can take a small splat. Fists and kicks use a dry impact puff. |
| Dystopia | Fast shoulder jolt or braced stagger with a short electrical snap on energy hits. | Energy hits leave sparks, a short pale smoke puff and a small scorch. Dry impacts use dust. |

Select tagged feedback variants through `ContentMode`, using the impact kind and active tone data. A missing or disallowed variant falls back to a dry impact, plain flinch and high-contrast UI. Clean paint remains non-lethal, and a net restrains for its configured duration or until an escape tap breaks it. Low health uses a muted red edge in gritty and a cool amber edge in dystopia.

## Co-op authority

Each peer owns its player body, health, restraint and movement. The host owns shared gang members, pedestrians and the session tone. Police pursuits currently run per peer against that peer's player. Preserve that behavior for this pass. Guests see reactions and body marks on nearby remote players and host-simulated people, plus nearby world impacts. A guest sees and hears their own hit indicator, camera kick, hit confirm and low-health cues on their device. An accepted guest hit on a gang member receives confirmation through the existing host report path. This proposal leaves shared police pursuits, host adjudication of guest-on-pedestrian weapon hits, and player-versus-player damage to separate changes. [Design and current replication limits](design.md#co-op-and-play-log)

## Impact

- Affected specs are `combat` (impact presentation, tone variants, pooling, co-op, and evidence), `player-character` (movement, camera, pose and low health), and `police` (grounded pursuit).
- Implementation would touch `game/scenes/play_testbed.gd`, the HUD and SFX wiring, `game/actors/player/`, `game/actors/character/character_rig.gd`, `game/actors/character/character_ragdoll.gd`, `game/actors/combat/`, the police, faction and pedestrian managers, the pedestrian walk shader if needed for marks, `game/core/content/`, graphics presets, `game/core/net/`, `game/actors/remote_player.gd`, `game/core/playlog/events.json` and focused tests. Feedback data uses the existing tagged-variant format and built-in resources.
- Shared files include `play_testbed.gd` and the rig interfaces used by `adopt-art-kit`, `add-character-features` and `add-two-wheelers`. Coordinate `shooter.gd` and `combat_effects.gd` with `add-vehicle-and-building-damage`, the officer reaction with `add-police-combat`, the faction and world-sync paths with `add-hostile-gang` and `add-coop-multiplayer`, and the collision envelope and route fixtures with `add-foot-navigation`. [Files several changes touch](../../../docs/open-work.md#files-several-changes-touch)
