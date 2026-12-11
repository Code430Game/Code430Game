"""add-character-animations: the clip baker (tools/anim_kit)."""

import json
import math
import struct

import numpy as np
import pytest

from anim_kit import bake
from anim_kit.gltf import Gltf, matrix_to_quat, quat_to_matrix, sample
from anim_kit.retarget import OUR_DIRECTION, RIG, Retargeter

# A T-pose skeleton facing +Z with its left on +X, like the Universal Animation Library.
JOINTS = [
    ("pelvis", None, (0, 0.9, 0)),
    ("spine_01", "pelvis", (0, 0.1, 0)),
    ("spine_03", "spine_01", (0, 0.3, 0)),
    ("neck_01", "spine_03", (0, 0.2, 0)),
    ("Head", "neck_01", (0, 0.1, 0)),
    ("upperarm_l", "spine_03", (0.2, 0.1, 0)),
    ("lowerarm_l", "upperarm_l", (0.3, 0, 0)),
    ("hand_l", "lowerarm_l", (0.3, 0, 0)),
    ("upperarm_r", "spine_03", (-0.2, 0.1, 0)),
    ("lowerarm_r", "upperarm_r", (-0.3, 0, 0)),
    ("hand_r", "lowerarm_r", (-0.3, 0, 0)),
    ("thigh_l", "pelvis", (0.1, 0, 0)),
    ("calf_l", "thigh_l", (0, -0.45, 0)),
    ("foot_l", "calf_l", (0, -0.4, 0)),
    ("thigh_r", "pelvis", (-0.1, 0, 0)),
    ("calf_r", "thigh_r", (0, -0.45, 0)),
    ("foot_r", "calf_r", (0, -0.4, 0)),
]
RECIPE = json.loads((bake.RECIPE).read_text())
QUARTER_Y = [0.0, math.sin(math.pi / 4), 0.0, math.cos(math.pi / 4)]  # +90 degrees about +Y


def _glb(animations: dict[str, dict[str, list]]) -> bytes:
    """A .glb of JOINTS with `animations`: {clip: {joint: [(t, quat), ...]}} on rotation."""
    names = [j[0] for j in JOINTS]
    nodes = [{"name": n, "translation": list(t)} for n, _, t in JOINTS]
    for i, (_, parent, _) in enumerate(JOINTS):
        if parent:
            nodes[names.index(parent)].setdefault("children", []).append(i)
    buf, views, accessors, anims = bytearray(), [], [], []

    def add(values: list, kind: str) -> int:
        data = struct.pack(
            f"<{len(values) * len(values[0]) if kind == 'VEC4' else len(values)}f",
            *(np.ravel(values)),
        )
        views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(data)})
        buf.extend(data)
        count = len(values)
        accessors.append(
            {"bufferView": len(views) - 1, "componentType": 5126, "count": count, "type": kind}
        )
        return len(accessors) - 1

    for clip, tracks in animations.items():
        samplers, channels = [], []
        for joint, keys in tracks.items():
            times = add([k[0] for k in keys], "SCALAR")
            values = add([k[1] for k in keys], "VEC4")
            samplers.append({"input": times, "output": values})
            channels.append(
                {
                    "sampler": len(samplers) - 1,
                    "target": {"node": names.index(joint), "path": "rotation"},
                }
            )
        anims.append({"name": clip, "samplers": samplers, "channels": channels})
    doc = {
        "asset": {"version": "2.0"},
        "nodes": nodes,
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(buf)}],
        "animations": anims,
    }
    js = json.dumps(doc).encode()
    js += b" " * (-len(js) % 4)
    buf += b"\0" * (-len(buf) % 4)
    body = (
        struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(buf), b"BIN\0") + buf
    )
    return struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body


