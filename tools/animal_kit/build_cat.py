"""Builds game/assets/animals/cat.glb from J-Toastie's "Cat" (Poly Pizza, CC-BY 3.0; credited in
LICENSE-ASSETS): the mesh and its 22-bone rig scaled to a real cat, the inner ears and nose
recoloured from purple to pink, its own Idle, and clips made here by keyframing the rig: Walk,
Run, Pounce, Flinch, Leap and Sit. Coat textures go to game/assets/animals/cat_coats/ (the body
and belly greys of the original swapped for other coats; the game picks one per cat).
    blender -b --factory-startup --disable-autoexec -P build_cat.py -- <repo root>

Poses are rotations about each bone's rest head in the rig's rest space, given about world axes
(the cat faces +X, its left is -Y, up is +Z), plus a body offset shared by the root-level bones.
A bone's basis is then L^-1 @ delta @ L, which needs no parent pose, so every key is exact.
"""

import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

BODY_LENGTH_M = 0.46  # nose to rump, without the tail
FPS = 30
EAR_PINK = (0.86, 0.6, 0.6)
NOSE_PINK = (0.72, 0.45, 0.47)
COATS = {  # name: (body, belly)
    "grey": ((0.37, 0.37, 0.37), (0.63, 0.63, 0.63)),
    "black": ((0.07, 0.07, 0.08), (0.22, 0.22, 0.23)),
    "ginger": ((0.78, 0.42, 0.16), (0.95, 0.82, 0.62)),
    "white": ((0.86, 0.86, 0.84), (0.97, 0.97, 0.95)),
    "brown": ((0.36, 0.26, 0.18), (0.66, 0.56, 0.44)),
}
TEX_SIZE = (480, 270)  # flat colour blocks: a quarter of the original is plenty

FRONT = ("L_Leg_Upper", "R_Leg_Upper")
BACK = ("L_BLeg_Upper", "R_BLeg_Upper")
BODY = ("root", "chest", "butt", "belly")
TAIL = ("tail1", "tail2", "tail3", "tail4")


class Rig:
    def __init__(self, obj: bpy.types.Object) -> None:
        self.obj = obj
        inv = obj.matrix_world.to_3x3().inverted()
        self.fwd = (inv @ Vector((1, 0, 0))).normalized()
        self.lat = (inv @ Vector((0, 1, 0))).normalized()  # toward the cat's right
        self.up = (inv @ Vector((0, 0, 1))).normalized()
        self.world_to_rig = obj.matrix_world.inverted()
        self.unit = (inv @ Vector((0, 0, 1))).length  # rig units per world unit

    def delta(self, bone: bpy.types.Bone, turns: list, offset: Vector) -> Matrix:
        head = bone.head_local
        rot = Matrix.Identity(4)
        for axis, deg in turns:
            rot = Matrix.Rotation(math.radians(deg), 4, axis) @ rot
        m = Matrix.Translation(head) @ rot @ Matrix.Translation(-head)
        if bone.parent is None:
            m = Matrix.Translation(offset) @ m
        return m

    def key(self, frame: int, pose: dict, body: Vector | None = None) -> None:
        """`pose`: bone -> [(axis vector in rig space, degrees), ...]; `body`: a world offset
        (metres of the source, before scaling) for every root-level bone."""
        offset = self.world_to_rig.to_3x3() @ (body if body is not None else Vector())
        for pb in self.obj.pose.bones:
            b = pb.bone
            d = self.delta(b, pose.get(b.name, []), offset)
            basis = b.matrix_local.inverted() @ d @ b.matrix_local
            pb.matrix_basis = basis
            pb.keyframe_insert("location", frame=frame)
            pb.keyframe_insert("rotation_quaternion", frame=frame)


def swing(rig: Rig, deg: float) -> tuple:
    """A leg swinging forward by `deg` (about the lateral axis)."""
    return (rig.lat, deg)


def bend(rig: Rig, deg: float) -> tuple:
    """A lower leg folding back by `deg`."""
    return (rig.lat, -deg)


def legs(
    rig: Rig,
    front_l: tuple[float, float],
    front_r: tuple[float, float],
    back_l: tuple[float, float],
    back_r: tuple[float, float],
) -> dict:
    """Each argument (upper swing, lower bend) in degrees."""
    out = {}
    for side, (up, low) in (
        ("L_Leg", front_l),
        ("R_Leg", front_r),
        ("L_BLeg", back_l),
        ("R_BLeg", back_r),
    ):
        out[f"{side}_Upper"] = [swing(rig, up)]
        out[f"{side}_Lower"] = [bend(rig, low if side.endswith("BLeg") is False else -low)]
    return out


