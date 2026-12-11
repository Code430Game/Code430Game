# building_kit

The Downtown City MegaKit recipes select the pieces in `game/assets/buildings/kit/`.
Run this command from the repository root to rebuild the GLBs from the receipted
geometry and shipped textures.

```sh
uv run --no-project python tools/building_kit/build_buildings.py
```

Run this command from the repository root to import the extracted Standard kit
and regenerate the textures.

```sh
uv run --script tools/building_kit/build_buildings.py --source .kit-src
```

The full import uses the Pillow version pinned in the script. It copies only
the selected glTF and BIN pairs and the original license to
`art/quaternius/downtown_city/`, writes their receipt, and uses the PNGs in the
extracted kit to build shared texture files. The GLBs reference these files
relative to the kit directory.

Each recipe gives the role and family. A piece's width, height and depth are
its actual mesh bounds, and the pivot is at the left extent and bottom in the
street plane. `street_z_m` places that plane at the front edge of the flat roofs.
`yaw_180` turns the inner slate corner's roof slope towards +Z.

`KitPieces` exposes the cached meshes and dimensions to Godot. Open
`res://scenes/kit_lineup.tscn` to view the set grouped by family.