def _our_world(local: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    world = {}
    for bone, parent, _ in RIG:
        m = quat_to_matrix(local[bone])
        world[bone] = m if not parent else world[parent] @ m
    return world


def _direction(local: dict[str, np.ndarray], bone: str) -> np.ndarray:
    return _our_world(local)[bone] @ np.array(OUR_DIRECTION[bone], dtype=float)


def test_reads_animation_channels() -> None:
    g = Gltf(_glb({"Raise": {"upperarm_r": [(0.0, [0, 0, 0, 1]), (1.0, QUARTER_Y)]}}))
    clip = g.clips()["Raise"]
    assert clip.length == pytest.approx(1.0)
    half = sample(clip.channels[0], 0.5)
    assert np.degrees(2 * math.acos(half[3])) == pytest.approx(45.0, abs=0.01)


def test_a_t_pose_is_copied_by_direction() -> None:
    """The library's rest (a T-pose) comes out as our body in a T-pose: arms straight out to the
    sides (our `_l` on +X), legs and spine straight, nothing raised."""
    g = Gltf(_glb({"T": {"pelvis": [(0.0, [0, 0, 0, 1])]}}))
    local, feet = Retargeter(g, RECIPE["mapping"], 180).frame(g.clips()["T"], 0.0)
    for bone, side in (
        ("upper_arm_l", 1),
        ("forearm_l", 1),
        ("upper_arm_r", -1),
        ("forearm_r", -1),
    ):
        assert _direction(local, bone) == pytest.approx([side, 0, 0], abs=1e-6), bone
    for bone in ("thigh_l", "shin_l", "thigh_r", "shin_r"):
        assert _direction(local, bone) == pytest.approx([0, -1, 0], abs=1e-6), bone
    for bone in ("hips", "spine", "head"):
        assert _direction(local, bone) == pytest.approx([0, 1, 0], abs=1e-6), bone
    assert feet == pytest.approx(0.0)


def test_the_library_gun_arm_is_our_gun_arm_raised_forward() -> None:
    """The library's right arm swung forward (to +Z, its facing) is our `_l` arm (the body's
    right, the gun hand) pointing to -Z, our facing; the forearm follows it."""
    g = Gltf(_glb({"Aim": {"upperarm_r": [(0.0, QUARTER_Y)]}}))
    local, _ = Retargeter(g, RECIPE["mapping"], 180).frame(g.clips()["Aim"], 0.0)
    assert _direction(local, "upper_arm_l") == pytest.approx([0, 0, -1], abs=1e-6)
    assert _direction(local, "forearm_l") == pytest.approx([0, 0, -1], abs=1e-6)
    assert _direction(local, "upper_arm_r") == pytest.approx([-1, 0, 0], abs=1e-6)


def test_a_crouch_bends_the_knees_with_the_feet_planted() -> None:
    """Both thighs forward and knees back with the pelvis lowered to match: the legs bend, and
    the lowest foot stays on the ground (feet 0)."""
    fwd = [math.sin(-math.pi / 4), 0, 0, math.cos(-math.pi / 4)]  # -90 about X: down to +Z
    back = [math.sin(math.pi / 4), 0, 0, math.cos(math.pi / 4)]
    tracks = {"thigh_l": [(0.0, fwd)], "calf_l": [(0.0, back)]}
    tracks |= {"thigh_r": [(0.0, fwd)], "calf_r": [(0.0, back)]}
    g = Gltf(_glb({"Crouch": tracks}))
    clip = g.clips()["Crouch"]
    lowered = np.array([[0, 0.45, 0]])  # the pelvis down by the thigh's length
    clip.channels.append(type(clip.channels[0])(0, "translation", np.array([0.0]), lowered, False))
    local, feet = Retargeter(g, RECIPE["mapping"], 180).frame(clip, 0.0)
    assert _direction(local, "thigh_r") == pytest.approx([0, 0, -1], abs=1e-6)
    assert _direction(local, "shin_r") == pytest.approx([0, -1, 0], abs=1e-6)
    assert feet == pytest.approx(0.0, abs=1e-9)


def test_a_raised_body_lifts_the_feet() -> None:
    """The whole skeleton 0.2 m up (a jump): the feet are 0.2 m up, at our hips' scale."""
    g = Gltf(_glb({"Jump": {"pelvis": [(0.0, [0, 0, 0, 1])]}}))
    clip = g.clips()["Jump"]
    up = np.array([[0, 1.1, 0]])
    clip.channels.append(type(clip.channels[0])(0, "translation", np.array([0.0]), up, False))
    _, feet = Retargeter(g, RECIPE["mapping"], 180).frame(clip, 0.0)
    assert feet == pytest.approx(0.2 * 0.88 / 0.9)


def test_quaternion_round_trip() -> None:
    q = np.array([0.1, -0.4, 0.3, 0.86])
    q /= np.linalg.norm(q)
    assert matrix_to_quat(quat_to_matrix(q)) == pytest.approx(q)


def test_recipe_maps_every_bone() -> None:
    assert set(RECIPE["mapping"]) == {b for b, _, _ in RIG}


def test_committed_clips_are_up_to_date() -> None:
    """The committed clips.json is what the recipe bakes from the committed library files."""
    assert bake.main(["--check"]) == 0


def test_clips_have_whole_frames_and_unit_rotations() -> None:
    data = json.loads(bake.OUT.read_text())
    assert data["bones"] == [b for b, _, _ in RIG]
    for name, clip in data["clips"].items():
        frames = len(clip["feet_y"])
        expected = round(clip["length_s"] * data["fps"]) + (0 if clip["loop"] else 1)
        assert frames == max(1, expected) or frames == expected, name
        for bone, keys in clip["rotations"].items():
            assert len(keys) == frames, (name, bone)
            assert all(abs(np.linalg.norm(k) - 1) < 1e-3 for k in keys), (name, bone)
