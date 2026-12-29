"""Siro's UV paintings, generated in Blender. All artwork is in sRGB."""

import bpy
import numpy as np

# Each swatch runs from the occluded end of a form into its lit end.
PIGMENTS = {
    "fox": "b63725 e65a23 ff9031 ffb347",
    "sun": "df5b22 ff9a35 ffbe52 ffd674",
    "tip": "312133 4c2633 602b30 442436",
    "milk": "eba36a ffd399 fff1cd fff7de",
    "peach": "8e3033 e15a4e ff9b79 ffc088",
    "ivory": "ffbb6c ffe2a4 fff7d5 fffbe2",
    "night": "100f2a 1c1e3e 30365d 3c4b75",
    "blue": "101d3b 183751 225976 34879a",
    "jade": "025064 008592 00b2a9 38e6c2",
    "aqua": "037a90 16c7bb 86fff1 f0fff2",
    "red": "760f34 af1939 ed3342 ff7446",
    "leather": "371e2e 602736 923d30 b96839",
    "boot": "191329 312033 512c39 794333",
    "gold": "98411e d87920 ffc247 fff0a3",
    "lightgold": "c97728 ffd571 fff7b7 ffe08d",
    "copper": "592535 8e4130 bc6428 eb9e43",
    "ink": "160e21 170f23 211326 30192d",
    "lip": "550f28 80213a 511329 290e26",
    "pink": "c02e52 fa5263 ff8783 ffb28b",
    "spark": "ffd368 fff5ad ffffea ffffff",
    "mint": "52ffea 87ffff d2fffd ffffff",
}


def rgb(s):
    return np.frombuffer(bytes.fromhex(s), np.uint8).astype(np.float32) / 255


def mix(a, b, amount):
    if isinstance(a, str):
        a = rgb(a)
    if isinstance(b, str):
        b = rgb(b)
    return a + (b - a) * np.clip(amount, 0, 1)[..., None]


def ramp(colors, t):
    colors = np.stack([rgb(c) for c in colors.split()])
    i = np.clip(t, 0, 0.999999) * (len(colors) - 1)
    k = i.astype(np.int32)
    return mix(colors[k], colors[k + 1], i - k)


def canvas(w, h):
    y, x = np.mgrid[:h, :w].astype(np.float32)
    return (x + 0.5) / w, (y + 0.5) / h


def swatches():
    u, _ = canvas(256, 1024)
    a = np.zeros((1024, 256, 3), np.float32)
    for i, colors in enumerate(PIGMENTS.values()):
        row = slice(i * 32, (i + 1) * 32)
        a[row] = ramp(colors, (u[row] - 0.04) / 0.92)
    return a


def face():
    u, v = canvas(2048, 1024)
    lat, lon = np.pi * (v - 0.5), 2 * np.pi * (u - 0.5)
    x = np.abs(np.sin(lon)) ** 0.91 * np.cos(lat) ** 0.88
    y = np.sign(lat) * np.abs(np.sin(lat)) ** 0.88
    front = np.cos(lon)
    fur = ramp("b53225 e4451a f66519 ff8426 ffaa3c ffbc58", 0.5 + 0.52 * y + 0.14 * front)
    # Feathered white ruff, tapering toward the nape.
    a = np.arctan2(x, 0.08 - y)
    edge = -0.37 + 0.365 * np.exp(-np.square(x / 0.235)) + 0.23 * x**3
    edge += 0.014 * np.sin(12 * a) + 0.007 * np.cos(19 * a) - 0.28 * np.maximum(0, 0.44 - front)
    cream = mix("ffb56f", "fff1ce", 1.06 + 0.75 * y)
    fur = mix(fur, cream, 0.5 + (edge - y) * 155)
    # A narrow central blaze and darker markings around the eyes.
    fur = mix(fur, "fff0cc", 0.65 * np.exp(-((x / 0.115) ** 2 + ((y - 0.02) / 0.28) ** 2)))
    d = ((x - 0.432) / 0.32) ** 2 + ((y + 0.048) / 0.37) ** 2
    fur = mix(fur, "a02f25", 0.64 * np.exp(-(d**2)) * (front > 0))
    d = ((x - 0.625) / 0.18) ** 2 + ((y + 0.38) / 0.102) ** 2
    fur = mix(fur, "ff5943", 0.57 * np.exp(-d) * (front > 0))
    # Contact shadow beneath forehead goggles.
    d = ((x - 0.387) / 0.464) ** 2 + ((y - 0.74) / 0.48) ** 2
    fur = mix(fur, "972c20", 0.74 * np.exp(-(d**3)) * (front > 0))
    # Directional undercoat. Deterministic and continuous at the UV seam.
    flow = 1210 * x + 190 * np.sin(y * 3.3 + x * 1.8)
    return fur + (0.004 * np.sin(flow) * np.cos(62 * y + 19 * x))[..., None]


