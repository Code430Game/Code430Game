"""Builds game/assets/animals/pug.glb from Quaternius's Pug (Farm Animals Animated, CC0):
the mesh and its 35-bone rig, scaled to a real pug, with every clip the pack has (Idle, Walk,
WalkSlow, Run, Jump, Death). Run by scripts/build-animals.sh in Blender:
    blender -b --factory-startup --disable-autoexec -P build_pug.py -- <repo root>
"""

import math
import sys
from pathlib import Path

import bpy

PUG_HEIGHT_M = 0.32  # a real pug stands about 30 cm at the shoulder; the head adds a little


def main() -> None:
    root = Path(sys.argv[sys.argv.index("--") + 1])
    source = root / "art/quaternius/farm_animals/Pug.blend"
    out = root / "game/assets/animals/pug.glb"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    with bpy.data.libraries.load(str(source), link=False) as (src, dst):
        dst.objects = [n for n in src.objects if n in ("Pug", "Armature")]
        dst.actions = list(src.actions)
    scene = bpy.context.scene
    for o in dst.objects:
        scene.collection.objects.link(o)
    rig = bpy.data.objects["Armature"]
    mesh = bpy.data.objects["Pug"]
    bpy.context.view_layer.update()
    # Scale the whole rig so the standing pug is PUG_HEIGHT_M tall, feet on the ground
    zs = [(mesh.matrix_world @ v.co).z for v in mesh.data.vertices]
    height = max(zs) - min(zs)
    factor = PUG_HEIGHT_M / height
    rig.scale = rig.scale * factor
    bpy.context.view_layer.update()
    zs = [(mesh.matrix_world @ v.co).z for v in mesh.data.vertices]
    rig.location.z -= min(zs)
    rig.rotation_euler.z += math.pi  # it faces -Y; the game's characters face Blender +Y (Godot -Z)
    # Every clip goes out under its own name
    rig.animation_data_create()
    for track in list(rig.animation_data.nla_tracks):
        rig.animation_data.nla_tracks.remove(track)  # the blend's own stash tracks
    for action in bpy.data.actions:
        track = rig.animation_data.nla_tracks.new()
        track.name = action.name
        track.strips.new(action.name, int(action.frame_range[0]), action)
        track.mute = True
    rig.animation_data.action = None
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(out),
        export_format="GLB",
        export_animation_mode="NLA_TRACKS",
        export_yup=True,
        export_apply=False,
    )
    print(
        f"animal_kit: pug.glb, height {PUG_HEIGHT_M} m (x{factor:.3f}), clips {[a.name for a in bpy.data.actions]}"
    )


main()
