"""Siro, the blue mail. All distances in metres."""

from math import cos, pi, sin, sqrt, tau

from forms import Mesh, V, X, Y, Z, blend, power, spline

SIDES = [(-1, "Right"), (1, "Left")]
TAIL = [
    (0, 0.406, -0.112),
    (0.12, 0.338, -0.284),
    (0.333, 0.315, -0.308),
    (0.548, 0.427, -0.272),
    (0.617, 0.633, -0.213),
    (0.578, 0.818, -0.155),
    (0.474, 0.968, -0.080),
]
RIBBON = [
    (-0.096, 0.756, -0.136),
    (-0.236, 0.715, -0.185),
    (-0.37, 0.59, -0.21),
    (-0.502, 0.567, -0.168),
    (-0.642, 0.609, -0.14),
]
HEAD = 1.135
EY = 1.111


def skin(x, y):
    span = max(0.001, 1 - abs((y - HEAD) / 0.334) ** (2 / 0.88)) ** 0.44
    return 0.311 * span * max(0.001, 1 - abs(x / (0.389 * span)) ** (2 / 0.91)) ** 0.455


def head():
    fox = Mesh("01 · Siro · Fur", "Head")

    def surface(u, v):
        lon, lat = tau * (u - 0.5), (pi - 0.001) * (v - 0.5)
        r = cos(lat) ** 0.88
        return (
            0.389 * power(sin(lon), 0.91) * r,
            HEAD + 0.334 * power(sin(lat), 0.88),
            0.311 * power(cos(lon), 0.91) * r,
        )

    fox.grid(96, 54, "head", surface)
    for s, side in SIDES:
        # Layered cheek tufts.
        for j, (x, y, h, z, r, c) in enumerate(
            [
                (0.466, 1.14, 1.031, 0.067, 0.080, "fox"),
                (0.451, 1.055, 0.975, 0.074, 0.080, "milk"),
                (0.394, 0.955, 0.922, 0.082, 0.063, "milk"),
            ]
        ):
            fox.sweep(
                [
                    (0.259 * s, h + 0.036, z),
                    (0.335 * s, h + 0.012, z + 0.02),
                    ((x - 0.052) * s, (h + y) / 2, z + 0.012),
                    (x * s, y, z - 0.017),
                ],
                [r * 0.72, r, r * 0.56, 0.001],
                c,
                depth=1.02,
                n=18,
            )
        # A hollow ear with a dark tip, raised orange rim, pink inner cup and ivory down.
        ear = side + "Ear"

        def w(v, *, ear=ear):
            return blend(ear, ear + "End", v * 2.2 - 0.77)

        def ear_shell(u, v, *, s=s):
            angle = tau * u
            t = v + 0.023 * sin(pi * v) * cos(3 * angle)
            width = spline([0.103, 0.144, 0.125, 0.092, 0.063, 0.031, 0.002], t)
            return V(
                (
                    s * (0.224 + 0.178 * t + 0.025 * sin(pi * t)) + width * sin(angle),
                    1.268 + 0.448 * t + 0.039 * s * sin(angle) * sin(t * pi),
                    -0.004 - 0.083 * t + width * 0.65 * cos(angle),
                )
            )

        fox.grid(
            40,
            26,
            lambda u, v: "tip" if v > 0.696 else "fox",
            ear_shell,
            w,
            lambda u, v: 0.04 + v * 0.81 + 0.18 * cos(tau * u),
        )
        for col, size, inset in [("tip", 1, 0.004), ("peach", 0.80, 0.009)]:

            def patch(u, v, *, size=size, inset=inset):
                t = 0.451 + (v - 0.5) * 0.713 * size
                bend = sin(pi * v) ** 0.60
                a = 0.158 * (2 * u - 1) * size * bend * (1.16 - 0.35 * v)
                return ear_shell(a, t) + Z * (inset + 0.013 * (2 * u - 1) ** 2)

            fox.grid(18, 22, col, patch, lambda v: w(0.16 + 0.58 * v), wrap=False)
        for j in range(3):
            x = (0.226 + 0.044 * j) * s
            fox.sweep(
                [
                    (x, 1.31, 0.073),
                    (x + s * 0.014, 1.371, 0.098),
                    (x + s * [0.052, 0.021, 0.047][j], [1.449, 1.493, 1.426][j], 0.069),
                ],
                [0.033, 0.032, 0.0005],
                "milk",
                ear,
                depth=0.62,
                n=14,
            )
        if s == 1:
            for j in range(2):
                fox.loop(
                    (s * (0.406 - 0.002 * j), 1.469 + 0.046 * j, -0.036),
                    (0.041, 0.062),
                    0.009,
                    "gold",
                    ear,
                    axes=(X, Z, -Y),
                    n=28,
                )
    # Swept fringe, following the line of the goggles.
    for x, h, k in [(-0.112, 1.547, -0.021), (-0.018, 1.579, 0.085), (0.105, 1.53, 0.201)]:
        fox.sweep(
            [(x - 0.05, 1.377, 0.033), (x, 1.471, 0.102), (k, h, -0.015)],
            [0.058, 0.063, 0.0007],
            "sun",
            depth=1.34,
            n=20,
        )
    # The rounded muzzle, with a heart-shaped nose.
    for s, _ in SIDES:
        fox.egg((s * 0.048, 1.017, 0.284), (0.093, 0.062, 0.058), "milk", n=26, m=16)
        for x, y in [(0.083, 1.035), (0.102, 1.016), (0.071, 1.011)]:
            z = 0.284 + 0.058 * sqrt(max(0, 1 - ((x - 0.048) / 0.093) ** 2 - ((y - 1.017) / 0.062) ** 2))
            fox.egg((s * x, y, z), (0.005, 0.004, 0.0035), "leather", n=9, m=6)
        for j in range(3):
            x, y = s * (0.218 + j * 0.025), 0.989 + 0.01 * j
            fox.sweep(
                [
                    (x - 0.007, y - 0.01, skin(x - 0.007, y - 0.01) + 0.003),
                    (x + 0.006, y + 0.007, skin(x + 0.006, y + 0.007) + 0.003),
                ],
                0.0033,
                "pink",
                n=7,
                m=2,
            )
    fox.sweep(
        [(0, 1.028, 0.346), (0, 1.046, 0.350), (0, 1.063, 0.344), (0, 1.07, 0.34)],
        [0.005, 0.032, 0.039, 0.013],
        "ink",
        depth=0.58,
        n=26,
    )
    fox.egg((-0.012, 1.06, 0.366), (0.011, 0.004, 0.002), "milk", n=12, m=6)
    return fox