def tail(rig: Rig, sway: float, lift: float = 0.0) -> dict:
    return {
        t: [(rig.up, sway * (0.6 + 0.2 * i)), (rig.lat, -lift * (0.5 + 0.25 * i))]
        for i, t in enumerate(TAIL)
    }


def merge(*poses: dict) -> dict:
    out: dict = {}
    for p in poses:
        for k, v in p.items():
            out.setdefault(k, []).extend(v)
    return out


def new_action(rig: Rig, name: str) -> bpy.types.Action:
    act = bpy.data.actions.new(name)
    rig.obj.animation_data.action = act
    for pb in rig.obj.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return act


def make_walk(rig: Rig) -> None:
    new_action(rig, "Walk")
    n = 30
    for f in range(0, n + 1, 3):
        t = f / n * math.tau
        a, b = math.sin(t), math.sin(t + math.pi)
        lift_a, lift_b = max(0.0, math.cos(t)) * 35, max(0.0, math.cos(t + math.pi)) * 35
        pose = merge(
            legs(
                rig,
                (22 * a, lift_a),
                (22 * b, lift_b),
                (18 * b, lift_b * 0.8),
                (18 * a, lift_a * 0.8),
            ),
            tail(rig, 10 * math.sin(t)),
            {"Head": [(rig.lat, -3 * math.sin(2 * t))]},
        )
        rig.key(f, pose, Vector((0, 0, 0.04 * math.sin(2 * t))))


def make_run(rig: Rig) -> None:
    new_action(rig, "Run")
    n = 15
    for f in range(n + 1):
        t = f / n * math.tau
        front, back = 40 * math.sin(t), 40 * math.sin(t + math.pi * 0.85)
        pose = merge(
            legs(
                rig,
                (front, 30 * max(0, math.cos(t))),
                (front * 0.9, 30 * max(0, math.cos(t))),
                (back, 35 * max(0, -math.cos(t))),
                (back * 0.9, 35 * max(0, -math.cos(t))),
            ),
            {"chest": [(rig.lat, 8 * math.sin(t))], "butt": [(rig.lat, -8 * math.sin(t))]},
            tail(rig, 4 * math.sin(t), 10),
            {"Head": [(rig.lat, 6)]},
        )
        rig.key(f, pose, Vector((0, 0, 0.12 * abs(math.sin(t)))))


def crouch(rig: Rig, k: float) -> dict:
    """All four legs folded by `k` (0 to 1): the body drops."""
    return legs(rig, (-25 * k, 50 * k), (-25 * k, 50 * k), (30 * k, 60 * k), (30 * k, 60 * k))


def make_pounce(rig: Rig) -> None:
    new_action(rig, "Pounce")
    keys = [  # frame, crouch, wiggle, spring
        (0, 0.0, 0, 0),
        (6, 0.8, 0, 0),
        (9, 0.8, 1, 0),
        (12, 0.8, -1, 0),
        (15, 0.8, 1, 0),
        (18, 0.8, 0, 0),
        (21, 0.2, 0, 1),
        (24, 0.0, 0, 1),
        (30, 0.4, 0, 0),
        (36, 0.0, 0, 0),
    ]
    for f, k, wig, spring in keys:
        pose = merge(
            crouch(rig, k),
            {"butt": [(rig.up, 10 * wig)]},
            tail(rig, 15 * wig, 5),
            {"Head": [(rig.lat, -8 * k)]},
        )
        if spring:
            pose = merge(
                pose, legs(rig, (55, 0), (55, 0), (-45, 0), (-45, 0)), {"chest": [(rig.lat, -12)]}
            )
        rig.key(f, pose, Vector((0.5 * spring, 0, -0.45 * k + 0.5 * spring)))


def make_flinch(rig: Rig) -> None:
    new_action(rig, "Flinch")
    for f, k in ((0, 0.0), (3, 1.0), (7, 0.9), (12, 0.0)):
        pose = merge(
            crouch(rig, 0.5 * k),
            {"Head": [(rig.lat, 18 * k), (rig.up, -12 * k)], "Neck": [(rig.lat, 10 * k)]},
            tail(rig, -8 * k, 30 * k),
        )
        rig.key(f, pose, Vector((-0.15 * k, 0.25 * k, -0.2 * k)))


def make_leap(rig: Rig) -> None:
    new_action(rig, "Leap")
    keys = [(0, 0.0, 0), (5, 0.9, 0), (8, 0.0, 1), (14, 0.0, 2), (18, 0.5, 0), (21, 0.0, 0)]
    for f, k, phase in keys:
        pose = crouch(rig, k)
        lift = 0.0
        if phase == 1:  # take-off: everything stretched
            pose = merge(pose, legs(rig, (60, 0), (60, 0), (-60, 0), (-60, 0)))
            lift = 0.6
        elif phase == 2:  # in the air: tucked
            pose = merge(pose, legs(rig, (20, 60), (20, 60), (-10, 70), (-10, 70)))
            lift = 0.9
        pose = merge(pose, tail(rig, 0, 20 if phase else 5))
        rig.key(f, pose, Vector((0, 0, lift - 0.4 * k)))


