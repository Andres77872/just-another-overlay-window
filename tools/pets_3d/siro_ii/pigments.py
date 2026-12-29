"""Procedural UV paintings and small-scale PBR surface structure for the Atlas uniform."""

import bpy
import numpy as np

ORANGE = "9b3025 dd421b f87b1b ffb534"
RUST = "642333 a42c22 dc4f1c ff8527"
HONEY = "c44017 f68b21 ffb933 ffe578"
CREAM = "e29152 ffd997 fff1c5 fffbe8"
WHITE = "ffffff"
PLUM = "180f22 321829 452335"
INK = "100d20 221628"
PINK = "8e2f49 d94c52 f88766 ffa675"
BRASS = "743728 c37931 f5b442 ffe099"
GILT = "b65e20 f9b840 ffe699 fff0bb"
BRONZE = "52242a 84352a bb5824 c57e3c"
PATINA = "1c2434 21515c 418d88"
MARINE = "142442 203f66 305b84 458e9d"
NIGHT = "171c3c 232451 303869 395385"
TEAL = "054255 057b87 00bcad 65eac3"
ICE = "007687 01c8bb 6fffe2 d0ffff"
SADDLE = "331929 682433 963c24 b15d30"
RUSSET = "441e28 963127 d75322 ee8d3b"
BOOT = "151427 342031 562e37 834031"
CORAL = "801438 b90e37 e8223f ff6344"
GLOW = "ffad30 ffe067 fff6bb fffff5"


def palette(s):
    return np.array([list(bytes.fromhex(x)) for x in s.split()], dtype=np.float32) / 255


def mix(a, b, k):
    if isinstance(a, str):
        a = palette(a)[0]
    if isinstance(b, str):
        b = palette(b)[0]
    return a + (b - a) * np.clip(k, 0, 1)[..., None]


def grad(colors, t):
    s = palette(colors)
    t = np.clip(t, 0.0, 0.999999) * (len(s) - 1)
    i = t.astype(np.int32)
    return mix(s[i], s[i + 1], t - i)


def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    return (x + 0.5) / w, (y + 0.5) / h


def pelt():
    u, v = grid(2048, 1024)
    t = abs(u - 0.5) * np.pi * 2
    x = np.sin(t)
    y = 0.976 + v * 0.56
    face = np.clip(2 * np.cos(t), 0, 1)
    # Fine tapered strokes radiate from the bridge of the nose.
    flow = t * 32 + 22 * np.sin(3 * v + 0.4 * t) + 4 * np.sin(t * 6 + v * 4.5)
    grain = 0.025 * np.cos(flow * 13 + np.sin(51 * t + v * 15)) + 0.025 * np.sin(flow * 17 + np.cos(flow))
    edge = 1.156 + 0.03 * np.exp(-((t / 0.21) ** 2)) - 0.036 * np.exp(-(((t - 0.46) / 0.32) ** 2))
    edge += 0.039 * np.exp(-(((t - 1.18) / 0.36) ** 2)) - 0.08 * np.clip(t - 1.33, 0, 1)
    edge += 0.006 * np.sin(24 * t) + grain * 0.064
    paint = grad("992229 bd351a f75518 ff831e ffaf3d", 0.10 + 0.69 * v + 0.28 * face)
    # A warm underpainting around the eye socket, dark tear stripe and temple marks.
    d = ((x - 0.49) / 0.331) ** 2 + ((y - 1.239) / 0.105) ** 2
    paint = mix(paint, "92212b", 0.34 * np.exp(-d * d) * face)
    for i in range(3):
        z = 1.284 - i * 0.044 + 0.03 * np.sin((t - 0.75) * 4)
        brush = np.clip(1 - ((t - 1.01 - 0.07 * i) / (0.275 - 0.025 * i)) ** 2, 0, 1)
        paint = mix(paint, "bf3619", 0.6 * brush * np.exp(-(((y - z) / 0.011) ** 2)))
    cameo = grad("d77846 ffcd8e ffeccb fff4dd", 0.20 + 2.2 * v + 0.15 * face)
    paint = mix(paint, cameo, (edge - y) * 800 + 0.5)
    blaze = np.exp(-((t / 0.117) ** 2 + ((y - 1.21) / 0.089) ** 2))
    paint = mix(paint, "fff2b6", 0.93 * blaze)
    paint = mix(
        paint, "ea4a36", 0.72 * np.exp(-(((x - 0.765) / 0.16) ** 2) - ((y - 1.143) / 0.034) ** 2) * face
    )
    paint = mix(paint, "862536", 0.45 * np.exp(-(((t - 0.488) / 0.47) ** 4) - ((y - 1.448) / 0.074) ** 4))
    # Cream freckles, reflected light across the cheek and a gold brow mark.
    for xx, yy, w, h in [
        (0.739, 1.166, 0.021, 0.0034),
        (0.746, 1.18, 0.019, 0.0038),
        (0.684, 1.168, 0.017, 0.003),
        (0.211, 1.299, 0.014, 0.009),
    ]:
        dot = np.hypot((x - xx) / w, (y - yy) / h)
        paint = mix(paint, "ffe6a7", (1 - dot) * 4.5 * face)
    hair = np.sin(860 * v + 58 * np.cos(t * 2.3 + v * 3.1) + 0.83 * np.sin(t * 46 + 4 * v))
    return paint + (grain * 0.58 + hair * 0.014)[..., None]


