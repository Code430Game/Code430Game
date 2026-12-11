"""Convert selected Quaternius OBJ/MTL files to single-surface, vertex-coloured GLBs.

Run via uv from the repository root:
    uv run --project tools python -m nature_kit.build_nature
Use --source art/quaternius/ultimate_nature to rebuild from the checked-in originals.
"""

import argparse
import hashlib
import json
import struct
from math import hypot, sqrt
from pathlib import Path
from shutil import copyfile

import mapbox_earcut as earcut
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
RECIPES = Path(__file__).with_name("recipes.json")
SOURCE_DIR = Path("art/quaternius/ultimate_nature")
ASSET_DIR = Path("game/assets/vegetation/kit")
ASSET_RES = "res://assets/vegetation/kit"


def read_palette(path: Path) -> dict[str, tuple[float, ...]]:
    """Read the kit's linear RGB diffuse colours."""
    colours = {}
    for line in path.read_text().splitlines():
        fields = line.split()
        if fields[:1] == ["newmtl"]:
            name = fields[1]
        elif fields[:1] == ["Kd"]:
            colours[name] = tuple(map(float, fields[1:]))
    return colours


def triangulate_face(points: list[tuple[float, ...]]) -> list[int]:
    """Triangulate a face in its dominant plane, preserving its OBJ winding."""
    if len(points) == 3:
        return [0, 1, 2]
    polygon = np.asarray(points, dtype=np.float64)
    normal = np.cross(polygon, np.roll(polygon, -1, axis=0)).sum(axis=0)
    axis = int(np.argmax(np.abs(normal)))
    projected = polygon[:, [(axis + 1) % 3, (axis + 2) % 3]]
    triangles = earcut.triangulate_float64(projected, np.array([len(points)], dtype=np.uint32))
    if normal[axis] < 0:
        triangles = triangles.reshape(-1, 3)[:, ::-1].flatten()
    return triangles.tolist()


def read_obj(path: Path, snow_colour: tuple[float, ...] | None) -> tuple[list, list]:
    """Keep the kit's normals and colours while normalising its height and base."""
    positions = []
    normals = []
    faces = []
    palette = read_palette(path.with_suffix(".mtl"))
    for line in path.read_text().splitlines():
        fields = line.split()
        match fields[:1]:
            case ["v"]:
                positions.append(tuple(map(float, fields[1:])))
            case ["vn"]:
                xyz = tuple(map(float, fields[1:]))
                length = sqrt(sum(v * v for v in xyz))
                normals.append(tuple(v / length for v in xyz))
            case ["usemtl"]:
                material = fields[1]
            case ["f"]:
                # This kit uses positive, absolute OBJ indices and supplies every normal.
                corners = [part.split("/") for part in fields[1:]]
                faces.append((material, [(int(v) - 1, int(n) - 1) for v, _, n in corners]))

    base = min(y for _, y, _ in positions)
    height = max(y for _, y, _ in positions) - base
    x0 = z0 = 0.0
    if "Tree" in path.stem:
        # These vertices are all on the trunk. Low bushes and plants use the kit's origin.
        foot = [(x, z) for x, y, z in positions if y <= base + height * 0.01]
        x0 = sum(x for x, _ in foot) / len(foot)
        z0 = sum(z for _, z in foot) / len(foot)
    positions = [
        ((x - x0) / height, (y - base) / height, (z - z0) / height) for x, y, z in positions
    ]

    vertices = {}
    indices = []
    for material, corners in faces:
        colour = palette[material]
        if snow_colour is not None and material == "Green":
            y = sum(positions[v][1] for v, _ in corners) / len(corners)
            up = sum(normals[n][1] for _, n in corners) / len(corners)
            if y > 0.4 and up > 0.4:
                colour = snow_colour
        face = []
        for vertex, normal in corners:
            key = (positions[vertex], normals[normal], colour)
            face.append(vertices.setdefault(key, len(vertices)))
        indices.extend(face[i] for i in triangulate_face([positions[v] for v, _ in corners]))
    return list(vertices), indices


def write_glb(path: Path, vertices: list, indices: list) -> float:
    """Write an indexed glTF primitive and return its horizontal radius from the base."""
    views = []
    accessors = []
    payload = bytearray()

    def accessor(blob: bytes, count: int, shape: str, component: int, **bounds: list) -> int:
        views.append({"buffer": 0, "byteOffset": len(payload), "byteLength": len(blob)})
        payload.extend(blob)
        payload.extend(bytes(-len(payload) % 4))
        accessors.append(
            {
                "bufferView": len(views) - 1,
                "componentType": component,
                "count": count,
                "type": shape,
                **bounds,
            }
        )
        return len(accessors) - 1

    positions, normals, colours = zip(*vertices, strict=True)
    attributes = {}
    for name, array in (("POSITION", positions), ("NORMAL", normals), ("COLOR_0", colours)):
        blob = b"".join(struct.pack("<3f", *v) for v in array)
        bounds = {}
        if name == "POSITION":
            bounds = {
                "min": [min(axis) for axis in zip(*positions, strict=True)],
                "max": [max(axis) for axis in zip(*positions, strict=True)],
            }
        attributes[name] = accessor(blob, len(array), "VEC3", 5126, **bounds)
    index = accessor(struct.pack(f"<{len(indices)}H", *indices), len(indices), "SCALAR", 5123)
    data = {
        "asset": {"version": "2.0", "generator": "Code 430 nature kit"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": path.stem, "mesh": 0}],
        "meshes": [
            {
                "name": path.stem,
                "primitives": [
                    {"attributes": attributes, "indices": index, "material": 0},
                ],
            }
        ],
        "materials": [{"pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": 0.95}}],
        "buffers": [{"byteLength": len(payload)}],
        "bufferViews": views,
        "accessors": accessors,
    }
    metadata = json.dumps(data, separators=(",", ":")).encode()
    metadata += b" " * (-len(metadata) % 4)
    glb = struct.pack("<4sII", b"glTF", 2, 28 + len(metadata) + len(payload))
    glb += struct.pack("<I4s", len(metadata), b"JSON") + metadata
    glb += struct.pack("<I4s", len(payload), b"BIN\0") + payload
    path.write_bytes(glb)
    return max(hypot(x, z) for x, _, z in positions)


