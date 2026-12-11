# Change: Character animations from a CC0 library, and hold styles for weapons

**Status: proposed 2026-12-11.** On the Deck the human found that crouching only sank the body into
the ground (fixed in `fix/crouch-legs`) and said "the ducking will need a crouched model at some
point. Maybe we look at the animations?". The human then downloaded Quaternius's Universal Animation
Library 1 and 2 (both CC0 in their `License.txt`). The human wants grenades ("a throw could be
fun"), assault rifles and bazookas next, and chose hold styles over a pose per weapon ("Hold styles
works well").

## Why
Every person is posed in code on an 11-bone rig: a calculated walk, aim and swing poses for the
weapon arm, a kick, a bent-leg crouch. This works, but it looks stiff, and every new weapon or
move needs its pose written by hand. The library has 86 hand-made clips on a standard 65-joint
skeleton. They include crouch idle and crouch walk, pistol idle, aim, shoot and reload, hit
reactions, an overhand throw, and driving and sitting. Our 11 bones map onto that skeleton
directly.

## What Changes
- **The library, with receipts.** UAL1 and UAL2 are kept in the releases of
  `Code430Packs/Art-Sources` (added 2026-12-11, human: "we could put them in a separate repo and
  reference it"), pinned by sha256 in `art-sources.lock.json` and fetched into
  `art/quaternius/universal_animation_library*/` by `scripts/fetch-art.sh`. `License.txt` and
  `SOURCE.md` with sha256 receipts stay committed there, and `tools/third_party_check.py` covers
  them.
- **Clips baked onto our rig.** `tools/anim_kit` reads the `.glb` files and retargets the chosen
  clips onto the 11 bones, writing `game/assets/people/clips.json`: per clip, its length, whether
  it loops, and per-bone rotation keys plus the hips' height. It runs offline, and its output is
  committed and checked like the vehicle and people kits. No glTF import at run time.
- **A clip layer on `CharacterRig`.** The rig plays a clip and cross-fades between clips, on the
  whole body or the lower or upper body only. The layers keep today's order: clip (or the
  calculated walk where no clip is playing), then stance, then the weapon arms, then leg moves,
  then hit offsets. The calculated walk stays as the fallback, and the crowd keeps its GPU walk.
- **Hold styles.** Each weapon in `weapons.v0.json` names how it is held: `one_hand` (pistols,
  blasters and the paintball marker), `two_hand` (rifles), `shoulder` (launchers), `throw`
  (grenades) or `melee`. The upper body takes its idle, aim and fire poses from the style:
  - `one_hand` uses the library's `Pistol_*` clips (idle, aim up, neutral and down, shoot,
    reload);
  - `two_hand` and `shoulder` are poses set in code on both arms, since the library has no rifle
    or launcher clips;
  - `throw` uses UAL2's `OverhandThrow`;
  - `melee` keeps today's swing.

  Today's weapons get a style, so they look the same or better. Grenades, rifles and bazookas
  come later in their own changes and only pick a style.
- **Crouch from clips.** `Crouch_Idle_Loop` standing still and `Crouch_Fwd_Loop` moving replace
  the hand-set crouch legs, with the same collision, camera and cover heights.
- **Hit reactions from clips.** `Hit_Chest` and `Hit_Head` play as a short flinch, chosen by the
  hit location, for the player, officers, gang members and paramedics. Knockdowns and deaths stay
  ragdolls.
- **Paired moves.** Two people play matched one-shots in step, placed at an anchor such as a
  car door. Officers pulling the player out, the player pulling drivers out and passengers
  being put out (`add-car-doors-and-pull-outs` 3.1, 3.4 and 4.2) build on this. The library
  has no pull-out clips, so those moves stay code-posed or mix clips (`Sitting_Exit`,
  `Push_Loop`) with code poses.
- **The same for actors.** Officers, gang members and paramedics use the clip layer and their
  weapon's hold style.

## Not in this change
- The crowd: pedestrians keep the GPU walk shader. Clips for the crowd would mean baking them into
  the shader, which is a later change.
- New weapons (grenades, assault rifle, bazooka). Each is its own change and picks a hold style.
- Driving, sitting and getting in or out with clips (`Driving_Loop`, `Sitting_*`). These are a
  follow-up for `add-car-doors-and-pull-outs`.
- Fingers and feet: the library's extra bones are dropped.
- Animals (the human has the Ultimate Animated Animal Pack in mind for later).

## Impact
- Affected specs: character-animation (new: Baked Clips, Clip Layer, Hold Styles, Crouch Clips,
  Paired Moves, Hit Reactions), combat (ADDED Weapons Name A Hold Style).
- Affected code: `game/actors/character/character_rig.gd` (the clip layer), `held_weapon.gd`
  (poses by hold style), `player.gd` (the crouch and the hit flinch), `police_manager.gd`,
  `faction_manager.gd` and `ambulance_manager.gd` (actors' clips), `weapons.v0.json` and its
  schema, a new `tools/anim_kit/` with pytest tests, `game/assets/people/clips.json`,
  `art/quaternius/universal_animation_library/`, `LICENSE-ASSETS`.
- Size: the two `.glb` files are 7.6 MB and 8.1 MB in `art/`. The baked clips should be well under
  1 MB, and the art budget check covers them.
- Performance: sampling 11 bones per animated actor per frame is a few array reads. Benchmark it
  on the Deck in a firefight (`--holdout`) against main.
