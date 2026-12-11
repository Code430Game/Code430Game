"""Bakes the recipe's clips into game/assets/people/clips.json.

Usage (from tools/): uv run python -m anim_kit.bake [--check]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

from anim_kit.gltf import Gltf
from anim_kit.retarget import RIG, Retargeter

ROOT = Path(__file__).resolve().parents[2]
RECIPE = Path(__file__).with_name("recipe.json")
OUT = ROOT / "game" / "assets" / "people" / "clips.json"
DECIMALS = 4


def _round(values: np.ndarray) -> list[float]:
    return [round(float(v), DECIMALS) + 0.0 for v in values]  # + 0.0: no "-0.0"


def bake(recipe: dict, root: Path = ROOT) -> dict:
    fps = int(recipe["fps"])
    out = {"schema_version": 0, "fps": fps, "bones": [b for b, _, _ in RIG], "clips": {}}
    for source in recipe["sources"]:
        gltf = Gltf.load(root / source["file"])
        targeter = Retargeter(gltf, recipe["mapping"], recipe.get("turn_deg", 0.0))
        clips = gltf.clips()
        for name, opts in source["clips"].items():
            clip = clips[name]
            frames = max(1, round(clip.length * fps))
            loop = bool(opts.get("loop", False))
            count = frames if loop else frames + 1  # a loop's last frame is its first
            rot = {b: [] for b, _, _ in RIG}
            feet_y = []
            for f in range(count):
                local, feet = targeter.frame(clip, min(f / fps, clip.length))
                for b, keys in rot.items():
                    keys.append(_round(local[b]))
                feet_y.append(round(feet, DECIMALS) + 0.0)
            out["clips"][opts.get("as", name)] = {
                "loop": loop,
                "length_s": round(clip.length, DECIMALS),
                "feet_y": feet_y,
                "rotations": rot,
            }
    return out


def dumps(baked: dict) -> str:
    return json.dumps(baked, separators=(",", ":"), sort_keys=True) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if the committed file differs")
    args = parser.parse_args(argv)
    text = dumps(bake(json.loads(RECIPE.read_text())))
    if args.check:
        if not OUT.exists() or OUT.read_text() != text:
            print(f"{OUT.relative_to(ROOT)} is stale: run python -m anim_kit.bake", file=sys.stderr)
            return 1
        print("clips up to date")
        return 0
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(text)
    print(f"wrote {OUT.relative_to(ROOT)} ({len(text) / 1024:.0f} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