def iris():
    u, v = grid(768, 768)
    x, y = (u - 0.5) * 2, (v - 0.5) * 2
    r = np.hypot(x * 1.28, (y - 0.022) * 1.015)
    angle = np.arctan2(y - 0.022, 1.28 * x)
    a = grad("fff6a7 96ffdc 12d8c3 078a9a 154879 111634 211125", v + 0.027 * x)
    ridges = sum(np.sin(angle * f + r * 8 * np.cos(5 * angle)) for f in [33, 75, 119, 154])
    a += (
        (ridges * 0.034 + 0.16 * np.exp(-(((r - 0.689) / 0.08) ** 2))) * np.exp(-(((r - 0.75) / 0.235) ** 2))
    )[..., None]
    a = mix(a, "112239", (r - 0.86) * 15)
    pupil = np.hypot(1.48 * x, y - 0.076)
    a = mix(a, "0b091c", (0.651 - pupil) * 155)
    a = mix("fff6df", a, (1 - r) * 168)
    a = mix(a, "231434", 0.32 * np.clip(y * 1.74, 0, 1))
    a = mix(a, "1c1021", (np.hypot(x, y) - 0.89 - y * 0.04) * 35)
    a = mix(a, "50bffd", 0.21 * np.exp(-(((y - 0.2 - 0.31 * x * x) / 0.07) ** 2)))
    for xx, yy, w, col in [
        (-0.281, 0.39, 0.218, "ffffff"),
        (-0.50, 0.132, 0.062, "fffce1"),
        (0.32, -0.345, 0.072, "fffac6"),
        (-0.282, -0.48, 0.037, "e6ffef"),
    ]:
        a = mix(a, col, (w - np.hypot(x - xx, y - yy)) * 400)
    return mix(a, "faffff", (1 - np.sqrt(abs((x - 0.312) / 0.144)) - np.sqrt(abs((y - 0.251) / 0.18))) * 80)


def lens():
    u, v = grid(640, 640)
    x, y = 2 * u - 1, 2 * v - 1
    r = np.hypot(x, y)
    h = y - x * 0.28 + 0.25 * x * x
    a = grad("93ebca 119b9f 146181 0d3053 151733 381f41 655492", v - 0.075 * x)
    a = mix(a, "d1ffff", 0.64 * np.exp(-(((r - 0.88) / 0.021) ** 2)) * (0.8 - h))
    a = mix(a, "edffff", 0.15 * (h > 0.16) * (r < 0.94))
    a = mix(a, "032039", (r - 0.944) * 25)
    stripe = x - 0.512 * y
    a = mix(
        a, "d2fffb", (0.26 * (abs(stripe + 0.43) < 0.091) + 0.43 * (abs(stripe + 0.255) < 0.022)) * (r < 0.9)
    )
    a = mix(a, "ffffff", (0.038 - abs(r - 0.776)) * 80 * (y > 0.55) * (x < 0.31))
    a = mix(a, "dbfeff", (0.054 - np.hypot(x + 0.417, y - 0.527)) * 120)
    a = mix(a, "8affe9", (0.017 - abs(r - 0.71)) * 150 * (x > 0.44) * (y < -0.15))
    return a