def expressions():
    f = Mesh("02 · Siro · Expressions", "Head")
    for s, side in SIDES:
        # Curved patches follow the muzzle in profile, including the closed lids.
        def eye(x, y, blink=0, raise_lid=0, slant=0, dy=0, offset=0, *, s=s):
            px = s * 0.166 + x * 0.087
            py = EY + 0.012 * s * x + 0.098 * y * (1 - blink + raise_lid) + slant * s * x + dy
            py += blink * (-0.022 + 0.027 * (1 - x * x))
            return V((px, py, skin(px, py) + 0.009 + 0.025 * max(0, 1 - x * x - y * y) * (1 - blink) + offset))

        def masks(x, y, offset=0, *, side=side):
            def at(**kwargs):
                return eye(x, y, offset=offset, **kwargs)

            close = at(blink=0.998, dy=-0.0003)
            return {
                "blink": close,
                "blink_" + side.lower(): close,
                "happy": at(dy=0.002),
                "relaxed": at(raise_lid=-0.41, dy=-0.006),
                "angry": at(raise_lid=-0.17, slant=0.034),
                "sad": at(raise_lid=-0.08, slant=-0.026, dy=-0.008),
                "surprised": at(raise_lid=0.145, dy=0.009),
            }

        def disk(u, v):
            return (1 - 0.998 * v) * cos(tau * u), (1 - 0.998 * v) * sin(tau * u)

        f.grid(
            52,
            10,
            "iris",
            lambda u, v: eye(*disk(u, v)),
            texture=lambda u, v: tuple(0.5 + 0.5 * a for a in disk(u, v)),
            morph=lambda u, v, p: masks(*disk(u, v)),
        )

        def lid(u, v):
            t = pi * (1 - u)
            x, y = cos(t), sin(t)
            k = 0.010 + 0.013 * y
            return x * (1 + k * (v - 0.5) * 9), y - 0.043 + v * k * 10, 0.004

        def lash(u, v):
            x, y, z = lid(u, v)
            return eye(x, y, offset=z)

        def lash_morph(u, v, p, *, side=side):
            x, y, z = lid(u, v)
            result = masks(x, y, z)
            closed = eye(x, 0, blink=1, offset=0.006) + Y * (v - 0.5) * 0.015
            result.update({"blink": closed, "blink_" + side.lower(): closed})
            return result

        f.grid(32, 3, "ink", lash, morph=lash_morph, wrap=False)

        # Articulated eyebrows.
        def brow_morph(u, v, p):
            return {
                key: p + Y * (lift + tilt * (v - 0.5))
                for key, lift, tilt in [
                    ("angry", -0.035, 0.079),
                    ("sad", -0.006, -0.062),
                    ("surprised", 0.020, 0.009),
                    ("relaxed", -0.026, -0.005),
                    ("happy", 0.009, 0.006),
                ]
            }

        brow = []
        for x, y in [(0.103, 1.225), (0.144, 1.245), (0.186, 1.241), (0.214, 1.222)]:
            brow.append((s * x, y, skin(x, y) + 0.013))
        f.sweep(brow, [0.003, 0.013, 0.009, 0.0006], "tip", depth=0.62, n=9, m=15, morph=brow_morph)
    # A single parametric mouth. Lip, tongue and top teeth follow each morph.
    poses = {
        "neutral": (0.055, 0.022, 0.018),
        "happy": (0.074, 0.062, 0.031),
        "sad": (0.045, 0.009, -0.019),
        "angry": (0.053, 0.016, -0.011),
        "surprised": (0.029, 0.057, 0),
        "relaxed": (0.048, 0.007, 0.015),
        "aa": (0.049, 0.064, 0.004),
        "ih": (0.070, 0.019, 0.005),
        "ou": (0.018, 0.03, 0),
        "ee": (0.058, 0.040, 0.009),
        "oh": (0.032, 0.049, 0),
    }
    for part, shade in enumerate(["ink", "lip", "pink", "ivory"]):

        def mouth(u, v, name="neutral", *, part=part):
            w, h, smile = poses[name]
            k = u * 2 - 1
            if part == 1:
                k *= 0.90
                v = v * 0.78 + 0.11
            elif part == 2:
                k *= 0.70
                v = 0.11 + 0.32 * v * (1 - k * k * 2)
            elif part == 3:
                k *= 0.76
                v = 0.875 - (1 - v) * 0.142 * (1 - k * k * 1.5)
            x = w * k
            y = 0.988 + smile * k * k + 0.0017 * cos(pi * k * 2) + (v - 0.8) * h * max(0.01, 1 - k * k) ** 0.68
            z = 0.343 - 0.041 * (max(0, 0.993 - y) / 0.067) ** 1.22 - 0.009 * k * k + part * 0.0015
            return V((x, y, z))

        f.grid(
            26,
            5,
            shade,
            mouth,
            morph=lambda u, v, p: {key: mouth(u, v, key) for key in poses if key != "neutral"},
            wrap=False,
        )
    return f


