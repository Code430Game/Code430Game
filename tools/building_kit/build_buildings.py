# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow==12.1.1"]
# ///
"""Repack the curated Downtown City exports as single-mesh GLBs with shared textures.

The source already uses metre-scale geometry with +Z out on the street run. Move
the bottom left to X=Y=0, and align the facade's mounting plane to Z=0 so sills,
trim, and steps can still project forward. Retain the source triangles and UVs.
"""

import argparse
import hashlib
import json
import shutil
import struct
from collections.abc import Iterator
from pathlib import Path
from typing import TypedDict

REPO = Path(__file__).resolve().parents[2]
RECIPES = Path(__file__).with_name("recipes.json")
RAW = Path("art/quaternius/downtown_city")
BUILT = Path("game/assets/buildings/kit")
TEXTURE_SIZE = 1024
VEC3 = struct.Struct("<3f")
WINDOW_SUFFIX = "_Opening"
WINDOW_ROLES = {"window", "window_wide"}
PANEL_MATERIALS = {"MI_RedBrick", "MI_RedBrick_Pale", "MI_Trim", "MI_Trim_MetalConcrete"}
WINDOW_REVEAL_MARGIN_M = 0.55
PLANE_EPSILON_M = 0.0001
PALE_TEXTURE = "T_RedBrick_Pale_BaseColor.png"
PALE_SOURCE = "T_RedBrick_BaseColor.png"
# The Standard glTFs omit the source project's material variants and interior shaders.
BASE_COLOR_FACTORS = {
    "MI_Trim_Green": [0.52, 0.86, 0.48, 1.0],
    "MI_Trim_Dark": [0.35, 0.35, 0.35, 1.0],
    "MI_FakeInterior": [0.055, 0.047, 0.040, 1.0],
}

ROLES = {
    "wall",
    "window",
    "window_wide",
    "shop",
    "door_frame",
    "door",
    "corner_outer",
    "corner_inner",
    "column",
    "cornice",
    "cornice_corner",
    "roof_slate",
    "roof_flat",
    "stairs",
    "base_trim",
    "top_trim",
}
FAMILIES = {"brick", "brick_pale", "metal", "trim"}


class Recipe(TypedDict, total=False):
    role: str
    family: str
    street_z_m: float
    yaw_180: bool


def read_recipes() -> dict[str, Recipe]:
    """Read the curated list and validate each asset name, role and family."""
    recipes = json.loads(RECIPES.read_text(encoding="utf-8"))
    for name, recipe in recipes.items():
        if not name or not name.replace("_", "").isalnum():
            raise ValueError(f"Invalid piece name: {name}")
        if recipe["role"] not in ROLES or recipe["family"] not in FAMILIES:
            raise ValueError(f"{name}: unknown role or family")
    return recipes


def copy_sources(extracted: Path, raw: Path, recipes: dict[str, Recipe]) -> None:
    """Copy the selected source models and original license, and record their hashes."""
    exports = extracted / "Exports" / "glTF (Godot)"
    license_file = extracted / "License_Standard.txt"
    if "CC0 1.0 Universal" not in license_file.read_text(encoding="utf-8"):
        raise ValueError(f"{license_file}: expected CC0 1.0 Universal")
    raw.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(license_file, raw / "License.txt")
    files = {"License.txt"}
    for name in recipes:
        gltf = exports / f"{name}.gltf"
        document = json.loads(gltf.read_text(encoding="utf-8"))
        buffer = document["buffers"][0]["uri"]
        if buffer != f"{name}.bin":
            raise ValueError(f"{gltf}: unexpected buffer {buffer}")
        for file in (gltf.name, buffer):
            shutil.copyfile(exports / file, raw / file)
            files.add(file)

    hashes = "\n".join(
        f"{hashlib.sha256((raw / file).read_bytes()).hexdigest()}  {file}" for file in sorted(files)
    )
    (raw / "SOURCE.md").write_text(
        "# Quaternius — Downtown City MegaKit (Standard)\n\n"
        "- Author: Quaternius (https://quaternius.com)\n"
        "- Pack page: https://quaternius.com/packs/downtowncitymegakit.html\n"
        "- itch.io: https://quaternius.itch.io/downtown-city-megakit\n"
        "- Original download: `Downtown City MegaKit[Standard].zip`\n"
        "- ZIP SHA-256: `5b1a945576d54cdbb4ccc9c3d52711e6d530da74c74c586407ecc28b165335da`\n"
        "- License: CC0 1.0 Universal (public domain dedication)\n"
        "- Downloaded: 2026-12-10, by the Code 430 maintainers\n\n"
        "`License.txt` is the verbatim `License_Standard.txt` from the ZIP. The model pairs are "
        "unmodified exports from `Exports/glTF (Godot)`.\n\n"
        "## Files (sha256)\n\n"
        f"```\n{hashes}\n```\n",
        encoding="utf-8",
    )


