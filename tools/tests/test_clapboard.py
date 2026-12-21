"""The generated boards tile in both axes and match the checked-in material."""

from pathlib import Path

import numpy as np

from building_kit.build_buildings import BUILT, REPO
from building_kit.build_clapboard import SIZE, generate
from osm_import.png import read_rgb8


def test_clapboard_is_deterministic_and_tileable(tmp_path: Path) -> None:
    first, second = tmp_path / "first", tmp_path / "second"
    generate(first)
    generate(second)
    assert len(list(first.iterdir())) == 3
    for image in first.iterdir():
        pixels = image.read_bytes()
        assert pixels == (second / image.name).read_bytes()
        rgb = read_rgb8(pixels)
        shipped = read_rgb8((REPO / BUILT / "textures" / image.name).read_bytes())
        np.testing.assert_array_equal(rgb, shipped)
        assert rgb.shape == (SIZE, SIZE, 3)
        np.testing.assert_array_equal(rgb[0], rgb[-1])
        np.testing.assert_array_equal(rgb[:, 0], rgb[:, -1])
        assert np.any(rgb[SIZE // 32] != rgb[0])
