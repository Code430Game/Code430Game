# Design: add-character-animations

## Retargeting onto 11 bones
The library uses a 65-joint skeleton resting in a T-pose and facing +Z. Our rig
(`CharacterMesh.BONES`) rests with its arms hanging, faces -Z, and has its `_l` bones on +X, which
is the body's right and the gun hand. The library is first turned 180° about Y, and the sides
cross over: our `_l` bones follow the library's `_r` joints. The mapping is:

| ours | library |
|---|---|
| hips | pelvis |
| spine | spine_01..spine_03 (combined) |
| head | neck_01 and Head (combined) |
| upper_arm_l/r | upperarm_l/r (clavicle folded in) |
| forearm_l/r | lowerarm_l/r |
| thigh_l/r | thigh_l/r |
| shin_l/r | calf_l/r |

For each frame, the tool computes each source bone's world rotation relative to its world rest
rotation (`delta = global * rest_global⁻¹`). It applies that delta after a fixed correction that
turns our bone's rest direction onto the source's (the arms: hanging onto the T-pose), then
converts the result to a local rotation under our parent. Limb directions then match the
library's exactly (tested to 0.0°).

- **The spine** follows the chord from `spine_01` to `neck_01` with `spine_03`'s twist. Our one
  spine bone covers the whole back, and following the top joint alone over-tipped a crouch until
  the hands dragged on the ground.
- **The feet are planted, not the hips copied.** Our shin runs to the sole, while the library has
  a foot under its ankle, so the same knee bend leaves our foot 17 cm higher. The baker records
  how high the library's lowest ankle is above its rest height (0 when planted, more in a jump),
  and the rig sets the hips so its own lowest sole lands there. This works for every body and
  height.

Forward root motion is dropped: the game moves the body, and the clip only animates it. That is
why we use the non-`_RM` files.

The tool is Python with numpy, reading the `.glb` directly (glTF is JSON plus a binary buffer), so
pytest can test it without Blender or Godot. It is checked by re-running it and comparing with the
committed `clips.json`, like the proving-ground pack.

## Clip format
```
{"schema_version": 0, "fps": 30, "bones": [...], "clips": {"Crouch_Idle_Loop": {"loop": true,
  "length_s": 2.9, "feet_y": [...], "rotations": {"thigh_l": [[x, y, z, w], ...], ...}}}}
```
At 30 fps only the chosen clips are baked (21 of them), 277 KB as JSON. If it grows, the same data
can go in a binary file. The game parses it under the loading screen.

## Layers on the rig
`_bone_rotation` today: walk, then stance, then arm override, then leg override, then hit
additive. The clip takes the walk's place as the base layer, with a mask:
- `full`: every bone (a hit flinch while standing, the throw);
- `lower`: hips, thighs and shins (crouch walk under an aimed pistol);
- `upper`: spine, head and arms (pistol idle over the calculated walk).

The lower and upper slots are separate, so the legs can run a crouch clip while the arms run the
hold style's clip. Cross-fades are about 0.15 s, by slerp. The calculated walk remains the base
layer when no lower clip is set, so movement speed and the stride phase still drive the legs. This
keeps feet from sliding until locomotion clips are tuned, and walk and run clips are optional.

## Hold styles
`one_hand` uses the clips. `two_hand` and `shoulder` are code poses on both arms, built from the
existing `HeldWeapon._directional_aim`, with the off hand on the foregrip or launcher tube. The
throw is a full-body one-shot, so a later grenade change only needs to supply its release moment
(a time in the clip).

## Risks
- Retarget artefacts (a twisted forearm, a leaning spine): the lineup screenshots per clip catch
  these before anything ships.
- The weapon aim is built in skeleton space. A clip can lean the spine (a crouch tips the hips
  36°), so the aim takes the spine's turn back out before it is set on the arm.
