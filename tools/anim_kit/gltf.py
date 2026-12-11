"""A small glTF 2.0 (.glb) reader: nodes, world rest transforms, and animation sampling.

Only what the baker needs: float accessors, TRS nodes, LINEAR and STEP samplers. glTF is
Y-up and right-handed, like Godot.
"""

from __future__ import annotations

import json
import struct
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
FLOAT = 5126


@dataclass
class Channel:
    node: int
    path: str  # translation, rotation or scale
    times: np.ndarray
    values: np.ndarray
    step: bool


@dataclass
class Clip:
    name: str
    channels: list[Channel] = field(default_factory=list)

    @property
    def length(self) -> float:
        return max((float(c.times[-1]) for c in self.channels), default=0.0)


class Gltf:
    def __init__(self, data: bytes) -> None:
        if data[:4] != b"glTF":
            raise ValueError("not a binary glTF")
        json_len = struct.unpack("<I", data[12:16])[0]
        self.json = json.loads(data[20 : 20 + json_len])
        rest = 20 + json_len
        self.bin = b""
        if rest + 8 <= len(data):
            bin_len = struct.unpack("<I", data[rest : rest + 4])[0]
            self.bin = data[rest + 8 : rest + 8 + bin_len]
        self.nodes = self.json.get("nodes", [])
        self.parent: dict[int, int] = {}
        for i, node in enumerate(self.nodes):
            for child in node.get("children", []):
                self.parent[child] = i
        self.index = {node.get("name"): i for i, node in enumerate(self.nodes)}

    @classmethod
    def load(cls, path: Path) -> Gltf:
        return cls(Path(path).read_bytes())

    def accessor(self, index: int) -> np.ndarray:
        acc = self.json["accessors"][index]
        if acc["componentType"] != FLOAT:
            raise ValueError(f"accessor {index}: only float data is supported")
        view = self.json["bufferViews"][acc["bufferView"]]
        width = COMPONENTS[acc["type"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        stride = view.get("byteStride", 0) or 4 * width
        count = acc["count"]
        raw = np.frombuffer(
            self.bin, dtype="<f4", count=(count - 1) * stride // 4 + width, offset=start
        )
        rows = np.lib.stride_tricks.as_strided(raw, shape=(count, width), strides=(stride, 4))
        out = np.array(rows, dtype=np.float64)
        return out[:, 0] if width == 1 else out

    def rest_trs(self, i: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        node = self.nodes[i]
        if "matrix" in node:
            raise ValueError(f"node {node.get('name')}: matrix nodes are not supported")
        return (
            np.array(node.get("translation", [0.0, 0.0, 0.0])),
            np.array(node.get("rotation", [0.0, 0.0, 0.0, 1.0])),
            np.array(node.get("scale", [1.0, 1.0, 1.0])),
        )

    def clips(self) -> dict[str, Clip]:
        out = {}
        for anim in self.json.get("animations", []):
            clip = Clip(anim.get("name", ""))
            for ch in anim["channels"]:
                target = ch["target"]
                if "node" not in target:
                    continue
                sampler = anim["samplers"][ch["sampler"]]
                interp = sampler.get("interpolation", "LINEAR")
                if interp == "CUBICSPLINE":
                    raise ValueError(f"{clip.name}: cubic spline samplers are not supported")
                clip.channels.append(
                    Channel(
                        target["node"],
                        target["path"],
                        self.accessor(sampler["input"]),
                        self.accessor(sampler["output"]),
                        interp == "STEP",
                    )
                )
            out[clip.name] = clip
        return out


def quat_to_matrix(q: np.ndarray) -> np.ndarray:
    x, y, z, w = q / np.linalg.norm(q)
    return np.array(
        [
            [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
        ]
    )


def matrix_to_quat(m: np.ndarray) -> np.ndarray:
    """(x, y, z, w) of a pure rotation matrix, w >= 0."""
    t = np.trace(m)
    if t > 0:
        s = np.sqrt(t + 1.0) * 2
        q = [(m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s, 0.25 * s]
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = np.sqrt(1.0 + m[0, 0] - m[1, 1] - m[2, 2]) * 2
        q = [0.25 * s, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s, (m[2, 1] - m[1, 2]) / s]
    elif m[1, 1] > m[2, 2]:
        s = np.sqrt(1.0 + m[1, 1] - m[0, 0] - m[2, 2]) * 2
        q = [(m[0, 1] + m[1, 0]) / s, 0.25 * s, (m[1, 2] + m[2, 1]) / s, (m[0, 2] - m[2, 0]) / s]
    else:
        s = np.sqrt(1.0 + m[2, 2] - m[0, 0] - m[1, 1]) * 2
        q = [(m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, 0.25 * s, (m[1, 0] - m[0, 1]) / s]
    q = np.array(q)
    q /= np.linalg.norm(q)
    return -q if q[3] < 0 else q


def slerp(a: np.ndarray, b: np.ndarray, t: float) -> np.ndarray:
    d = float(np.dot(a, b))
    if d < 0:
        b, d = -b, -d
    if d > 0.9995:
        q = a + (b - a) * t
        return q / np.linalg.norm(q)
    theta = np.arccos(d)
    return (np.sin((1 - t) * theta) * a + np.sin(t * theta) * b) / np.sin(theta)


def sample(channel: Channel, t: float) -> np.ndarray:
    times, values = channel.times, channel.values
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    k = int(np.searchsorted(times, t, side="right")) - 1
    if channel.step:
        return values[k]
    u = (t - times[k]) / (times[k + 1] - times[k])
    if channel.path == "rotation":
        return slerp(values[k], values[k + 1], u)
    return values[k] + (values[k + 1] - values[k]) * u


def world_transforms(
    gltf: Gltf, overrides: dict[tuple[int, str], np.ndarray]
) -> dict[int, np.ndarray]:
    """4x4 world matrix of every node, with animated TRS values in `overrides`."""
    cache: dict[int, np.ndarray] = {}

    def world(i: int) -> np.ndarray:
        if i in cache:
            return cache[i]
        t, r, s = gltf.rest_trs(i)
        t = overrides.get((i, "translation"), t)
        r = overrides.get((i, "rotation"), r)
        s = overrides.get((i, "scale"), s)
        m = np.eye(4)
        m[:3, :3] = quat_to_matrix(np.asarray(r)) @ np.diag(s)
        m[:3, 3] = t
        if i in gltf.parent:
            m = world(gltf.parent[i]) @ m
        cache[i] = m
        return m

    for i in range(len(gltf.nodes)):
        world(i)
    return cache