def write_catalog(output: Path, recipes: dict, radii: dict[str, float], green: tuple) -> None:
    """Export the model mapping with static Godot references so it travels in game exports."""
    hedge = ", ".join(f"{value ** (1 / 2.2):.6f}" for value in green)
    lines = [
        "extends RefCounted",
        "## Generated by tools/nature_kit/build_nature.py.",
        "",
        "const ARCHETYPES := {",
    ]
    lines.extend(f'\t"{a}": {json.dumps(models)},' for a, models in recipes["archetypes"].items())
    lines.extend(
        [
            "}",
            f"const YARD_SHRUBS := {json.dumps(recipes['yard_shrubs'])}",
            f"const HEDGE := Color({hedge})",
            "const RADII := {",
        ]
    )
    lines.extend(f'\t"{name}": {radii[name]:.8f},' for name in radii)
    lines.extend(["}", "const SCENES := {"])
    for name in radii:
        lines.extend(
            [
                f'\t"{name}": [',
                f'\t\tpreload("{ASSET_RES}/{name}.glb"),',
                f'\t\tpreload("{ASSET_RES}/{name}_snow.glb"),',
                "\t],",
            ]
        )
    lines.extend(["}", ""])
    (output / "models.gd").write_text("\n".join(lines))


def build(source: Path, original: Path, output: Path) -> dict[str, tuple[int, int]]:
    """Build the runtime assets and record the exact original files used."""
    recipes = json.loads(RECIPES.read_text())
    snow = recipes["snow"]
    names = set(recipes["yard_shrubs"])
    for models in recipes["archetypes"].values():
        names.update(models)
    if names != snow.keys():
        raise ValueError("Every selected model must have exactly one snow recipe")
    if "CC0 1.0 Universal" not in (source / "License.txt").read_text():
        raise ValueError(f"The pack must provide its CC0 1.0 Universal license in {source}")

    # A downloaded pack keeps the files in OBJ/. Our receipt keeps them beside License.txt.
    obj_dir = source / "OBJ" if (source / "OBJ").is_dir() else source
    original.mkdir(parents=True, exist_ok=True)
    output.mkdir(parents=True, exist_ok=True)
    receipt = """# Quaternius — Ultimate Nature Pack (June 2019)

- Author: Quaternius (https://quaternius.com)
- Pack page: https://quaternius.com/packs/ultimatenature.html
- Original download: `Ultimate Nature Pack by Quaternius.zip`
- Archive SHA-256 (supplied by maintainer): `865e4ae735116181923fe6ace410da3cec29e814935dc90fb298e0af3a4ff869`
- Download provided by the Code 430 maintainer on 2026-12-10
- License: CC0 1.0 Universal (public domain dedication)

## Files (sha256)
```
"""
    files = ["License.txt"]
    for name in names | {name for name in snow.values() if name is not None}:
        files.extend((f"{name}.obj", f"{name}.mtl"))
    for file in sorted(files):
        path = (source if file == "License.txt" else obj_dir) / file
        if path.resolve() != (original / file).resolve():
            copyfile(path, original / file)
        receipt += f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {file}\n"
    (original / "SOURCE.md").write_text(
        receipt
        + """```

The OBJ, MTL and license files are unmodified. The converter lives in `tools/nature_kit`.
"""
    )
    (output / "SOURCE.md").write_text("""# Ultimate Nature Pack models by Quaternius

See [the pack receipt](../../../../art/quaternius/ultimate_nature/SOURCE.md) for the CC0 licence
and original files. Rebuild with `uv run --project tools python -m nature_kit.build_nature
--source art/quaternius/ultimate_nature` from the repository root.

BushBerries_2 and Plant_4 have no kit snow twins. The converter colours upward-facing foliage
with the kit's snow colour and keeps their geometry. Autumn variants are left for a later change.
""")
    snow_model, snow_material = recipes["snow_colour"]
    snow_colour = read_palette(obj_dir / f"{snow_model}.mtl")[snow_material]
    hedge_model, hedge_material = recipes["hedge_green"]
    hedge = read_palette(obj_dir / f"{hedge_model}.mtl")[hedge_material]
    radii = {}
    triangles = {}
    for name in sorted(names):
        dry = read_obj(obj_dir / f"{name}.obj", None)
        snow_name = snow[name]
        winter = read_obj(
            obj_dir / f"{snow_name or name}.obj", snow_colour if snow_name is None else None
        )
        radii[name] = max(
            write_glb(output / f"{name}.glb", *dry), write_glb(output / f"{name}_snow.glb", *winter)
        )
        triangles[name] = len(dry[1]) // 3, len(winter[1]) // 3
    write_catalog(output, recipes, radii, hedge)
    return triangles


def main() -> None:
    """Build the kit and print the dry and snowy triangle counts."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT / ".kit-src")
    args = parser.parse_args()
    for name, (dry, snow) in build(args.source, ROOT / SOURCE_DIR, ROOT / ASSET_DIR).items():
        print(f"{name}: {dry} / {snow} triangles (dry / snow)")


if __name__ == "__main__":
    main()