def vector_offsets(document: dict, accessor: dict) -> range:
    """Locate each packed float VEC3 in an accessor, allowing interleaved buffers."""
    view = document["bufferViews"][accessor["bufferView"]]
    if accessor["type"] != "VEC3" or accessor["componentType"] != 5126 or "sparse" in accessor:
        raise ValueError("Expected a dense float VEC3 accessor")
    start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    stride = view.get("byteStride", VEC3.size)
    return range(start, start + accessor["count"] * stride, stride)


def _bounds(points: Iterator[tuple[float, ...]]) -> tuple[list[float], list[float]]:
    axes = tuple(zip(*points, strict=True))
    return [min(axis) for axis in axes], [max(axis) for axis in axes]


def _transform(
    document: dict, geometry: bytearray, attributes: dict[str, set[int]], recipe: Recipe
) -> tuple[list[float], list[float]]:
    # The inner slate corner is authored facing -Z. Rotate the geometry and normals together.
    sign = -1 if recipe.get("yaw_180") else 1
    accessors = document["accessors"]
    for index in (*attributes["POSITION"], *attributes["NORMAL"]):
        for at in vector_offsets(document, accessors[index]):
            x, y, z = VEC3.unpack_from(geometry, at)
            VEC3.pack_into(geometry, at, sign * x, y, sign * z)

    low, _ = _bounds(
        VEC3.unpack_from(geometry, at)
        for index in attributes["POSITION"]
        for at in vector_offsets(document, accessors[index])
    )
    street_z = recipe.get("street_z_m", 0.0)
    for index in attributes["POSITION"]:
        accessor = accessors[index]
        offsets = vector_offsets(document, accessor)
        for at in offsets:
            x, y, z = VEC3.unpack_from(geometry, at)
            VEC3.pack_into(geometry, at, x - low[0], y - low[1], z - street_z)
        accessor["min"], accessor["max"] = _bounds(VEC3.unpack_from(geometry, at) for at in offsets)
    return (
        [
            min(accessors[index]["min"][axis] for index in attributes["POSITION"])
            for axis in range(3)
        ],
        [
            max(accessors[index]["max"][axis] for index in attributes["POSITION"])
            for axis in range(3)
        ],
    )


def _write_glb(path: Path, document: dict, geometry: bytearray) -> None:
    scene = json.dumps(document, separators=(",", ":"), sort_keys=True).encode()
    scene += b" " * (-len(scene) % 4)
    geometry += b"\0" * (-len(geometry) % 4)
    with path.open("wb") as glb:
        glb.write(struct.pack("<4sII", b"glTF", 2, 28 + len(scene) + len(geometry)))
        glb.write(struct.pack("<I4s", len(scene), b"JSON"))
        glb.write(scene)
        glb.write(struct.pack("<I4s", len(geometry), b"BIN\0"))
        glb.write(geometry)


def _configure_materials(document: dict) -> set[str]:
    images = document["images"]
    textures = document["textures"]
    for material in document["materials"]:
        pbr = material["pbrMetallicRoughness"]
        orm = pbr.get("metallicRoughnessTexture")
        if orm is not None:
            material["occlusionTexture"] = orm.copy()
        name = material["name"]
        if name in BASE_COLOR_FACTORS:
            pbr["baseColorFactor"] = BASE_COLOR_FACTORS[name]
        if name == "MI_RedBrick_Pale":
            # Pale brick shares the source red atlas and UV layout.
            color = pbr["baseColorTexture"]
            texture = textures[color["index"]].copy()
            if images[texture["source"]]["uri"] != PALE_SOURCE:
                raise ValueError(f"{name}: expected {PALE_SOURCE}")
            textures.append({**texture, "source": len(images)})
            images.append({"uri": PALE_TEXTURE, "name": Path(PALE_TEXTURE).stem})
            color["index"] = len(textures) - 1

    used = set()
    for image in images:
        file = image["uri"]
        if Path(file).name != file or not file.endswith(".png"):
            raise ValueError(f"Unexpected texture URI {file}")
        used.add(file)
        image["uri"] = f"textures/{file}"
    return used