def make_sit(rig: Rig) -> None:
    new_action(rig, "Sit")
    for f in (0, 30):
        pose = merge(
            {
                "root": [(rig.lat, -22)],
                "chest": [(rig.lat, -22)],
                "butt": [(rig.lat, -22)],
                "belly": [(rig.lat, -22)],
            },
            {
                "L_BLeg_Upper": [swing(rig, 75)],
                "R_BLeg_Upper": [swing(rig, 75)],
                "L_BLeg_Lower": [bend(rig, -110)],
                "R_BLeg_Lower": [bend(rig, -110)],
                "L_Leg_Upper": [swing(rig, -10)],
                "R_Leg_Upper": [swing(rig, -10)],
            },
            tail(rig, 25, -10),
            {"Head": [(rig.lat, 10 + (3 if f else 0))]},
        )
        rig.key(f, pose, Vector((0, 0, -0.55)))


def recolour(img: bpy.types.Image, out_dir: Path) -> None:
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    r, g, b = px[..., 0], px[..., 1], px[..., 2]
    purple = (r > 0.45) & (b > 0.45) & (g < r - 0.15)
    # Two purples: the brighter block is the inner ear, the duller one the nose
    ear = purple & (b > r)
    nose = purple & ~ear
    px[ear, :3] = EAR_PINK
    px[nose, :3] = NOSE_PINK
    lum = (r + g + b) / 3
    grey = (np.abs(r - g) < 0.03) & (np.abs(g - b) < 0.03)
    body = grey & (lum < 0.5)
    belly = grey & (lum >= 0.5)
    out_dir.mkdir(parents=True, exist_ok=True)
    for coat, (body_c, belly_c) in COATS.items():
        coat_px = px.copy()
        coat_px[body, :3] = body_c
        coat_px[belly, :3] = belly_c
        out = bpy.data.images.new(f"cat_{coat}", w, h)
        out.pixels.foreach_set(coat_px.ravel())
        out.scale(*TEX_SIZE)
        out.filepath_raw = str(out_dir / f"{coat}.png")
        out.file_format = "PNG"
        out.save()
        if coat == "grey":
            img.pixels.foreach_set(coat_px.ravel())
            img.scale(*TEX_SIZE)


def main() -> None:
    root = Path(sys.argv[sys.argv.index("--") + 1])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=str(root / "art/j_toastie/cat/Cat.glb"))
    for o in list(bpy.data.objects):
        if o.name == "Icosphere" or (o.type == "EMPTY" and o.name != "RootNode"):
            bpy.data.objects.remove(o)
    mesh = bpy.data.objects["Cat"]
    arm = bpy.data.objects["Cat.001"]
    arm.name = "Cat_Rig"
    idle = next(a for a in bpy.data.actions if "Idle" in a.name)
    idle.name = "Idle"
    recolour(
        next(i for i in bpy.data.images if i.name.startswith("cat_albedo")),
        root / "game/assets/animals/cat_coats",
    )
    rig = Rig(arm)
    arm.animation_data_create()
    for make in (make_walk, make_run, make_pounce, make_flinch, make_leap, make_sit):
        make(rig)
    arm.animation_data.action = None
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    # Scale to a real cat, feet on the ground (the RootNode carries the import's transform)
    bpy.context.view_layer.update()
    xs = [(mesh.matrix_world @ v.co) for v in mesh.data.vertices]
    nose_x = max(v.x for v in xs)
    rump_x = min(v.x for v in xs if v.z < 2.6)  # below the tail's rise
    top = bpy.data.objects["RootNode"]
    factor = BODY_LENGTH_M / (nose_x - rump_x)
    top.scale = top.scale * factor
    bpy.context.view_layer.update()
    top.location.z -= min((mesh.matrix_world @ v.co).z for v in mesh.data.vertices)
    top.rotation_mode = "XYZ"
    top.rotation_euler.z += (
        math.pi / 2
    )  # it faces +X; the game's characters face Blender +Y (Godot -Z)
    for track in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(track)
    for act in bpy.data.actions:
        track = arm.animation_data.nla_tracks.new()
        track.name = act.name
        track.strips.new(act.name, int(act.frame_range[0]), act)
        track.mute = True
    out = root / "game/assets/animals/cat.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(out), export_format="GLB", export_animation_mode="NLA_TRACKS", export_yup=True
    )
    print(
        f"animal_kit: cat.glb, x{factor:.3f}, clips {[a.name for a in bpy.data.actions]}, coats {list(COATS)}"
    )


main()
