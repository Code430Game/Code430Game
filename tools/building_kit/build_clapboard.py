"""Generate the project's periodic painted clapboard material without external assets."""

from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np

from osm_import.png import write_rgb8

SIZE = 1024
BOARDS = 16  # 0.15 m exposure over the 2.4 m texture repeat


def generate(output: Path) -> None:
    """Write the neutral paint, tangent-space normal and packed ORM maps."""
    output.mkdir(parents=True, exist_ok=True)
    base, normal, orm = (bytearray() for _ in range(3))
    period = SIZE - 1  # duplicate the boundary texels in both axes
    for y in range(SIZE):
        row = (y % period) / period * BOARDS
        board, exposure = divmod(row, 1.0)
        seam = math.exp(-exposure * 28.0)
        bevel = math.sin(math.tau * exposure) * 0.05 - seam * 0.55
        normal_z = math.sqrt(1.0 - bevel * bevel)
        normal_pixel = (128, round(127.5 * (1.0 + bevel)), round(127.5 * (1.0 + normal_z)))
        orm_pixel = (round(255 - 54 * seam), 178, 0)
        for x in range(SIZE):
            angle = math.tau * (x % period) / period
            grain = math.sin(angle * 7 + board) + math.sin(angle * 23 - exposure * 3 + board)
            paint = round(221 - 22 * seam + 1.4 * grain + 2 * math.sin(board * 2.4))
            base.extend((paint, paint, paint))
            normal.extend(normal_pixel)
            orm.extend(orm_pixel)
    for suffix, pixels in [("BaseColor", base), ("Normal", normal), ("ORM", orm)]:
        image = np.frombuffer(pixels, dtype=np.uint8).reshape(SIZE, SIZE, 3)
        (output / f"T_HouseClapboard_{suffix}.png").write_bytes(write_rgb8(image))


def main() -> None:
    """Generate the textures in the game assets or in an explicit output directory."""
    default = Path(__file__).resolve().parents[2] / "game/assets/buildings/kit/textures"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=default)
    generate(parser.parse_args().output)


if __name__ == "__main__":
    main()