def _indices(document: dict, geometry: bytes, primitive: dict) -> tuple[int, ...]:
    accessor = document["accessors"][primitive["indices"]]
    view = document["bufferViews"][accessor["bufferView"]]
    offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    kind = {5123: "H", 5125: "I"}[accessor["componentType"]]
    return struct.unpack_from(f"<{accessor['count']}{kind}", geometry, offset)


def _window_primitives(document: dict, geometry: bytes) -> Iterator[tuple[dict, list[int]]]:
    """Extract glass and relief inside the opening, excluding the panel's flat skin."""
    surfaces = []
    glass = []
    for primitive in document["meshes"][0]["primitives"]:
        name = document["materials"][primitive["material"]]["name"]
        if name in {"MI_InteriorWall", "MI_FakeInterior"}:
            continue
        accessor = document["accessors"][primitive["attributes"]["POSITION"]]
        points = [VEC3.unpack_from(geometry, i) for i in vector_offsets(document, accessor)]
        indices = _indices(document, geometry, primitive)
        if name == "MI_Glass":
            glass.extend(points[i] for i in indices)
        surfaces.append((primitive, name, points, indices))
    low, high = _bounds(iter(glass))
    for primitive, name, points, indices in surfaces:
        if name == "MI_Glass":
            yield primitive, list(indices)
            continue
        keep = []
        for triangle in zip(indices[::3], indices[1::3], indices[2::3], strict=True):
            corners = [points[i] for i in triangle]
            if any(
                not low[axis] - WINDOW_REVEAL_MARGIN_M
                <= v[axis]
                <= high[axis] + WINDOW_REVEAL_MARGIN_M
                for v in corners
                for axis in (0, 1)
            ):
                continue
            if name in PANEL_MATERIALS and all(abs(v[2]) < PLANE_EPSILON_M for v in corners):
                continue
            keep.extend(triangle)
        if keep:
            yield primitive, keep


def _write_window(output: Path, name: str, document: dict, geometry: bytes, entry: dict) -> dict:
    """Repack referenced vertices only, retaining the source panel's mounting dimensions."""
    from copy import deepcopy

    window = deepcopy(document)
    window["accessors"] = []
    window["bufferViews"] = []
    buffer = bytearray()

    def append(data: bytes, accessor: dict, count: int) -> int:
        buffer.extend(b"\0" * (-len(buffer) % 4))
        view = len(window["bufferViews"])
        window["bufferViews"].append(
            {"buffer": 0, "byteOffset": len(buffer), "byteLength": len(data)}
        )
        buffer.extend(data)
        index = len(window["accessors"])
        window["accessors"].append(
            {**accessor, "bufferView": view, "byteOffset": 0, "count": count}
        )
        return index

    primitives = []
    positions = []
    triangles = 0
    materials = set()
    for primitive, indices in _window_primitives(document, geometry):
        used = dict.fromkeys(indices)
        remap = {old: new for new, old in enumerate(used)}
        attributes = {}
        for key, index in primitive["attributes"].items():
            accessor = document["accessors"][index].copy()
            view = document["bufferViews"][accessor["bufferView"]]
            start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            size = {"VEC2": 8, "VEC3": 12}[accessor["type"]]
            if accessor["componentType"] != 5126:
                raise ValueError(f"{name}: expected float window attributes")
            stride = view.get("byteStride", size)
            values = b"".join(
                geometry[start + i * stride : start + i * stride + size] for i in used
            )
            if key == "POSITION":
                points = list(VEC3.iter_unpack(values))
                accessor["min"], accessor["max"] = _bounds(iter(points))
                positions.extend(points)
            attributes[key] = append(values, accessor, len(used))
        indices_at = append(
            struct.pack(f"<{len(indices)}H", *(remap[i] for i in indices)),
            {"componentType": 5123, "type": "SCALAR"},
            len(indices),
        )
        primitives.append({**primitive, "attributes": attributes, "indices": indices_at})
        triangles += len(indices) // 3
        materials.add(document["materials"][primitive["material"]]["name"])
    low, high = _bounds(iter(positions))
    window["meshes"][0]["primitives"] = primitives
    window["buffers"] = [{"byteLength": len(buffer)}]
    path = output / f"{name}{WINDOW_SUFFIX}.glb"
    _write_glb(path, window, buffer)
    return {
        **entry,
        "geometry_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "mount_width_m": entry["width_m"],
        "mount_height_m": entry["height_m"],
        **{
            f"{axis}_m": round(hi - lo, 6)
            for axis, lo, hi in zip(("width", "height", "depth"), low, high, strict=True)
        },
        "triangles": triangles,
        "materials": sorted(materials),
    }


