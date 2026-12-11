## 1. The library
- [x] 1.1 Copy UAL1 and UAL2 (`Unreal-Godot/UAL*_Standard.glb`, `License.txt`, `README.txt`) into `art/quaternius/universal_animation_library/` with `SOURCE.md` (pack page, download date, sha256); `LICENSE-ASSETS`; `tools/third_party_check.py` passes (done 2026-12-11. The human chose to keep the 15.7 MB of `.glb` files out of this repository's history: they live in the releases of `Code430Packs/Art-Sources`, pinned in `art-sources.lock.json` and fetched by `scripts/fetch-art.sh`, which ci-local runs. `SOURCE.md` and `License.txt` stay committed in the two pack folders.)

## 2. Baking
- [x] 2.1 `tools/anim_kit`: read the `.glb` (skeleton, rest pose, animation channels), retarget the chosen clips onto the 11 bones (design.md), and write `game/assets/people/clips.json`; a recipe lists the clips and any per-bone offsets; pytest tests on a tiny fixture skeleton (done: `anim_kit/` with its own glTF reader on numpy; the library turned 180° with sides crossed; the spine along the back's chord; the lowest foot's height instead of the hips')
- [x] 2.2 A CI check that re-bakes and compares (a pytest test, `test_committed_clips_are_up_to_date`); the size budget holds (277 KB)
- [x] 2.3 Lineup screenshots of each baked clip for the human (`character_lineup --clips=all|A,B --clip-t=0.3`)

## 3. The rig
- [x] 3.1 `CharacterRig` clip layer: play, loop, one-shot, cross-fade, masks (full, lower, upper); the calculated walk as the fallback; gdUnit tests
- [x] 3.2 Crouch idle and crouch walk replace the hand-set crouch legs (collision, camera and cover heights unchanged); tests (the rig plants the lowest foot; the weapon aim is taken out of the spine's lean)
- [ ] 3.3 Hit flinch clips by hit location for the player and actors; ragdolls unchanged; tests
- [ ] 3.4 Paired moves: two rigs play matched one-shots (clip or code-posed) on one clock, placed
      from an anchor (a car door's hinge and side); a lineup screenshot of a stand-in pull-out
      for `add-car-doors-and-pull-outs` 3.1, 3.4 and 4.2 to build on; tests

## 4. Hold styles
- [ ] 4.1 `hold` in `weapons.v0.json` and its schema; today's weapons are `melee` or `one_hand`; tests
- [ ] 4.2 `HeldWeapon` takes idle, aim, fire and reload from the style: pistol clips for `one_hand`; code poses for `two_hand` and `shoulder` (shown in the lineup with a placeholder long gun and tube); `throw` playable; tests
- [ ] 4.3 Officers, gang members and paramedics use the clip layer and their weapon's style

## 5. Check
- [ ] 5.1 `scripts/ci-local.sh`; Deck benchmark in a firefight (`--holdout`) against main
- [ ] 5.2 **Stop: the human crouches behind cover, fights with the pistol and watches hit flinches on the Deck**
