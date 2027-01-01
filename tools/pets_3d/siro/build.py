"""Create a new scene in Blender 5.3 with VRM 4.10 enabled.

Use Blender's scripting workspace or MCP:
    import runpy
    build = runpy.run_path("/absolute/path/to/build.py")["build"]
    result = build("/absolute/output/directory")
Existing scenes are left intact. Use an empty output directory for each revision.
"""

import re
import sys
from pathlib import Path

import bpy


def armature(art, xyz):
    rig = bpy.data.objects.new("Siro", bpy.data.armatures.new("Siro · Rig"))
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    rig.data.display_type = "STICK"
    bpy.ops.object.mode_set(mode="EDIT")
    bones = rig.data.edit_bones
    human = []
    springs = []

    def bone(key, parent, start, end, mapped=True):
        b = bones.new(key)
        b.head, b.tail = xyz(start), xyz(end)
        if parent:
            b.parent = bones[parent]
        if mapped:
            human.append(key)

    def chain(name, parent, nodes, stiffness, drag, gravity):
        keys = []
        for i, point in enumerate(nodes):
            key = name + str(i)
            end = (
                nodes[i + 1]
                if i + 1 < len(nodes)
                else art.V(point) + (art.V(point) - art.V(nodes[i - 1])) * 0.32
            )
            bone(key, parent, point, end, False)
            parent = key
            keys.append(key)
        if stiffness:
            springs.append((keys, stiffness, drag, gravity))

    spine = [
        ("Hips", 0.422, 0.501),
        ("Spine", 0.501, 0.596),
        ("Chest", 0.596, 0.717),
        ("Neck", 0.717, 0.984),
        ("Head", 0.984, 1.373),
    ]
    parent = None
    for name, h, k in spine:
        bone(name, parent, (0, h, 0), (0, k, 0))
        parent = name
    for s, side in art.SIDES:
        parent = "Chest"
        for label, x, end in [
            ("Shoulder", 0.065, 0.149),
            ("UpperArm", 0.149, 0.3),
            ("LowerArm", 0.3, 0.456),
            ("Hand", 0.456, 0.512),
        ]:
            bone(side + label, parent, (s * x, 0.699, 0), (s * end, 0.699, 0))
            parent = side + label
        for i, key in enumerate(["Index", "Middle", "Ring", "Little", "Thumb"]):
            parent = side + "Hand"
            z = 0.043 - 0.029 * i
            if i == 4:
                points = [
                    (s * 0.46, 0.7, 0.024),
                    (s * 0.473, 0.7, 0.043),
                    (s * 0.491, 0.69, 0.072),
                    (s * 0.522, 0.675, 0.086),
                ]
                segments = ["Metacarpal", "Proximal", "Distal"]
            else:
                points = [
                    (s * (0.509 + [0.067, 0.071, 0.065, 0.052][i] * k), 0.7 - 0.016 * k * k, z * (1 + 0.15 * k))
                    for k in [0, 0.398, 0.707, 1]
                ]
                segments = ["Proximal", "Intermediate", "Distal"]
            for j, label in enumerate(segments):
                bone(side + key + label, parent, points[j], points[j + 1])
                parent = side + key + label
        parent = "Hips"
        pts = [
            (s * 0.098, 0.395, 0),
            (s * 0.098, 0.245, 0.002),
            (s * 0.098, 0.102, 0),
            (s * 0.098, 0.06, 0.107),
            (s * 0.098, 0.06, 0.18),
        ]
        for j, label in enumerate(["UpperLeg", "LowerLeg", "Foot", "Toes"]):
            bone(side + label, parent, pts[j], pts[j + 1])
            parent = side + label
        bone(side + "Ear", "Head", (s * 0.224, 1.268, -0.004), (s * 0.335, 1.52, -0.05), False)
        bone(side + "EarEnd", side + "Ear", (s * 0.335, 1.52, -0.05), (s * 0.402, 1.727, -0.088), False)
        springs.append(([side + "Ear", side + "EarEnd"], 5.3, 0.59, 0.018))
    chain("Plume", "Hips", art.TAIL, 0, 0, 0)
    for k in [0, 1]:
        chain(
            "Scarf" + str(k) + "_",
            "Chest",
            [
                (x + 0.093 * k * t / 4, y - 0.17 * k * (t / 4) ** 2, z - 0.085 * k * t / 4)
                for t, (x, y, z) in enumerate(art.RIBBON)
            ],
            3.1 - k * 0.5,
            0.53,
            0.043,
        )
    bone("Letter", "Spine", (0, 0.579, 0), (0, 0.668, 0), False)
    for name, parent in [("Lucero", "Hips"), ("Orbit", "Lucero")]:
        bone(name, parent, (-0.556, 1.024, 0.193), (-0.556, 1.132, 0.193), False)
    bpy.ops.object.mode_set(mode="OBJECT")
    ext = rig.data.vrm_addon_extension
    ext.spec_version = "1.0"
    vrm = ext.vrm1
    vrm.meta.vrm_name = "Siro · Sky Courier"
    vrm.meta.version = "1.0"
    vrm.meta.authors.add().value = "Just Another Overlay Window"
    vrm.meta.avatar_permission = "everyone"
    vrm.meta.commercial_usage = "personalNonProfit"
    vrm.meta.allow_redistribution = False  # The separate grant covers the application bundle only.
    vrm.meta.other_license_url = "https://github.com/Andres77872/just-another-overlay-window/blob/master/ASSETS.md"
    vrm.meta.modification = "allowModification"
    for key in human:
        prop = re.sub(r"(?<!^)(?=[A-Z])", "_", key).lower()
        getattr(vrm.humanoid.human_bones, prop).node.bone_name = key
    for keys, stiff, drag, gravity in springs:
        spring = ext.spring_bone1.springs.add()
        spring.vrm_name = keys[0]
        for key in keys:
            joint = spring.joints.add()
            joint.node.bone_name = key
            joint.stiffness, joint.drag_force, joint.gravity_power = stiff, drag, gravity
            joint.hit_radius = 0.013
    return rig


