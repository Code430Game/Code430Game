"""Retargets glTF skeleton clips onto the game's 11-bone rig (see add-character-animations design).

Each of our bones follows one source joint. Per frame the source joint's world rotation relative
to its world rest rotation (the delta) is applied to our bone, after a fixed rest correction that
turns our rest direction onto the source's (our arms hang down, the library's are a T-pose).
Our rig rests with identity rotations, so a bone's local rotation is its parent's world rotation
inverted times its own. Our rig faces -Z with its `_l` bones on the body's right (+X); a library
facing +Z is first turned about Y (`turn_deg`), and the recipe maps sides across.
"""

from __future__ import annotations

import numpy as np

from anim_kit.gltf import Clip, Gltf, matrix_to_quat, sample, world_transforms

# Our rig: name, parent, rest pivot (CharacterMesh.BONES, profile height 1.0).
RIG = [
    ("hips", "", (0.0, 0.88, 0.0)),
    ("spine", "hips", (0.0, 0.92, 0.0)),
    ("head", "spine", (0.0, 1.50, 0.0)),
    ("upper_arm_l", "spine", (0.30, 1.38, 0.0)),
    ("forearm_l", "upper_arm_l", (0.30, 1.02, 0.0)),
    ("upper_arm_r", "spine", (-0.30, 1.38, 0.0)),
    ("forearm_r", "upper_arm_r", (-0.30, 1.02, 0.0)),
    ("thigh_l", "hips", (0.11, 0.88, 0.0)),
    ("shin_l", "thigh_l", (0.11, 0.46, 0.0)),
    ("thigh_r", "hips", (-0.11, 0.88, 0.0)),
    ("shin_r", "thigh_r", (-0.11, 0.46, 0.0)),
]
# Each bone's rest direction (from its pivot toward what it carries).
OUR_DIRECTION = {
    "hips": (0, 1, 0),
    "spine": (0, 1, 0),
    "head": (0, 1, 0),
    "upper_arm_l": (0, -1, 0),
    "forearm_l": (0, -1, 0),
    "upper_arm_r": (0, -1, 0),
    "forearm_r": (0, -1, 0),
    "thigh_l": (0, -1, 0),
    "shin_l": (0, -1, 0),
    "thigh_r": (0, -1, 0),
    "shin_r": (0, -1, 0),
}
HIPS_HEIGHT_M = 0.88
FEET = ("foot_l", "foot_r")  # the library's ankles: how high the lowest foot is


def shortest_arc(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """The rotation matrix turning direction a onto direction b."""
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    v = np.cross(a, b)
    c = float(np.dot(a, b))
    if c < -0.999999:  # opposite: turn about any perpendicular axis
        axis = np.cross(a, [1, 0, 0])
        if np.linalg.norm(axis) < 1e-6:
            axis = np.cross(a, [0, 0, 1])
        axis /= np.linalg.norm(axis)
        return 2 * np.outer(axis, axis) - np.eye(3)
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def _rotation(m: np.ndarray) -> np.ndarray:
    r = m[:3, :3]
    return r / np.linalg.norm(r, axis=0)  # drop scale (the library's root is scaled)


class Retargeter:
    def __init__(self, gltf: Gltf, mapping: dict[str, dict], turn_deg: float = 0.0) -> None:
        """`mapping`: our bone -> {"joint": the source joint it turns with, "toward": the joint
        its direction points to, "from": where that direction starts (default the joint)}. With
        `from`, the bone points along the chord (a whole spine) while its twist follows `joint`."""
        self.gltf = gltf
        a = np.radians(turn_deg)
        self.turn = np.eye(4)
        self.turn[[0, 0, 2, 2], [0, 2, 0, 2]] = [np.cos(a), np.sin(a), -np.sin(a), np.cos(a)]
        self.joint = {bone: gltf.index[m["joint"]] for bone, m in mapping.items()}
        rest = self._world({})
        self.rest_rot = {b: _rotation(rest[j]) for b, j in self.joint.items()}
        self.fix = {}
        self.chord: dict[str, tuple[int, int]] = {}
        for bone, m in mapping.items():
            ours = np.array(OUR_DIRECTION[bone], dtype=float)
            src = ours
            if "toward" in m:
                start = gltf.index[m.get("from", m["joint"])]
                end = gltf.index[m["toward"]]
                src = rest[end][:3, 3] - rest[start][:3, 3]
                if "from" in m:
                    self.chord[bone] = (start, end)
            self.fix[bone] = shortest_arc(ours, src)
        self.hips_rest_y = float(rest[self.joint["hips"]][1, 3])
        self.feet = [gltf.index[f] for f in FEET if f in gltf.index]
        self.feet_rest_y = min(float(rest[f][1, 3]) for f in self.feet)

    def _world(self, overrides: dict[tuple[int, str], np.ndarray]) -> dict[int, np.ndarray]:
        return {i: self.turn @ m for i, m in world_transforms(self.gltf, overrides).items()}

    def frame(self, clip: Clip, t: float) -> tuple[dict[str, np.ndarray], float]:
        """Our bones' local rotations (x, y, z, w) at time t, and how far the lowest foot is
        above where it stands at rest (0 planted, more in a jump), at our hips' height. The game
        sets the hips so our own lowest foot lands there, whatever our legs' proportions."""
        overrides = {(c.node, c.path): sample(c, t) for c in clip.channels}
        world = self._world(overrides)
        ours: dict[str, np.ndarray] = {}
        for bone, _, _ in RIG:
            delta = _rotation(world[self.joint[bone]]) @ self.rest_rot[bone].T
            ours[bone] = delta @ self.fix[bone]
            if bone in self.chord:  # point along the chord, keeping the joint's twist
                start, end = self.chord[bone]
                want = world[end][:3, 3] - world[start][:3, 3]
                have = ours[bone] @ np.array(OUR_DIRECTION[bone], dtype=float)
                ours[bone] = shortest_arc(have, want) @ ours[bone]
        local = {}
        for bone, parent, _ in RIG:
            m = ours[bone] if not parent else ours[parent].T @ ours[bone]
            local[bone] = matrix_to_quat(m)
        feet = min(float(world[f][1, 3]) for f in self.feet) - self.feet_rest_y
        return local, feet * HIPS_HEIGHT_M / self.hips_rest_y
