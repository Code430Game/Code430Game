"""The shipped OBJ/MTL receipt is enough to reproduce every plant GLB."""

import json
import struct
from pathlib import Path

import pytest

from nature_kit.build_nature import ASSET_DIR, RECIPES, ROOT, SOURCE_DIR, build, triangulate_face


def _positions(path: Path) -> list[tuple[float, float, float]]:
    glb = path.read_bytes()
    size = struct.unpack_from("<I", glb, 12)[0]
    data = json.loads(glb[20 : 20 + size])
    primitive = data["meshes"][0]["primitives"][0]
    assert primitive["indices"] >= 0
    assert "COLOR_0" in primitive["attributes"]
    positions = data["accessors"][primitive["attributes"]["POSITION"]]
    view = data["bufferViews"][positions["bufferView"]]
    start = 28 + size + view["byteOffset"]
    return list(struct.iter_unpack("<3f", glb[start : start + view["byteLength"]]))


def test_nature_kit_rebuilds_the_shipped_models(tmp_path: Path) -> None:
    source = ROOT / SOURCE_DIR
    copied = tmp_path / "original"
    output = tmp_path / "output"
    counts = build(source, copied, output)
    recipes = json.loads(RECIPES.read_text())
    selected = set(recipes["yard_shrubs"])
    selected.update({name for models in recipes["archetypes"].values() for name in models})
    assert counts.keys() == selected
    assert {path.stem for path in output.glob("*.glb")} == selected | {
        f"{name}_snow" for name in selected
    }
    for path in output.glob("*.glb"):
        heights = [y for _, y, _ in _positions(path)]
        assert min(heights) == pytest.approx(0.0, abs=0.01)
        assert max(heights) == pytest.approx(1.0, abs=0.01)

    for folder, shipped in ((copied, source), (output, ROOT / ASSET_DIR)):
        for path in folder.iterdir():
            assert path.read_bytes() == (shipped / path.name).read_bytes()
    first = {path: path.read_bytes() for path in output.iterdir()}
    assert build(copied, copied, output) == counts
    assert first == {path: path.read_bytes() for path in output.iterdir()}


def test_concave_faces_keep_their_area_and_winding() -> None:
    points = [(0.0, 0.0, 0.0), (2.0, 0.0, 0.0), (2.0, 2.0, 0.0), (1.0, 0.5, 0.0), (0.0, 2.0, 0.0)]
    for polygon, winding in ((points, 1), (points[::-1], -1)):
        indices = triangulate_face(polygon)
        areas = []
        for i, j, k in zip(indices[::3], indices[1::3], indices[2::3], strict=True):
            a, b, c = polygon[i], polygon[j], polygon[k]
            area = ((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) / 2
            areas.append(area)
        assert all(area * winding > 0 for area in areas)
        assert sum(areas) == pytest.approx(2.5 * winding)