def goggles():
    g = Mesh("03 · Siro · Pilot Goggles", "Head")

    # The leather band follows a sloped great circle, around the back of the head.
    def belt(u, v):
        t = tau * u
        h = 1.282 + 0.093 * cos(t) + 0.081 * (v - 0.5)
        r = max(0.01, 1 - abs((h - HEAD) / 0.334) ** (2 / 0.88)) ** 0.44
        return V(((0.389 * r + 0.012) * power(sin(t), 0.91), h, (0.311 * r + 0.013) * power(cos(t), 0.91)))

    g.grid(88, 10, "leather", belt)
    for v in [0.065, 0.935]:
        g.sweep([belt(i / 44, v) for i in range(45)], 0.005, "copper", m=88, n=7, up=Y)
    for s, _ in SIDES:
        n = V((s * 0.325, 0.498, 0.8)).normalized()
        a = Y.cross(n).normalized()
        b = n.cross(a)
        axes = a, b, n
        c = V((s * 0.152, 1.401, 0.207))

        def local(x, y, z, *, c=c, a=a, b=b, n=n):
            return c + a * x + b * y + n * z

        g.egg(c, (0.143, 0.141, 0.066), "boot", axes=axes, n=40, m=12, e=0.61)
        for rad, depth, r, col in [
            (0.133, 0.047, 0.015, "copper"),
            (0.126, 0.058, 0.012, "gold"),
            (0.110, 0.063, 0.009, "night"),
            (0.105, 0.068, 0.004, "lightgold"),
        ]:
            g.loop(local(0, 0, depth), (rad, rad), r, col, axes=axes, n=48)

        def disk(u, v):
            return cos(tau * u) * (1 - 0.999 * v), sin(tau * u) * (1 - 0.999 * v)

        g.grid(
            48,
            12,
            "lens",
            lambda u, v: local(*(p * 0.104 for p in disk(u, v)), 0.069 + 0.024 * (1 - (1 - v) ** 2)),
            texture=lambda u, v: tuple(0.5 + 0.498 * t for t in disk(u, v)),
        )
        for i in range(12):
            t = tau * i / 12
            g.egg(
                local(0.128 * cos(t), 0.128 * sin(t), 0.070),
                (0.0048, 0.0048, 0.0035),
                "lightgold" if i % 3 else "copper",
                axes=axes,
                n=8,
                m=5,
            )
        g.egg((s * 0.316, 1.319, 0.135), (0.034, 0.050, 0.025), "gold", e=0.53)
        g.egg((s * 0.329, 1.322, 0.151), (0.016, 0.024, 0.014), "boot")
        g.egg((s * 0.334, 1.325, 0.16), (0.010, 0.010, 0.008), "gold", n=12, m=8)
    g.sweep([(-0.051, 1.356, 0.283), (0, 1.38, 0.287), (0.051, 1.356, 0.283)], 0.016, "gold")
    return g