def build(target):
    root = Path(target).resolve()
    root.mkdir(parents=True, exist_ok=True)
    dst = root / "siro.vrm"
    source = root / "siro.blend"
    if source.exists() or dst.exists():
        raise FileExistsError("Choose an empty destination")
    if "vrm" not in dir(bpy.ops.export_scene):
        raise RuntimeError("Enable VRM Add-on for Blender before running")
    package = str(Path(__file__).resolve().parent)
    old = {name: sys.modules.pop(name, None) for name in ["forms", "paint", "character", "portrait"]}
    sys.path.insert(0, package)
    try:
        import character as art
        import paint
        import portrait
        from forms import xyz
    finally:
        sys.path.remove(package)
        for name, module in old.items():
            sys.modules.pop(name, None)
            if module is not None:
                sys.modules[name] = module

    win = bpy.context.window
    original = win.scene
    scene = bpy.data.scenes.new("Siro · Sky Courier")
    win.scene = scene
    try:
        rig = armature(art, xyz)
        materials = paint.palette()
        objects = [
            maker().create(rig, materials)
            for maker in (
                art.head,
                art.expressions,
                art.goggles,
                art.coat,
                art.limbs,
                art.wind,
                art.star,
                art.mail,
            )
        ]
        face = objects[1]
        vrm = rig.data.vrm_addon_extension.vrm1
        keys = list(face.data.shape_keys.key_blocks.keys())[1:]
        for name in keys:
            exp = getattr(vrm.expressions.preset, name)
            bind = exp.morph_target_binds.add()
            bind.node.mesh_object_name = face.name
            bind.index = name
            bind.weight = 1
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.update()
        exported = bpy.ops.export_scene.vrm(
            filepath=str(dst),
            use_addon_preferences=False,
            export_only_selections=True,
            export_try_sparse_sk=True,
            export_gltf_animations=False,
            armature_object_name=rig.name,
            ignore_warning=True,
        )
        if exported != {"FINISHED"}:
            raise RuntimeError(str(exported))
        for obj in objects:
            obj.select_set(False)
        rig.select_set(False)
        bpy.context.view_layer.objects.active = None
        portrait.stage(scene, rig, face)
        bpy.data.libraries.write(str(source), {scene}, compress=True)
        return {
            "scene": scene.name,
            "vrm": str(dst),
            "bytes": dst.stat().st_size,
            "bones": len(rig.data.bones),
            "expressions": keys,
            "triangles": sum(len(obj.data.loop_triangles) for obj in objects),
        }
    finally:
        win.scene = original


if __name__ == "__main__":
    print(build(sys.argv[sys.argv.index("--") + 1]))
