"""Joint centres follow the section model. Only standard joints enter the VRM humanoid map."""

import re

import bpy

from .atelier import SIDES, V, blender

HIP = 0.514
SH = 0.858
ELBOW = 0.362
WRIST = 0.568
ARM = 0.166
STAR = (-0.59, 0.842, 0.311)
MAIL = (0.177, 0.525, 0.154)
BRUSH = [
    (0, 0.501, -0.093),
    (0.073, 0.432, -0.252),
    (0.266, 0.352, -0.365),
    (0.466, 0.374, -0.363),
    (0.628, 0.541, -0.299),
    (0.66, 0.769, -0.205),
    (0.581, 0.945, -0.138),
    (0.462, 1.048, -0.07),
]
SCARF = [
    (-0.104, 0.925, -0.125),
    (-0.249, 0.869, -0.168),
    (-0.34, 0.702, -0.158),
    (-0.481, 0.64, -0.126),
    (-0.632, 0.674, -0.032),
]


def digit(s, j):
    # At rest the palms face the ground. Thumb runs toward the viewer.
    if j == 4:
        return [
            (s * 0.59, 0.852, 0.029),
            (s * 0.615, 0.84, 0.048),
            (s * 0.647, 0.833, 0.071),
            (s * 0.667, 0.828, 0.078),
        ]
    z = 0.048 - 0.0315 * j
    length = [0.084, 0.09, 0.081, 0.063][j]
    return [
        (s * (0.639 + length * k), SH - 0.006 - 0.011 * k * k, z * (1 + 0.22 * k)) for k in (0, 0.41, 0.735, 1)
    ]


def bind(collection, vrm):
    a = bpy.data.armatures.new("Atlas · Bones")
    obj = bpy.data.objects.new("Siro II", a)
    collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    a.display_type = "STICK"
    bpy.ops.object.mode_set(mode="EDIT")
    humanoid = []

    def joint(name, parent, h, t, standard=True):
        bone = a.edit_bones.new(name)
        bone.head = blender(h)
        bone.tail = blender(t)
        if parent:
            bone.parent = a.edit_bones[parent]
        if standard:
            humanoid.append(name)

    joint("Hips", None, (0, HIP, 0), (0, 0.611, 0))
    joint("Spine", "Hips", (0, 0.611, 0), (0, 0.713, 0))
    joint("Chest", "Spine", (0, 0.713, 0), (0, 0.834, 0))
    joint("UpperChest", "Chest", (0, 0.834, 0), (0, 0.935, 0))
    joint("Neck", "UpperChest", (0, 0.935, 0), (0, 1.04, 0))
    joint("Head", "Neck", (0, 1.04, 0), (0, 1.411, 0))
    for s, side in SIDES:
        parent = "UpperChest"
        for key, start, end in [
            ("Shoulder", 0.079, ARM),
            ("UpperArm", ARM, ELBOW),
            ("LowerArm", ELBOW, WRIST),
            ("Hand", WRIST, 0.639),
        ]:
            joint(side + key, parent, (s * start, SH, 0), (s * end, SH, 0))
            parent = side + key
        for j, f in enumerate(("Index", "Middle", "Ring", "Little", "Thumb")):
            endpoints = digit(s, j)
            parent = side + "Hand"
            segments = (
                ["Metacarpal", "Proximal", "Distal"] if j == 4 else ["Proximal", "Intermediate", "Distal"]
            )
            for i, key in enumerate(segments):
                joint(side + f + key, parent, endpoints[i], endpoints[i + 1])
                parent = side + f + key
        pts = [(0.495, 0), (0.313, 0.006), (0.108, 0), (0.055, 0.123), (0.04, 0.195)]
        parent = "Hips"
        for j, key in enumerate(["UpperLeg", "LowerLeg", "Foot", "Toes"]):
            joint(side + key, parent, (s * 0.102, *pts[j]), (s * 0.102, *pts[j + 1]))
            parent = side + key
        joint(side + "Ear", "Head", (s * 0.194, 1.345, -0.047), (s * 0.294, 1.563, -0.092), False)
        joint(side + "Tip", side + "Ear", (s * 0.294, 1.563, -0.092), (s * 0.355, 1.813, -0.135), False)
    for key, parent, track in [("Feather", "Hips", BRUSH), ("Foulard", "UpperChest", SCARF)]:
        for i, point in enumerate(track):
            end = track[i + 1] if i + 1 < len(track) else V(point) + (V(point) - V(track[i - 1])) * 0.33
            joint(key + str(i), parent, point, end, False)
            parent = key + str(i)
    for key, parent, point in [
        ("Letter", "Hips", MAIL),
        ("Lucero", "Hips", STAR),
        ("Meridian", "Lucero", STAR),
    ]:
        joint(key, parent, point, V(point) + V((0, 0.11, 0)), False)
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.select_set(False)
    if vrm:
        ext = a.vrm_addon_extension
        ext.spec_version = "1.0"
        meta = ext.vrm1.meta
        meta.vrm_name = "Siro II · Atlas of the West"
        meta.version = "2.0"
        meta.authors.add().value = "Just Another Overlay Window"
        meta.avatar_permission = "everyone"
        meta.commercial_usage = "personalNonProfit"
        meta.allow_redistribution = False  # The separate grant covers the application bundle only.
        meta.other_license_url = "https://github.com/Andres77872/just-another-overlay-window/blob/master/ASSETS.md"
        meta.modification = "allowModification"
        for key in humanoid:
            field = re.sub(r"(?<!^)(?=[A-Z])", "_", key).lower()
            getattr(ext.vrm1.humanoid.human_bones, field).node.bone_name = key
        for chain, stiff, drag, g in [
            (["LeftEar", "LeftTip"], 6.4, 0.67, 0.018),
            (["RightEar", "RightTip"], 5.7, 0.61, 0.016),
            (["Foulard" + str(i) for i in range(5)], 4.7, 0.59, 0.037),
        ]:
            spring = ext.spring_bone1.springs.add()
            spring.vrm_name = chain[0]
            for name in chain:
                b = spring.joints.add()
                b.node.bone_name = name
                b.hit_radius = 0.012
                b.stiffness = stiff
                b.gravity_power = g
                b.drag_force = drag
    return obj


def map_shapes(rig, face):
    for name in list(face.data.shape_keys.key_blocks.keys())[1:]:
        e = getattr(rig.data.vrm_addon_extension.vrm1.expressions.preset, name)
        binding = e.morph_target_binds.add()
        binding.node.mesh_object_name = face.name
        binding.weight = 1.0
        binding.index = name