def coat():
    c = Mesh("04 · Siro · Uniform", "Chest")

    def body(v):
        return blend("Hips", "Spine", v * 3) if v < 0.333 else blend("Spine", "Chest", v * 2.3 - 0.77)

    c.egg((0, 0.381, 0), (0.178, 0.098, 0.123), "night", "Hips", e=0.76, n=30)
    c.sweep(
        [(0, y, 0) for y in [0.343, 0.368, 0.459, 0.559, 0.676, 0.731, 0.755]],
        [0.174, 0.197, 0.174, 0.154, 0.173, 0.142, 0.082],
        "blue",
        body,
        0.816,
        n=44,
        m=28,
        exponent=0.87,
    )
    # Piping, belt and buttons.
    for h, r, d, col in [
        (0.36, 0.192, 0.009, "gold"),
        (0.382, 0.197, 0.005, "aqua"),
        (0.461, 0.172, 0.011, "boot"),
        (0.493, 0.165, 0.009, "copper"),
    ]:
        c.loop((0, h, 0), (r, r * 0.816), d, col, body((h - 0.343) / 0.412), (X, -Z, Y), n=44, e=0.87)
    c.egg((0, 0.475, 0), (0.181, 0.024, 0.15), "leather", "Spine", e=0.37, n=32)
    c.egg((0, 0.475, 0.154), (0.042, 0.031, 0.011), "gold", "Spine", e=0.4)
    c.egg((0, 0.475, 0.166), (0.034, 0.022, 0.005), "night", "Spine", e=0.4)
    c.gem((0, 0.475, 0.174), (0.022, 0.021), 0.007, "lightgold", "Spine")
    for s, side in SIDES:
        c.sweep(
            [
                (s * 0.017, 0.365, 0.163),
                (s * 0.019, 0.44, 0.148),
                (s * 0.023, 0.535, 0.13),
                (s * 0.055, 0.64, 0.13),
                (s * 0.099, 0.698, 0.106),
            ],
            [0.005, 0.005, 0.006, 0.018, 0.024],
            "night",
            body,
            depth=0.57,
            n=10,
        )
        for i in range(3):
            y = 0.526 + i * 0.045
            c.egg(
                (s * (0.049 + i * 0.01), y, 0.127),
                (0.010, 0.010, 0.008),
                "gold",
                body(0.41 + 0.12 * i),
                n=12,
                m=7,
            )
        for i in range(3):
            x = s * (0.052 + 0.04 * i)
            c.gem((x, 0.415, [0.154, 0.142, 0.121][i]), (0.008, 0.017), 0.004, "jade", "Hips")
    # Cross-body mailbag with hand-stitched leather straps and wax seal.
    path = [
        (-0.122, 0.715, 0.116),
        (-0.079, 0.647, 0.139),
        (0.006, 0.564, 0.149),
        (0.109, 0.489, 0.128),
        (0.176, 0.454, 0.105),
    ]

    def strap(v):
        return blend("Chest", "Spine", v * 1.45)

    c.sweep(path, 0.026, "leather", strap, depth=0.31, n=12, m=24, exponent=0.49)
    for i in range(14):
        for s, _ in SIDES:
            c.egg(
                spline([V(p) for p in path], i / 15 + 0.05) + V((s * 0.011, s * 0.012, 0.0085)),
                (0.0024, 0.0024, 0.0017),
                "milk",
                strap(i / 15 + 0.05),
                n=6,
                m=4,
            )
    c.loop(
        (-0.025, 0.596, 0.157),
        (0.031, 0.024),
        0.004,
        "lightgold",
        strap(0.43),
        axes=(V((0.7, 0.714, 0)), V((-0.714, 0.7, 0)), Z),
        n=26,
        e=0.4,
    )
    c.egg((0.165, 0.411, 0.124), (0.084, 0.073, 0.043), "boot", "Hips", e=0.44)
    c.egg((0.165, 0.425, 0.15), (0.086, 0.046, 0.028), "leather", "Hips", e=0.4)
    for s, _ in SIDES:
        c.sweep([(0.165 + s * 0.073, 0.453, 0.179), (0.165, 0.408, 0.18)], 0.0027, "gold", "Hips", n=7, m=3)
    c.egg((0.165, 0.41, 0.182), (0.022, 0.022, 0.006), "red", "Hips")
    c.gem((0.165, 0.41, 0.19), (0.013, 0.014), 0.004, "gold", "Hips")
    # Rolled star chart and leather carrier seen from the back.
    c.egg((0, 0.59, -0.156), (0.144, 0.137, 0.069), "boot", e=0.44)
    c.egg((0, 0.606, -0.196), (0.145, 0.085, 0.044), "leather", e=0.46)
    c.sweep(
        [(-0.186, 0.697, -0.222), (0.186, 0.697, -0.222)],
        0.049,
        "milk",
        up=Y,
        shade=lambda u, v: 0.45 + 0.37 * cos(tau * u),
        n=24,
        m=5,
    )
    for s, _ in SIDES:
        c.loop((s * 0.186, 0.697, -0.222), (0.04, 0.04), 0.009, "gold", axes=(Y, Z, X))
        c.egg((s * 0.187, 0.697, -0.222), (0.006, 0.033, 0.033), "leather")
        c.loop((s * 0.108, 0.697, -0.222), (0.048, 0.048), 0.011, "boot", axes=(Y, Z, X))
        c.egg((s * 0.103, 0.596, -0.239), (0.018, 0.073, 0.009), "boot", e=0.53)
        c.egg((s * 0.103, 0.577, -0.249), (0.013, 0.013, 0.006), "gold")
    c.gem((0, 0.584, -0.244), (0.059, 0.063), 0.012, "gold", axes=(-X, Y, -Z), points=8, ratio=0.46)
    # Lapel pins and gold-thread topstitching.
    for s, _ in SIDES:
        for i in range(9):
            t = 0.21 + i * 0.13
            c.egg(
                (s * 0.19 * sin(t), 0.39, 0.157 * cos(t) + 0.002),
                (0.004, 0.002, 0.004),
                "lightgold",
                "Hips",
                n=6,
                m=4,
            )
        c.gem((s * 0.117, 0.637, 0.116), (0.014, 0.022), 0.005, "gold")
    return c