def texture(name, pixels, data=False):
    img = bpy.data.images.new("Atlas · " + name, width=pixels.shape[1], height=pixels.shape[0], alpha=False)
    img.colorspace_settings.name = "Non-Color" if data else "sRGB"
    rgba = np.ones((*pixels.shape[:2], 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(pixels, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    return img


def grain(kind):
    rng = np.random.default_rng(2741)
    u, v = grid(1024, 1024)
    a, b = u * np.pi * 2, v * np.pi * 2
    noise = rng.standard_normal(u.shape).astype("f")
    if kind == "tweed":
        h = np.sin(a * 90) * np.cos(b * 52) + 0.46 * np.sin(26 * b + 45 * a) + noise * 0.13
        bright = 0.91 + h * 0.064
    elif kind == "hide":
        h = sum(np.roll(noise, (i, j), axis=(0, 1)) for i in (-1, 0, 1) for j in (-1, 0, 1)) * 0.32
        h += 0.6 * np.sin(a * 12 + np.cos(b * 11) + np.sin(14 * a))
        bright = 0.918 + h * 0.034
    else:
        s = a * 1.0 + np.sin(b) * 0.051
        h = (
            0.78 * np.sin(159 * s + np.cos(62 * a + 4 * b))
            + 0.62 * np.sin(273 * s + np.sin(31 * a) * 3)
            + noise * 0.16
        )
        bright = 0.939 + 0.042 * h
    dy, dx = np.gradient(h)
    normal = np.stack([-dx * 0.19, -dy * 0.19, np.ones_like(h)], axis=-1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    return np.repeat(bright[:, :, None], 3, axis=2), 0.5 + normal * 0.5


def make():
    table = {}

    def add(name, rough, metal=0, image=None, normal=None, emit=0):
        mat = bpy.data.materials.new("Atlas · " + name)
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        wire = mat.node_tree.links.new
        shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
        shader.inputs["Metallic"].default_value = metal
        shader.inputs["Roughness"].default_value = rough
        attr = nodes.new("ShaderNodeVertexColor")
        attr.layer_name = "Dye"
        attr.location = (-830, 330)
        color = attr.outputs[0]
        if image is not None:
            node = nodes.new("ShaderNodeTexImage")
            node.image = texture(name, image)
            node.location = (-845, 120)
            mul = nodes.new("ShaderNodeMix")
            mul.data_type = "RGBA"
            mul.blend_type = "MULTIPLY"
            mul.inputs[0].default_value = 1
            mul.location = (-470, 230)
            wire(color, mul.inputs[6])
            wire(node.outputs[0], mul.inputs[7])
            color = mul.outputs[2]
        if normal is not None:
            bump = nodes.new("ShaderNodeTexImage")
            bump.location = (-845, -260)
            bump.image = texture(name + " N", normal, True)
            node = nodes.new("ShaderNodeNormalMap")
            node.location = (-470, -220)
            node.inputs[0].default_value = 0.57
            wire(bump.outputs[0], node.inputs[1])
            wire(node.outputs[0], shader.inputs["Normal"])
        wire(color, shader.inputs["Base Color"])
        if emit:
            if image is None:
                shader.inputs["Emission Color"].default_value = (0.94, 0.62, 0.16, 1)
            else:
                wire(
                    next(n for n in nodes if n.type == "TEX_IMAGE").outputs[0], shader.inputs["Emission Color"]
                )
            shader.inputs["Emission Strength"].default_value = emit
        table[name] = mat

    add("satin", 0.68)
    add("metal", 0.315, 0.49)
    add("amber", 0.27, 0.16, emit=0.53)
    add("mask", 0.79, image=pelt())
    add("eyes", 0.51, image=iris(), emit=0.12)
    add("glass", 0.218, 0.21, lens(), emit=0.075)
    for key, rough in (("fur", 0.81), ("tweed", 0.80), ("hide", 0.57)):
        a, b = grain(key)
        add(key, rough, 0, a, b)
    return table
