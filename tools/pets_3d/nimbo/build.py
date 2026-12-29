"""Create Nimbo in an independent Blender process, in metres at 30 fps.

blender --background --factory-startup --disable-autoexec -noaudio \
  --python-exit-code 1 --python tools/pets_3d/nimbo/build.py -- OUTPUT
"""

import math
import sys
from math import cos, pi, sin, tau
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

if not bpy.app.background or bpy.data.filepath:
    raise SystemExit("Run in a fresh background process without opening a .blend")
out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
out.mkdir(parents=True, exist_ok=False)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Nimbo · Post on the wind"
scene.unit_settings.system = "METRIC"
scene.render.fps = 30
scene.frame_start, scene.frame_end = 0, 90
parts = bpy.data.collections.new("Airship")
scene.collection.children.link(parts)
mats = {}


def material(name, rgb, metallic=0, gloss=0.46, glow=0):
    m = bpy.data.materials.new(name)
    if m.node_tree is None:
        m.use_nodes = True
    shader = m.node_tree.nodes.get("Principled BSDF")
    color = tuple((int(rgb[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)) + (1,)
    m.diffuse_color = color
    shader.inputs["Base Color"].default_value = color
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = gloss
    if glow:
        shader.inputs["Emission Color"].default_value = color
        shader.inputs["Emission Strength"].default_value = glow
    mats[name] = m


material("Shell", "FFE8B1")
material("Marigold", "FFAD38")
material("Ember", "E94C34")
material("Peach", "FF8872")
material("Ocean", "158387", 0.15, 0.28)
material("Foam", "79E3BA")
material("Iron", "273044", 0.12)
material("Brass", "F4AF46", 0.36, 0.29)
material("Trim", "844627", 0.15)
material("Glass", "88F2DD", 0, 0.17, 0.48)
material("Lamp", "FFEA83", 0, 0.17, 1)
material("Ink", "241A29")
material("Glint", "FFF4CA", 0, 0.3, 0.45)


def node(name, data, pos, parent):
    ob = bpy.data.objects.new(name, data)
    parts.objects.link(ob)
    ob.parent = parent
    ob.location = pos
    if data is None:
        ob.empty_display_type = "PLAIN_AXES"
        ob.empty_display_size = 0.10
    return ob


ship = node("Airframe", None, (0, 0, 0), None)


def shape(name, points, polygons, mat, parent=ship, pos=(0, 0, 0), smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata(points, [], polygons)
    me.update()
    if me.validate(verbose=False):
        raise ValueError(f"Invalid topology for {name}")
    me.materials.append(mats[mat])
    for poly in me.polygons:
        poly.use_smooth = smooth
    return node(name, me, pos, parent)


def ball(name, pos, radius, mat, parent=ship, steps=16, stacks=9):
    rx, ry, rz = radius
    pts = [(0, 0, -rz)]
    for j in range(1, stacks):
        lat = pi * j / stacks - pi / 2
        pts += [
            (rx * cos(lat) * cos(tau * i / steps), ry * cos(lat) * sin(tau * i / steps), rz * sin(lat))
            for i in range(steps)
        ]
    pts.append((0, 0, rz))
    fs = []
    for i in range(steps):
        k = (i + 1) % steps
        fs.append((0, k + 1, i + 1))
        for j in range(stacks - 2):
            a = j * steps + 1
            fs.append((a + i, a + k, a + k + steps, a + i + steps))
        fs.append((len(pts) - 1 - steps + i, len(pts) - 1 - steps + k, len(pts) - 1))
    return shape(name, pts, fs, mat, parent, pos)


def tube(name, points, radius, mat, parent=ship, closed=False, sides=8):
    path = list(map(Vector, points))
    vs, faces = [], []
    last = None
    for i, p in enumerate(path):
        a = path[(i - 1) % len(path)] if i or closed else p
        b = path[(i + 1) % len(path)] if i + 1 < len(path) or closed else p
        axis = (b - a).normalized()
        if last is None:
            last = Vector((1, 0, 0)) if abs(axis.x) < 0.92 else Vector((0, 1, 0))
        u = (last - axis * axis.dot(last)).normalized()
        v = axis.cross(u)
        last = u
        vs.extend(
            tuple(p + radius * (cos(tau * k / sides) * u + sin(tau * k / sides) * v)) for k in range(sides)
        )
    for i in range(len(path) if closed else len(path) - 1):
        a = i * sides
        b = ((i + 1) % len(path)) * sides
        for k in range(sides):
            q = (k + 1) % sides
            faces.append((a + k, a + q, b + q, b + k))
    if not closed:
        faces.append(tuple(reversed(range(sides))))
        faces.append(tuple(range(len(vs) - sides, len(vs))))
    return shape(name, vs, faces, mat, parent)


def ring(name, pos, r, thickness, mat, parent=ship, steps=32, vertical=True):
    x, y, z = pos
    offsets = [(cos(tau * i / steps) * r, sin(tau * i / steps) * r) for i in range(steps)]
    pts = [(x + a, y, z - b) for a, b in offsets] if vertical else [(x, y + a, z + b) for a, b in offsets]
    return tube(name, pts, thickness, mat, parent, True)


def board(name, contour, depth, pos, mat, parent=ship, bevel=0.018):
    # Profile in the XZ plane, extruded symmetrically about the hinge.
    if sum(a * d - b * c for (a, b), (c, d) in zip(contour, contour[1:] + contour[:1])) < 0:
        contour = list(reversed(contour))
    n = len(contour)
    vertices = [(x, y, z) for y in (-depth / 2, depth / 2) for x, z in contour]
    faces = [tuple(range(n)), tuple(reversed(range(n, 2 * n)))]
    faces += [(i, i + n, n + (i + 1) % n, (i + 1) % n) for i in range(n)]
    ob = shape(name, vertices, faces, mat, parent, pos, False)
    if bevel:
        edge = ob.modifiers.new("Rolled edge", "BEVEL")
        edge.width = min(depth * 0.42, bevel)
        edge.segments = 3
        edge.harden_normals = True
        ob.modifiers.new("Weighted face normals", "WEIGHTED_NORMAL")
    return ob


def emblem(pos, mat, parent, r):
    points = [
        (r * cos(i * pi / 4) * (1 if i % 2 == 0 else 0.36), r * sin(i * pi / 4) * (1 if i % 2 == 0 else 0.36))
        for i in range(8)
    ]
    return board("Wind rose", points, 0.016, pos, mat, parent, 0.004)


# Lighter-than-air hull with twelve scalloped fabric gores and a raised
# bow. Continuous cross sections keep the seams closed around both poles.
Z = 0.39
LENGTH = 1.29
CUTS = [
    -1,
    -0.98,
    -0.94,
    -0.89,
    -0.82,
    -0.76,
    -0.70,
    -0.64,
    -0.60,
    -0.53,
    -0.43,
    -0.30,
    -0.16,
    -0.02,
    0.12,
    0.25,
    0.34,
    0.40,
    0.445,
    0.52,
    0.60,
    0.67,
    0.74,
    0.82,
    0.89,
    0.95,
    0.982,
    1,
]
COLOURS = [
    "Trim",
    "Marigold",
    "Ember",
    "Ember",
    "Marigold",
    "Shell",
    "Ember",
    "Marigold",
    "Shell",
    "Shell",
    "Shell",
    "Shell",
    "Shell",
    "Shell",
    "Shell",
    "Shell",
    "Marigold",
    "Ember",
    "Ember",
    "Marigold",
    "Ocean",
    "Ocean",
    "Foam",
    "Ocean",
    "Ocean",
    "Brass",
    "Trim",
]


def envelope(t, angle, puff=1):
    r = max(0, 1 - t * t) ** 0.53 * (1 - 0.115 * t) * (1 + 0.018 * cos(12 * angle)) * puff
    return (t * LENGTH, 0.716 * r * cos(angle), Z + 0.746 * r * sin(angle) + t * 0.035)


count = 72
skin = [envelope(-1, 0)]
for step in CUTS[1:-1]:
    skin += [envelope(step, tau * i / count) for i in range(count)]
skin.append(envelope(1, 0))
panels = []
for j in range(len(CUTS) - 1):
    for i in range(count):
        first = 1 + (j - 1) * count
        p, q = first + i, first + (i + 1) % count
        if not j:
            panels.append((0, q + count, p + count))
        elif j == len(CUTS) - 2:
            panels.append((p, q, len(skin) - 1))
        else:
            panels.append((p, q, q + count, p + count))
hull = shape("Envelope · silk gores", skin, panels, "Shell")
for m in mats.values():
    if m.name != "Shell":
        hull.data.materials.append(m)
ids = [m.name for m in hull.data.materials]
for j, poly in enumerate(hull.data.polygons):
    poly.material_index = ids.index(COLOURS[j // count])
for t in (-0.76, -0.60, 0.34, 0.60):
    tube(
        "Reinforced band",
        [envelope(t, tau * i / count, 1.008) for i in range(count)],
        0.017,
        "Brass",
        ship,
        True,
    )
for index in (1, 5, 7, 11):
    tube("Canvas piping", [envelope(t, index * tau / 12, 1.004) for t in CUTS[3:-3]], 0.010, "Brass")
ball("Nose cone", (-1.264, 0, 0.356), (0.105, 0.166, 0.166), "Brass")
ball("Nose lamp", (-1.34, 0, 0.356), (0.079, 0.105, 0.105), "Lamp")
ball("Aft cap", (1.23, 0, 0.425), (0.105, 0.207, 0.199), "Trim")

# Twin faces are mounted to both sides of the same envelope. The blinking
# eyepieces share timing, with separate local origins for a clean closure.
eyes = []
for side in (-1, 1):
    for x in (-0.446, 0.145):
        y = side * (0.701 if x < 0 else 0.698)
        socket = node("Lens", None, (x, y, 0.43), ship)
        socket.rotation_euler.z = side * (0.15 if x < 0 else -0.13)
        blink = node("Eyelid", None, (0, 0, 0), socket)
        eyes.append(blink)
        ball("Obsidian", (0, side * 0.023, 0), (0.085, 0.052, 0.131), "Ink", blink)
        ball("Catchlight", (-0.021, side * 0.073, 0.045), (0.027, 0.012, 0.032), "Glint", blink, 10, 6)
        ball("Sea reflection", (0.017, side * 0.069, -0.044), (0.023, 0.011, 0.012), "Foam", blink, 10, 5)
        cheek_x = x + (-0.08 if x < 0 else 0.08)
        ball("Blush", (cheek_x, 0.673 * side, 0.291), (0.118, 0.045, 0.049), "Peach")
    grin = []
    for i in range(11):
        u = (i / 5) - 1
        grin.append((-0.151 + 0.115 * u, side * (0.702 + 0.015 * (1 - u * u)), 0.303 + 0.06 * u * u))
    tube("Smile", grin, 0.023, "Ink")
    emblem((0.578, side * 0.64, 0.405), "Shell", ship, 0.092)

# The rudder is a solid hinged plate with an enamel stripe. The two side
# stabilisers share the same airfoil outline and attach to the turbine.
rudder = node("Rudder", None, (0.97, 0, 0.635), ship)
board(
    "Silk rudder",
    [(-0.10, -0.16), (0.44, -0.05), (0.58, 0.54), (0.47, 0.58), (0.04, 0.39)],
    0.108,
    (0, 0, 0),
    "Ember",
    rudder,
    0.025,
)
board(
    "Rudder band",
    [(0.35, -0.03), (0.46, -0.01), (0.58, 0.50), (0.46, 0.45)],
    0.116,
    (0, 0, 0),
    "Marigold",
    rudder,
    0.009,
)
tube("Hinge", [(0, 0, -0.20), (0, 0, 0.38)], 0.037, "Brass", rudder)
for side in (-1, 1):
    emblem((0.225, side * 0.057, 0.272), "Shell", rudder, 0.118)
    tip = board(
        "Tailplane",
        [(0, -0.14), (0.42, -0.33), (0.61, -0.19), (0.60, 0.17), (0.07, 0.15)],
        0.089,
        (0.968, 0.46 * side, 0.393),
        "Ocean",
    )
    tip.rotation_euler.x = pi / 2 * side
    tube(
        "Tailplane hem",
        [(1.1, 0.64 * side, 0.431), (1.38, 0.775 * side, 0.431), (1.535, 0.655 * side, 0.431)],
        0.023,
        "Marigold",
    )

# Planked cabin. Four braces lead directly into the two structural hoops.
for d in (-1, 1):
    for t, l in [(-0.60, -0.535), (0.34, 0.36)]:
        top = envelope(t, -pi / 4 if d > 0 else -3 * pi / 4, 1.01)
        end = (l, 0.275 * d, -0.72)
        tube("Suspension", [top, end], 0.028, "Iron")
        ball("Cable shoe", top, (0.060, 0.055, 0.055), "Brass", ship, 10, 6)
        ball("Cabin rivet", end, (0.047, 0.048, 0.041), "Brass", ship, 10, 6)
ball("Cabin keel", (-0.075, 0, -0.90), (0.676, 0.334, 0.303), "Trim", ship, 28, 12)
ball("Lower plating", (-0.075, 0, -1.032), (0.55, 0.30, 0.206), "Ocean", ship, 24, 10)
board(
    "Cabin",
    [(-0.67, 0.11), (-0.58, 0.14), (0.44, 0.14), (0.52, 0.06), (0.45, -0.17), (-0.58, -0.17)],
    0.526,
    (0, 0, -0.78),
    "Ocean",
    bevel=0.08,
)
for side in (-1, 1):
    tube(
        "Gunwale",
        [
            (-0.693, 0.26 * side, -0.73),
            (-0.59, 0.31 * side, -0.74),
            (0.416, 0.31 * side, -0.74),
            (0.51, 0.265 * side, -0.73),
        ],
        0.035,
        "Brass",
    )
    for i in range(3):
        x = -0.37 + i * 0.28
        ball("Porthole", (x, 0.329 * side, -0.884), (0.084, 0.048, 0.084), "Glass")
        ring("Copper rim", (x, 0.35 * side, -0.884), 0.086, 0.017, "Brass", steps=20)
        ball("Lamp glint", (x - 0.026, 0.373 * side, -0.853), (0.018, 0.012, 0.018), "Glint", ship, 8, 6)
        ball("Keel pin", (x, 0.298 * side, -1.062), (0.018, 0.013, 0.018), "Brass", ship, 8, 4)
    tube(
        "Skid strut",
        [
            (-0.315, 0.12 * side, -1.103),
            (-0.25, 0.17 * side, -1.299),
            (0.201, 0.17 * side, -1.299),
            (0.28, 0.12 * side, -1.103),
        ],
        0.03,
        "Iron",
    )
    tube(
        "Skid",
        [
            (-0.585, 0.17 * side, -1.239),
            (-0.487, 0.17 * side, -1.302),
            (0.373, 0.17 * side, -1.302),
            (0.466, 0.17 * side, -1.255),
        ],
        0.031,
        "Brass",
    )

rotors, lamps = [], []
for d, x in [(-1, -0.91), (1, 0.764)]:
    tube("Engine mount", [(x - 0.24 * d, 0, -0.88), (x, 0, -0.744), (x, -0.29, -0.744)], 0.048, "Iron")
    ball("Dynamo", (x, -0.174, -0.744), (0.166, 0.22, 0.16), "Ember")
    ring("Engine bezel", (x, -0.33, -0.744), 0.138, 0.021, "Brass", steps=24)
    ring("Propeller guard", (x, -0.417, -0.744), 0.303, 0.019, "Brass", steps=40)
    for a in [0, pi / 2, pi, 3 * pi / 2]:
        tube(
            "Guard stay",
            [
                (x + 0.115 * cos(a), -0.28, -0.744 + 0.115 * sin(a)),
                (x + 0.303 * cos(a), -0.417, -0.744 + 0.303 * sin(a)),
            ],
            0.012,
            "Iron",
        )
    hub = node("Port screw" if d < 0 else "Starboard screw", None, (x, -0.463, -0.744), ship)
    rotors.append(hub)
    for b in range(3):
        vane = node("Pitch", None, (0, 0, 0), hub)
        vane.rotation_euler.y = b * tau / 3
        board(
            "Maple vane",
            [
                (-0.026, 0.029),
                (-0.060, 0.196),
                (-0.023, 0.263),
                (0.049, 0.25),
                (0.053, 0.184),
                (0.022, 0.035),
            ],
            0.032,
            (0, 0, 0),
            "Ocean",
            vane,
            0.012,
        )
        board(
            "Safety tip",
            [(-0.055, 0.202), (-0.023, 0.263), (0.049, 0.25), (0.054, 0.199)],
            0.037,
            (0, 0, 0),
            "Foam",
            vane,
            0.004,
        )
    ball("Rotor cap", (x, -0.478, -0.744), (0.081, 0.068, 0.081), "Marigold")
    lamp = node("Signal", None, (x, -0.551, -0.744), ship)
    lamps.append(lamp)
    ball("Signal lamp", (0, 0, 0), (0.046, 0.026, 0.046), "Lamp", lamp, 12, 7)


# Each named strip group becomes one glTF animation. Independent actions
# only key their own moving part, so a lamp can flash mid-flight without
# stopping the motors. All rotations are sampled well below half a turn.
def track(ob, title, key, values):
    data = ob.animation_data_create()
    data.action = bpy.data.actions.new(f"{title} / {ob.name}")
    for i, v in enumerate(values):
        setattr(ob, key, v)
        ob.keyframe_insert(data_path=key, frame=i)
    action = data.action
    data.action = None
    nla = data.nla_tracks.new()
    nla.name = title
    strip = nla.strips.new(title, 0, action)
    strip.extrapolation = "NOTHING"
    nla.mute = title != "idle"


def flight(title, frames, turns, bob, roll, turn, low=0.0, glide=0.0, pitch=0.0):
    phase = [tau * i / frames for i in range(frames + 1)]
    # A common transform action for the two channels on the airframe.
    anim = ship.animation_data_create()
    anim.action = bpy.data.actions.new(f"{title} / Airframe")
    for i, a in enumerate(phase):
        pulse = sin(a * 0.5) ** 2
        ship.location = (glide * sin(a), 0, low + bob * sin(a))
        ship.rotation_euler = (0.022 * sin(a), pitch + roll * sin(a + 0.32), turn * sin(a))
        if title == "celebrate":
            ship.location = (0.10 * sin(a), 0, 0.165 * pulse - 0.048 * sin(2 * a))
            ship.rotation_euler = (0.036 * sin(a), 0.168 * sin(a), 0.42 * sin(a))
        elif title == "drop_land":
            ship.location = (0, 0, -0.155 * sin(a) * math.exp(-i * 0.11))
            ship.rotation_euler = (0, 0.085 * sin(a) * (1 - i / frames), 0)
        for key in ["location", "rotation_euler"]:
            ship.keyframe_insert(data_path=key, frame=i)
    act = anim.action
    anim.action = None
    layer = anim.nla_tracks.new()
    layer.name = title
    strip = layer.strips.new(title, 0, act)
    strip.extrapolation = "NOTHING"
    layer.mute = title != "idle"
    track(rudder, title, "rotation_euler", [(0, 0, (0.12 + turn) * sin(2 * a)) for a in phase])
    for side, prop in zip((-1, 1), rotors):
        track(prop, title, "rotation_euler", [(0, side * turns * a, 0) for a in phase])

    def lid(t, index):
        if title == "idle_sleep":
            return 0.105 + 0.014 * cos(t)
        if title == "idle_bored":
            return 0.71 + 0.17 * cos(t)
        if title == "celebrate" and index % 2 == 1:
            return 1 - 0.92 * min(1, 3 * sin(0.5 * t) ** 2)
        if title == "idle":
            return 1 - 0.94 * math.exp(-(((t - 4.24) / 0.13) ** 2))
        return 1.0

    for i, eye in enumerate(eyes):
        track(eye, title, "scale", [(1, 1, lid(t, i)) for t in phase])
    for j, lamp in enumerate(lamps):
        size = 0.50 if title == "idle_sleep" else 1.0
        gain = 0.46 if title == "typing_flow" else 0.15
        track(lamp, title, "scale", [(size * (1 + gain * sin(2 * t + pi * j)),) * 3 for t in phase])


flight("idle", 90, 2, 0.053, 0.034, 0.060)
flight("typing_flow", 30, 2, 0.037, 0.051, 0.108, low=0.052, glide=0.053, pitch=-0.078)
flight("idle_bored", 108, 2, 0.043, 0.062, 0.45, glide=0.037)
flight("idle_sleep", 150, 1, 0.019, 0.018, 0.027, low=-0.09, pitch=-0.092)
flight("dragging", 33, 2, 0.029, 0.041, 0.128, low=0.06, pitch=0.13)
flight("celebrate", 39, 3, 0.07, 0.12, 0.4)
flight("drop_land", 18, 1, 0.055, 0.1, 0.05)
for j, side in enumerate(("left", "right")):
    t = [sin(pi * i / 8) ** 2 for i in range(9)]
    track(lamps[j], "tap_" + side, "scale", [(1 + 1.41 * u,) * 3 for u in t])
    track(rudder, "tap_" + side, "rotation_euler", [(0, 0, (-1) ** j * 0.42 * u) for u in t])
    t = [sin(pi * i / 13) ** 2 for i in range(14)]
    for eye in eyes[j::2]:
        track(eye, "click_" + side, "scale", [(1, 1, 1 - 0.90 * min(1, 2 * u)) for u in t])

# Raw artist file keeps editable components, motion strips, bevels and pivots.
# Export preparation only changes this background process after that save.
scene.frame_set(0)
bpy.context.view_layer.update()
for ob in parts.objects:
    ob.select_set(ob.type == "MESH")
bpy.context.view_layer.objects.active = hull
for area in bpy.context.screen.areas:
    if area.type == "VIEW_3D":
        area.spaces.active.region_3d.view_distance = 5.15
        area.spaces.active.region_3d.view_rotation = Quaternion((1, 0, 0), pi * 0.458) @ Quaternion(
            (0, 1, 0), -0.21
        )
        area.spaces.active.shading.color_type = "MATERIAL"
        area.spaces.active.overlay.show_overlays = False
bpy.ops.wm.save_as_mainfile(filepath=str(out / "nimbo.blend"), compress=True)

# Collapse only fixed details in the GLB. The editable .blend retains the
# separate rivets and brass piping. A moving pivot is never joined to its
# parent. This keeps the live overlay's draw-call count low.
bpy.ops.object.convert(target="MESH")
moving = [ship, rudder, *rotors, *eyes, *lamps]
for pivot in moving:
    group = []
    for ob in parts.objects:
        if ob.type != "MESH":
            continue
        parent = ob.parent
        while parent is not None and parent not in moving:
            parent = parent.parent
        if parent == pivot:
            group.append(ob)
    if len(group) < 2:
        continue
    with bpy.context.temp_override(active_object=group[0], selected_editable_objects=group):
        bpy.ops.object.join()
    group[0].name = "Skin of " + pivot.name
for ob in parts.objects:
    ob.select_set(True)
bpy.ops.export_scene.gltf(
    filepath=str(out / "nimbo.glb"),
    export_format="GLB",
    use_selection=True,
    use_active_scene=True,
    export_apply=True,
    export_yup=True,
    export_animations=True,
    export_animation_mode="NLA_TRACKS",
    export_frame_range=False,
    export_force_sampling=True,
    export_optimize_animation_size=True,
)