def limbs():
    p = Mesh("05 · Siro · Boots and Gloves", "Hips")
    for s, side in SIDES:
        thigh, knee, foot = (side + key for key in ["UpperLeg", "LowerLeg", "Foot"])
        x = s * 0.098
        p.sweep(
            [(x, y, 0) for y in [0.117, 0.198, 0.247, 0.305, 0.402]],
            [0.065, 0.071, 0.077, 0.084, 0.081],
            "night",
            lambda v, knee=knee, thigh=thigh: blend(knee, thigh, 4 * v - 1.52),
            depth=1.06,
            n=22,
        )
        # Rounded toe, outsole, leather spat and laces.
        for y, r, depth, col in [
            (0.031, 0.029, 0.151, "ink"),
            (0.055, 0.018, 0.154, "copper"),
            (0.086, 0.051, 0.148, "boot"),
        ]:
            p.egg((x, y, 0.043), (0.092, r, depth), col, foot, n=26, e=0.64)
        p.sweep(
            [(x, y, -0.009) for y in [0.072, 0.132, 0.203, 0.218]],
            [0.087, 0.086, 0.081, 0.089],
            "leather",
            knee,
            n=24,
        )
        p.loop((x, 0.205, -0.006), (0.085, 0.085), 0.015, "milk", knee, (X, -Z, Y))
        p.loop((x, 0.175, -0.006), (0.085, 0.085), 0.006, "gold", knee, (X, -Z, Y))
        p.egg((x, 0.147, 0.074), (0.048, 0.048, 0.024), "boot", knee, e=0.53)
        for j in range(3):
            for sign in [-1, 1]:
                y = 0.122 + j * 0.018
                p.sweep(
                    [(x - 0.038, y, 0.103), (x + 0.038, y + 0.015 * sign, 0.103)],
                    0.0036,
                    "gold",
                    knee,
                    n=6,
                    m=2,
                )
        p.egg((x + s * 0.085, 0.144, 0.019), (0.014, 0.03, 0.03), "gold", knee)
        p.egg((x + s * 0.096, 0.144, 0.019), (0.008, 0.018, 0.018), "jade", knee)
        arm, fore, hand = (side + key for key in ["UpperArm", "LowerArm", "Hand"])
        p.sweep(
            [(s * k, 0.699, 0) for k in [0.112, 0.18, 0.258, 0.32, 0.395, 0.43, 0.459]],
            [0.053, 0.076, 0.064, 0.06, 0.074, 0.07, 0.045],
            "blue",
            lambda v, arm=arm, fore=fore: blend(arm, fore, 5 * v - 1.95),
            n=24,
            m=28,
            shade=lambda u, v: 0.57 + 0.31 * cos(tau * u) - 0.12 * cos(tau * v * 3),
        )
        for dx, r, t, col in [
            (0.204, 0.074, 0.008, "gold"),
            (0.38, 0.074, 0.005, "jade"),
            (0.401, 0.074, 0.01, "night"),
            (0.426, 0.071, 0.013, "gold"),
            (0.447, 0.06, 0.013, "milk"),
        ]:
            p.loop((s * dx, 0.699, 0), (r, r), t, col, fore if dx > 0.3 else arm, axes=(Y, Z, X), n=24)
        p.egg((s * 0.488, 0.699, 0), (0.059, 0.042, 0.061), "boot", hand, e=0.77)
        p.egg((s * 0.490, 0.735, 0), (0.028, 0.009, 0.032), "copper", hand)
        p.gem((s * 0.49, 0.746, 0), (0.018, 0.024), 0.006, "gold", hand, (X, -Z, Y))
        p.egg((s * 0.493, 0.659, 0), (0.023, 0.005, 0.026), "peach", hand, n=12, m=6)
        for j, finger in enumerate(["Index", "Middle", "Ring", "Little"]):
            z = 0.043 - 0.029 * j
            length = [0.067, 0.071, 0.065, 0.052][j]
            names = [side + finger + b for b in ["Proximal", "Intermediate", "Distal"]]

            def finger_weights(t, *, names=names):
                return (
                    blend(names[0], names[1], t * 6 - 2) if t < 0.55 else blend(names[1], names[2], t * 6 - 3.4)
                )

            p.sweep(
                [
                    (s * (0.509 + length * k), 0.7 - 0.016 * k * k, z * (1 + 0.15 * k))
                    for k in [0, 0.4, 0.7, 0.91, 1]
                ],
                [0.016, 0.017, 0.016, 0.011, 0.001],
                "boot",
                finger_weights,
                depth=1.08,
                n=10,
                m=10,
            )
        p.sweep(
            [
                (s * 0.47, 0.7, 0.035),
                (s * 0.486, 0.694, 0.067),
                (s * 0.512, 0.682, 0.085),
                (s * 0.522, 0.675, 0.086),
            ],
            [0.023, 0.022, 0.018, 0.001],
            "boot",
            lambda v, side=side: blend(side + "ThumbProximal", side + "ThumbDistal", v * 3 - 1.1),
            n=12,
        )
    return p