def eye():
    u, v = canvas(768, 768)
    x, y = 2 * u - 1, 2 * v - 1
    t = np.arctan2(y, x)
    d = np.hypot(x, y)
    paint = mix("ffedcd", "ffffff", v)
    r = np.hypot(x * 1.21, (y - 0.024) * 1.035)
    iris = ramp("fff38c 47ffd6 00cdbf 06889c 144065 251734 141329", v * 1.1)
    filaments = np.sin(69 * t + np.sin(12 * t)) + np.sin(109 * t + 1.1 * r) + np.sin(44 * t)
    iris += (0.036 * filaments * np.exp(-(((r - 0.78) / 0.19) ** 2)))[..., None]
    iris = mix(iris, "102339", (r - 0.865) * 12)
    iris = mix(iris, "141227", (0.615 - np.hypot(x * 1.44, y - 0.117)) * 120)
    paint = mix(paint, iris, (1 - r) * 190)
    paint = mix(paint, "150e24", ((d - 0.878 - y * 0.038) * 130))
    paint = mix(paint, "1e142a", (y - 0.08) * 0.59)
    paint = mix(paint, "49efff", 0.22 * np.exp(-(((y - 0.18 - 0.23 * x * x) / 0.045) ** 2)))
    for cx, cy, size, color in [
        (-0.297, 0.41, 0.205, "ffffff"),
        (0.327, -0.29, 0.082, "fffde4"),
        (-0.47, -0.40, 0.045, "ffffff"),
        (0.19, 0.01, 0.029, "ffffff"),
    ]:
        paint = mix(paint, color, (size - np.hypot(x - cx, y - cy)) * 280)
    # Four-point reflected star.
    star = np.sqrt(abs((x - 0.348) / 0.149)) + np.sqrt(abs((y - 0.39) / 0.197))
    return mix(paint, "fffff6", (1 - star) * 65)


def lens():
    u, v = canvas(512, 512)
    x, y = 2 * u - 1, 2 * v - 1
    r = np.hypot(x, y)
    glass = ramp("75ffed 13bdc1 077495 0a3a5c 121837 272444 494670", v + 0.08 * x)
    glass = mix(glass, "83ffff", 0.65 * np.exp(-(((r - 0.84) / 0.037) ** 2)) * (0.58 - y))
    glass = mix(glass, "030d2a", (r - 0.90) * 11)
    beam = x - 0.59 * y
    glass = mix(
        glass, "b6ffff", (0.20 * (abs(beam + 0.59) < 0.17) + 0.28 * (abs(beam + 0.31) < 0.049)) * (r < 0.94)
    )
    glass = mix(glass, "d7ffff", np.clip((y - 0.045 - 0.21 * x * x) * 55, 0, 1) * 0.10)
    glass = mix(glass, "efffff", (0.065 - abs(r - 0.762)) * 160 * (x < 0.08) * (y > 0.475))
    return mix(glass, "ffffff", (0.058 - np.hypot(x + 0.49, y - 0.37)) * 160)


def material(name, pixels, rough, metal=0, glow=0):
    img = bpy.data.images.new("Siro · " + name, width=pixels.shape[1], height=pixels.shape[0], alpha=False)
    img.colorspace_settings.name = "sRGB"
    rgba = np.ones((*pixels.shape[:2], 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(pixels, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    mat = bpy.data.materials.new("Siro · " + name)
    mat.use_nodes = True
    tree = mat.node_tree
    base = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    base.inputs["Roughness"].default_value = rough
    base.inputs["Metallic"].default_value = metal
    texture = tree.nodes.new("ShaderNodeTexImage")
    texture.location = (-420, 220)
    texture.image = img
    tree.links.new(texture.outputs[0], base.inputs["Base Color"])
    if glow:
        tree.links.new(texture.outputs[0], base.inputs["Emission Color"])
        base.inputs["Emission Strength"].default_value = glow
    return mat


def palette():
    cloth = material("Fur and hair", swatches(), 0.73)
    metals = cloth.copy()
    metals.name = "Siro · Brushed brass"
    bsdf = next(n for n in metals.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.32
    bsdf.inputs["Metallic"].default_value = 0.32
    shine = cloth.copy()
    shine.name = "Siro · Light"
    tree = shine.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    tree.links.new(
        next(n for n in tree.nodes if n.type == "TEX_IMAGE").outputs[0], bsdf.inputs["Emission Color"]
    )
    bsdf.inputs["Emission Strength"].default_value = 0.56
    return {
        "cloth": cloth,
        "metal": metals,
        "shine": shine,
        "head": material("Mask", face(), 0.81),
        "iris": material("Reflection", eye(), 0.58, 0, 0.20),
        "lens": material("Crystals", lens(), 0.29, 0.12, 0.12),
    }
