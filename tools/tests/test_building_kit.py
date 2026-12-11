"""Check the curated source list and the generated mesh and texture contract."""

import json
import struct
from pathlib import Path

import pytest

from building_kit import build_buildings as kit

RAW = kit.REPO / kit.RAW
BUILT = kit.REPO / kit.BUILT


def _read_glb(path: Path) -> tuple[dict, bytes]:
    data = path.read_bytes()
    assert struct.unpack_from("<4sII", data) == (b"glTF", 2, len(data))
    scene_size, tag = struct.unpack_from("<I4s", data, 12)
    assert tag == b"JSON"
    end = 20 + scene_size
    geometry_size, tag = struct.unpack_from("<I4s", data, end)
    assert tag == b"BIN\0"
    geometry = data[end + 8 :]
    assert len(geometry) == geometry_size
    return json.loads(data[20:end]), geometry


def test_recipes_reference_receipted_exports():
    recipes = kit.read_recipes()
    assert {r["role"] for r in recipes.values()} == kit.ROLES
    assert {r["family"] for r in recipes.values()} == kit.FAMILIES
    assert {p.stem for p in RAW.glob("*.gltf")} == set(recipes)
    for name in recipes:
        document = json.loads((RAW / f"{name}.gltf").read_text())
        assert document["buffers"][0]["uri"] == f"{name}.bin"
        assert (RAW / f"{name}.bin").stat().st_size == document["buffers"][0]["byteLength"]


def test_manifest_matches_mesh_bounds_and_indices():
    pieces = json.loads((BUILT / "pieces.json").read_text())
    recipes = kit.read_recipes()
    assert pieces.keys() == recipes.keys()
    assert {p.stem for p in BUILT.glob("*.glb")} == set(pieces)
    for name, piece in pieces.items():
        assert piece["role"] == recipes[name]["role"]
        assert piece["family"] == recipes[name]["family"]
        doc, geometry = _read_glb(BUILT / f"{name}.glb")
        positions, materials, triangle_count = [], set(), 0
        for primitive in doc["meshes"][0]["primitives"]:
            accessor = doc["accessors"][primitive["attributes"]["POSITION"]]
            view = doc["bufferViews"][accessor["bufferView"]]
            offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            stride = view.get("byteStride", 12)
            positions.extend(
                struct.unpack_from("<3f", geometry, offset + stride * i)
                for i in range(accessor["count"])
            )
            triangle_count += doc["accessors"][primitive["indices"]]["count"] // 3
            materials.add(doc["materials"][primitive["material"]]["name"])
        x, y, z = zip(*positions, strict=True)
        assert (min(x), min(y)) == pytest.approx((0, 0), abs=0.01), name
        assert (max(x) - min(x), max(y) - min(y), max(z) - min(z)) == pytest.approx(
            (piece["width_m"], piece["height_m"], piece["depth_m"]), abs=0.01
        ), name
        assert triangle_count == piece["triangles"], name
        assert materials == set(piece["materials"]), name


def test_glbs_reference_only_shipped_1024_px_maps():
    used = set()
    for glb in BUILT.glob("*.glb"):
        document, _ = _read_glb(glb)
        used.update((BUILT / image["uri"]).resolve() for image in document["images"])
    assert used == set((BUILT / "textures").glob("*.png"))
    for path in used:
        assert struct.unpack_from(">II", path.read_bytes(), 16) == (
            kit.TEXTURE_SIZE,
            kit.TEXTURE_SIZE,
        )


def test_rebuild_matches_shipped_kit(tmp_path):
    kit.build(RAW, tmp_path, BUILT / "textures")
    for path in tmp_path.rglob("*"):
        if path.is_file():
            assert path.read_bytes() == (BUILT / path.relative_to(tmp_path)).read_bytes()


def test_original_import_matches_shipped_kit(tmp_path):
    extracted = kit.REPO / ".kit-src"
    if not extracted.is_dir():
        pytest.skip("The maintainer's extracted Standard ZIP is absent")
    pytest.importorskip("PIL")
    source = tmp_path / "source"
    output = tmp_path / "kit"
    kit.copy_sources(extracted, source, kit.read_recipes())
    kit.build(source, output, extracted / "Textures", resize_textures=True)
    for rebuilt, shipped in ((source, RAW), (output, BUILT)):
        for path in rebuilt.rglob("*"):
            if path.is_file():
                assert path.read_bytes() == (shipped / path.relative_to(rebuilt)).read_bytes()