def chain_weight(prefix, n, t):
    k = max(0.0, min(n - 0.0001, t * n))
    i = int(k)
    return blend(prefix + str(i), prefix + str(i + 1), k - i)


def wind():
    p = Mesh("06 · Siro · Wind", "Chest")
    # Rolled silk drapes. Raise the back edge, gather the front at the compass.
    for k, (r, y, h, d, col) in enumerate(
        [
            (0.165, 0.753, 0.057, 0.152, "jade"),
            (0.186, 0.789, 0.059, 0.171, "jade"),
            (0.191, 0.818, 0.034, 0.175, "aqua"),
        ]
    ):

        def roll(u, v, *, r=r, y=y, h=h, k=k, d=d):
            t = tau * u
            a = (v - 0.5) * (pi - 0.004)
            return (
                r * sin(t) * cos(a) ** 0.48,
                y + h * sin(a) - 0.035 * cos(t) + 0.018 * sin(t + k) * cos(t),
                d * cos(t) * cos(a) ** 0.48,
            )

        p.grid(48, 14, col, roll, shade=lambda u, v: 0.10 + 0.79 * v + 0.08 * sin(3 * tau * u))
    # Brass rose with long and short compass points on a lacquered backing.
    p.egg((0, 0.691, 0.177), (0.078, 0.078, 0.023), "boot")
    p.egg((0, 0.691, 0.192), (0.066, 0.066, 0.016), "night")
    p.loop((0, 0.691, 0.201), (0.067, 0.067), 0.008, "gold")
    p.gem((0, 0.691, 0.211), (0.053, 0.053), 0.007, "copper", phase=pi / 4)
    p.gem((0, 0.691, 0.218), (0.051, 0.067), 0.010, "lightgold")
    p.egg((0, 0.691, 0.226), (0.019, 0.019, 0.008), "mint", n=16, m=8)
    for i in range(12):
        a = tau * i / 12
        if i % 3:
            p.egg((0.053 * sin(a), 0.691 + 0.053 * cos(a), 0.212), (0.003, 0.003, 0.003), "spark", n=7, m=4)
    for k in [0, 1]:
        path = [
            (x + 0.093 * k * t / 4, y - 0.17 * k * (t / 4) ** 2, z - 0.085 * k * t / 4)
            for t, (x, y, z) in enumerate(RIBBON)
        ]

        def ribbon_color(u, v, *, k=k):
            if 0.84 < v < 0.88 or 0.92 < v < 0.94:
                return "ivory"
            if abs(sin(tau * u)) > 0.967:
                return "sun"
            return "jade" if not k else "blue"

        p.sweep(
            path,
            [0.036, 0.053, 0.051, 0.063, 0.079],
            ribbon_color,
            lambda t, k=k: chain_weight("Scarf" + str(k) + "_", 4, t),
            0.18,
            n=24,
            m=48,
            exponent=0.73,
            twist=lambda v: 0.47 * sin(5 * v),
            shade=lambda u, v: 0.54 + 0.27 * cos(tau * u) + 0.13 * cos(9 * v),
            warp=lambda u, v, q: q + X * (0.076 * (1 - abs(sin(tau * u))) * v**12),
        )

    def tail(t):
        return chain_weight("Plume", 6, t)

    def tail_color(u, v):
        border = 0.681
        return "milk" if v > border else ("sun" if v > border - 0.045 else "fox")

    p.sweep(
        TAIL,
        [0.057, 0.094, 0.136, 0.169, 0.159, 0.093, 0.0007],
        tail_color,
        tail,
        depth=0.87,
        n=48,
        m=72,
        shade=lambda u, v: 0.095 + 0.71 * v + 0.105 * cos(tau * u),
        warp=lambda u, v, q: (
            q
            + Z * (0.004 * sin(tau * u * 12 + v * 6) * sin(v * pi))
            + (V(TAIL[5]) - V(TAIL[3]))
            * ((0.091 * sin(6 * tau * u) + 0.044 * sin(3 * tau * u)) * max(0, 1 - abs(v - 0.655) * 5) ** 2)
        ),
    )
    for j in range(3):
        p.sweep(
            [
                (0.585, 0.66 + j * 0.046, -0.168),
                (0.667 - j * 0.018, 0.755 + j * 0.052, -0.15),
                (0.689 - j * 0.048, 0.866 + j * 0.055, -0.142),
            ],
            [0.072, 0.059, 0.001],
            "milk",
            lambda t, j=j: tail(0.664 + 0.14 * t + 0.033 * j),
            depth=0.77,
            n=16,
        )
    return p