def _build_piece(raw: Path, output: Path, name: str, recipe: Recipe) -> tuple[dict, set[str]]:
    document = json.loads((raw / f"{name}.gltf").read_text(encoding="utf-8"))
    if (
        len(document["nodes"]) != 1
        or document["nodes"][0].keys() != {"name", "mesh"}
        or len(document["meshes"]) != 1
        or len(document["buffers"]) != 1
    ):
        raise ValueError(f"{name}: expected one untransformed mesh and buffer")
    geometry = bytearray((raw / document["buffers"][0].pop("uri")).read_bytes())
    attributes: dict[str, set[int]] = {"POSITION": set(), "NORMAL": set()}
    materials = set()
    triangles = 0
    for primitive in document["meshes"][0]["primitives"]:
        vertex = primitive["attributes"]
        if primitive.get("mode", 4) != 4 or "TANGENT" in vertex:
            raise ValueError(f"{name}: expected indexed triangles without source tangents")
        for key, indices in attributes.items():
            indices.add(vertex[key])
        # These colors are shader masks in the Source edition. A glTF viewer would use them as
        # albedo multipliers. Retain the masks in the receipted source pairs.
        vertex.pop("COLOR_0", None)
        vertex.pop("COLOR_1", None)
        triangles += document["accessors"][primitive["indices"]]["count"] // 3
        materials.add(document["materials"][primitive["material"]]["name"])

    low, high = _transform(document, geometry, attributes, recipe)
    textures = _configure_materials(document)
    _write_glb(output / f"{name}.glb", document, geometry)
    entry = {
        "role": recipe["role"],
        "family": recipe["family"],
        **{
            f"{axis}_m": round(hi - lo, 6)
            for axis, lo, hi in zip(("width", "height", "depth"), low, high, strict=True)
        },
        "triangles": triangles,
        "materials": sorted(materials),
    }
    entries = {name: entry}
    if recipe["role"] in WINDOW_ROLES:
        entries[name + WINDOW_SUFFIX] = _write_window(output, name, document, geometry, entry)
    return entries, textures


def build(raw: Path, output: Path, textures: Path, *, resize_textures: bool = False) -> None:
    """Build the GLBs and manifest, using original maps or the shipped 1024 px maps."""
    output.mkdir(parents=True, exist_ok=True)
    texture_output = output / "textures"
    texture_output.mkdir(exist_ok=True)
    pieces = {}
    used_textures: set[str] = set()
    for name, recipe in sorted(read_recipes().items()):
        entries, used = _build_piece(raw, output, name, recipe)
        pieces.update(entries)
        used_textures.update(used)
    for name in sorted(used_textures):
        source = textures / name
        target = texture_output / name
        if resize_textures:
            _resize_texture(textures / PALE_SOURCE if name == PALE_TEXTURE else source, target)
        elif source.resolve() != target.resolve():
            shutil.copyfile(source, target)
        elif not target.is_file():
            raise FileNotFoundError(target)
    (output / "pieces.json").write_text(json.dumps(pieces, indent=2) + "\n", encoding="utf-8")


def _resize_texture(source: Path, target: Path) -> None:
    from PIL import Image

    with Image.open(source) as image:
        rgb = image.convert("RGB")
        rgb.thumbnail((TEXTURE_SIZE, TEXTURE_SIZE), Image.Resampling.LANCZOS)
        if target.name == PALE_TEXTURE:
            rgb = Image.blend(rgb, Image.new("RGB", rgb.size, (219, 207, 192)), 0.52)
        rgb.save(target, format="PNG", optimize=True)


def main() -> None:
    """Import extracted source files or rebuild the shipped meshes from receipted inputs."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="extracted Standard ZIP directory")
    args = parser.parse_args()
    raw, output = REPO / RAW, REPO / BUILT
    if args.source is not None:
        copy_sources(args.source, raw, read_recipes())
        build(raw, output, args.source / "Textures", resize_textures=True)
    else:
        build(raw, output, output / "textures")


if __name__ == "__main__":
    main()
