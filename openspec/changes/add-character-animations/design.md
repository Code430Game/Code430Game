# Design: add-character-animations

## Retargeting onto 11 bones
The library uses a 65-joint skeleton in an A-pose. Our rig (`CharacterMesh.BONES`) rests in a
T-pose with different bone axes. The mapping is:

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
rotation (`delta = global * rest_global⁻¹`), multiplies the chain for a combined bone (the three
spine joints), and applies that delta to our bone's world rest. It then converts the result back
to a local rotation under our parent. This is the usual rest-pose-independent retarget, and it
keeps poses facing the same way in the world whatever the bones' axes are.

The hips' height track is scaled by our leg length over the library's, so feet land on the ground
at our proportions. Forward root motion is dropped: the game moves the body, and the clip only
animates it. That is why we use the non-`_RM` files.

The tool is Python with numpy, reading the `.glb` directly (glTF is JSON plus a binary buffer), so
pytest can test it without Blender or Godot. It is checked by re-running it and comparing with the
committed `clips.json`, like the proving-ground pack.

## Clip format
```
{"schema_version": 0, "fps": 30, "clips": {"Crouch_Idle_Loop": {"loop": true, "length_s": 2.0,
  "hips_y": [...], "bones": {"thigh_l": [[x, y, z, w], ...], ...}}}}
```
At 30 fps only the chosen clips are baked (about 20). That is about 20 clips × 60 frames ×
11 bones × 4 floats, around 0.5 MB as JSON. If it grows, the same data can go in a binary file.

## Layers on the rig
`_bone_rotation` today: walk, then stance, then arm override, then leg override, then hit
additive. The clip takes the walk's place as the base layer, with a mask:
- `full`: every bone (a hit flinch while standing, the throw);
- `lower`: hips, thighs and shins (crouch walk under an aimed pistol);
- `upper`: spine, head and arms (pistol idle over the calculated walk).

The base and upper slots are separate, so the legs can run a crouch clip while the arms run the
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
- The A-pose and T-pose difference at the shoulders: the folded clavicle may lift the arms. Tune
  this with a per-bone offset in the tool's recipe if needed.