def star():
    """A little star with its own joint, spun independently from the orbit."""
    p = Mesh("07 · Siro · Lucero", "Lucero")
    c = V((-0.556, 1.024, 0.193))
    p.gem(c, (0.080, 0.111), 0.029, "gold")
    p.gem(c + Z * 0.022, (0.051, 0.083), 0.023, "spark")
    p.egg(c + Z * 0.045, (0.019, 0.022, 0.012), "aqua", n=12, m=9)
    a = V((0.906, 0.423, 0))
    b = V((-0.175, 0.374, 0.91)).normalized()
    p.loop(c, (0.119, 0.079), 0.0044, "lightgold", "Orbit", (a, b, a.cross(b)), n=52)
    p.egg(c - 0.119 * a, (0.016, 0.016, 0.016), "mint", "Orbit", n=12, m=8)
    for x, y, r in [(-0.091, 0.071, 0.017), (0.069, -0.086, 0.018), (-0.040, -0.146, 0.009)]:
        p.gem(c + V((x, y, 0.011)), (r, r * 1.58), r * 0.4, "spark", "Orbit")
    return p


def mail():
    """A folded airmail envelope stowed inside the coat in the bind pose."""
    f = Mesh("08 · Siro · Mail", "Letter")
    c = V((0, 0.579, 0))
    f.egg(c, (0.093, 0.061, 0.006), "copper", e=0.19, n=28, m=18)
    f.egg(c + Z * 0.003, (0.09, 0.058, 0.006), "ivory", e=0.2, n=28, m=18)
    for s, _ in SIDES:
        for h in [-1, 1]:
            f.sweep(
                [c + V((s * 0.087, 0.054 * h, 0.009)), c + V((0, -0.008, 0.010))],
                0.0015,
                "copper" if h == 1 else "gold",
                n=7,
                m=4,
            )
        for i in range(6):
            x = s * (0.011 + i * 0.013)
            for y in [-0.051, 0.05]:
                f.sweep(
                    [c + V((x - 0.002, y - 0.003, 0.009)), c + V((x + 0.002, y + 0.003, 0.009))],
                    0.0022,
                    "red" if i % 2 else "blue",
                    n=6,
                    m=2,
                )
    f.egg(c + V((0, -0.007, 0.011)), (0.022, 0.022, 0.004), "red")
    f.loop(c + V((0, -0.007, 0.015)), (0.017, 0.017), 0.0018, "pink", n=18, m=6)
    f.gem(c + V((0, -0.007, 0.016)), (0.012, 0.014), 0.003, "lightgold")
    return f
