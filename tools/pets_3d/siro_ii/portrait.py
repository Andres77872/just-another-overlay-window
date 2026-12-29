"""Anatomical sections of the cranium, orbital rims, mouth, ears and swept guard hairs."""

from math import cos, exp, pi, sin, sqrt, tau

from .atelier import SIDES, Part, V, X, Y, Z, clamp, curve, pigment, sp, weights
from .pigments import BRASS, CREAM, GILT, HONEY, INK, ORANGE, PINK, PLUM, WHITE

LO = 0.976
HEIGHT = 0.56
EYE_X = 0.139
EYE_Y = 1.251
# From chin to crown. The jaw is narrow in profile and sweeps forward of the throat.
SECTIONS = [
    V(t)
    for t in [
        (0.017, 0.047, 0.078),
        (0.143, 0.15, 0.093),
        (0.203, 0.211, 0.061),
        (0.253, 0.213, 0.036),
        (0.3, 0.239, 0.015),
        (0.319, 0.25, -0.002),
        (0.314, 0.259, -0.012),
        (0.301, 0.264, -0.018),
        (0.295, 0.26, -0.023),
        (0.281, 0.248, -0.029),
        (0.243, 0.216, -0.031),
        (0.165, 0.145, -0.041),
        (0.007, 0.009, -0.048),
    ]
]


def section(y):
    return curve(SECTIONS, (y - LO) / HEIGHT)


def relief(x, y):
    x = abs(x)
    # Each form grows out of the same welded cage.
    bridge = 0.061 * exp(-((x / 0.076) ** 2) - ((y - 1.198) / 0.109) ** 2)
    muzzle = 0.106 * exp(-((x / 0.117) ** 2.48) - abs((y - 1.139) / 0.077) ** 2.3)
    pad = 0.036 * exp(-(((x - 0.058) / 0.048) ** 2) - ((y - 1.124) / 0.033) ** 2)
    chin = 0.08 * exp(-((x / 0.117) ** 2) - ((y - 1.057) / 0.044) ** 2)
    orbital = -0.034 * exp(-(((x - EYE_X) / 0.086) ** 2) - ((y - EYE_Y) / 0.084) ** 2)
    brow = 0.019 * exp(-(((x - 0.15) / 0.103) ** 2) - ((y - 1.33) / 0.045) ** 2)
    cheek = 0.024 * exp(-(((x - 0.207) / 0.083) ** 2) - ((y - 1.159) / 0.082) ** 2)
    return (
        (bridge + muzzle + pad + chin + orbital + brow + cheek)
        * clamp((y - LO) / 0.053)
        * clamp((LO + HEIGHT - y) / 0.03)
    )


def skin(x, y):
    w, d, c = section(y)
    a = max(0.0, 1 - (abs(x) / w) ** 2.2) ** (1 / 2.2)
    fur = c + d * a + relief(x, y) * min(1, 2.7 * a)
    # Keep the lower orbital rim independent of the slope of the muzzle.
    dx = abs(x) - EYE_X
    r = sqrt((dx / 0.082) ** 2 + ((y - EYE_Y - 0.125 * dx) / 0.080) ** 2)
    q = clamp((r - 0.98) / 0.48)
    basin = 0.234 - 0.465 * dx - 0.009 * dx * dx / 0.008 + 0.012 * exp(-(((r - 1.17) / 0.17) ** 2))
    return basin + (fur - basin) * q * q * (3 - 2 * q)


def skull():
    p = Part("Atlas 01 · Skull and Jaw", "Head", "fur")

    def shell(u, v):
        y = LO + HEIGHT * v
        w, d, c = section(y)
        t = (u - 0.5) * tau
        if v in (0, 1):
            return (0, y, c)
        x = w * sp(sin(t), 1 / 1.1)
        z = skin(x, y) if cos(t) > 0 else c - d * abs(cos(t)) ** 0.915
        return (x, y, z)

    p.surface(112, 74, shell, WHITE, mat="mask")
    # Triangular soft nose, central furrow, glossy ridge and nostrils.
    p.lathe(
        [
            (1.129, 0.005, 0.009, 0.392),
            (1.145, 0.034, 0.022, 0.402),
            (1.162, 0.045, 0.027, 0.399),
            (1.176, 0.041, 0.024, 0.39),
            (1.183, 0.016, 0.013, 0.383),
        ],
        "230e1c 271427 3a2031 342538",
        mat="satin",
        n=26,
    )
    p.pebble((-0.009, 1.171, 0.415), (0.015, 0.003, 0.003), "ac7783 dcb2ae", mat="satin", detail=(14, 6))
    for s, _ in SIDES:
        p.pebble((s * 0.023, 1.155, 0.423), (0.008, 0.004, 0.004), INK, mat="satin", detail=(12, 6))
        for x, y, r in [
            (0.061, 1.13, 0.004),
            (0.078, 1.121, 0.004),
            (0.046, 1.114, 0.003),
            (0.085, 1.139, 0.0032),
        ]:
            p.pebble((s * x, y, skin(x, y) + 0.001), (r, r, 0.7 * r), "a54124", detail=(9, 5))
        # A pair of tapered whiskers. Anchor the roots on the actual cheek.
        for j in range(3):
            y = 1.132 - j * 0.014
            z = skin(0.092, y)
            p.path(
                [
                    (s * 0.092, y, z - 0.002),
                    (s * 0.152, y + 0.001 - j * 0.01, z + 0.013),
                    (s * (0.21 - j * 0.016), y + 0.027 - 0.028 * j, z + 0.015),
                ],
                [0.0015, 0.0011, 0.0002],
                "9a4d38 eac6ac",
                mat="satin",
                n=5,
                m=8,
            )
    return p


def gaze():
    p = Part("Atlas 02 · Gesture", "Head")
    for s, side in SIDES:
        lid = "blink_" + side.lower()

        def point(x, y, close=0, tilt=0, lift=0, thick=0, wide=0, s=s):
            px = s * EYE_X + 0.081 * x
            py = EYE_Y + 0.011 * x * s + (0.077 * y * (1 - close + wide)) + x * s * tilt + lift
            py += close * (0.014 - 0.03 * x * x)
            bulge = 0.035 * max(0, 1 - x * x - y * y) ** 0.87 * (1 - close)
            return V((px, py, skin(px, py) + 0.006 + bulge + thick))

        def changed(x, y, d=0, lid=lid):
            shut = point(x, y, 0.996, thick=-0.0008)
            return {
                "blink": shut,
                lid: shut,
                "surprised": point(x, y, lift=0.006, thick=d, wide=0.087),
                "sad": point(x, y, tilt=-0.017, thick=d, wide=-0.125),
                "angry": point(x, y, tilt=0.023, thick=d, wide=-0.18),
                "relaxed": point(x, y, thick=d, wide=-0.32),
            }

        def disc(u, v):
            r = 1 - v
            return cos(tau * u) * r, sin(tau * u) * r

        def uv(u, v):
            x, y = disc(u, v)
            return 0.5 + 0.499 * x, 0.5 + 0.499 * y

        # Stow the back of each cornea inside the head rather than leaving a plate open.
        def eye(u, v, op=None):
            x, y = disc(u, abs(v * 2 - 1))
            dy = y * (1 if y < 0 else 1.05)
            if op == "uv":
                return uv(u, abs(2 * v - 1))
            if op == "morph":
                targets = changed(x, dy)
                if v < 0.5:
                    for k in targets:
                        targets[k] -= Z * ((0.5 - v) * 0.157)
                return targets
            return point(x, dy) - Z * (max(0, 0.5 - v) * 0.157)

        p.surface(
            52,
            22,
            eye,
            WHITE,
            mat="eyes",
            uv=lambda u, v: eye(u, v, "uv"),
            morph=lambda u, v, q: eye(u, v, "morph"),
        )
        # Sculpt a rounded upper lid, lower water line and carried outer corner.
        for top in (True, False):

            def strip(u, v, shapes=False, top=top, lid=lid, s=s):
                a = pi * (1 - v)
                x = cos(a)
                k = sin(a)
                y = k * (1.045 if top else -0.968)
                rad = (0.0035 + 0.0054 * k + 0.0017 * x * s if top else 0.0018 + 0.00115 * k) * min(
                    1, 6 * k + 0.00001
                )
                if v in (0, 1):
                    rad = 0
                offset = V((cos(a) * sin(tau * u), k * (1 if top else -1) * sin(tau * u), cos(tau * u))) * rad
                if shapes:
                    vals = changed(x, y, 0.003)
                    shut = point(x, 0, 1, thick=0.0035 if top else 0.001)
                    for key in vals:
                        if key in ("blink", lid):
                            vals[key] = shut + V(
                                (
                                    0,
                                    (0.006 if top else 0.002) * k * sin(u * tau),
                                    (0.004 if top else 0.002) * k * cos(u * tau),
                                )
                            )
                        else:
                            vals[key] += offset
                    return vals
                return point(x, y, thick=0.003) + offset

            p.surface(9, 34, strip, INK if top else PLUM, morph=lambda u, v, q: strip(u, v, True), flip=top)

        # Sweep expressive, slightly asymmetrical brows across the forehead.
        def eyebrow(u, v, q, s=s):
            return {
                name: V((q.x, q.y + h + (v - 0.5) * k, q.z + z))
                for name, h, k, z in [
                    ("surprised", 0.015, 0.004, 0),
                    ("angry", -0.034, 0.052, 0.001),
                    ("sad", -0.005, -0.041, 0.003),
                    ("happy", 0.004, 0.013, 0.001),
                    ("relaxed", -0.013, 0, 0.004),
                ]
            }

        coords = [(0.061, 1.338), (0.095, 1.357), (0.138, 1.367), (0.174, 1.354), (0.203, 1.336)]
        p.path(
            [(x * s, y + (0.005 if s < 0 else 0), skin(x, y) + 0.01) for x, y in coords],
            [0.001, 0.012, 0.014, 0.009, 0.0006],
            "57202a 45202a 81382a",
            depth=0.67,
            n=10,
            m=17,
            morph=eyebrow,
        )
    # Lip contour, inner lip, tongue and tooth line share a curved smile surface.
    states = {
        "basis": (0.061, 0.015, 0.019),
        "happy": (0.071, 0.053, 0.023),
        "sad": (0.042, 0.012, -0.012),
        "angry": (0.069, 0.016, -0.006),
        "surprised": (0.032, 0.063, 0.007),
        "relaxed": (0.055, 0.009, 0.016),
        "aa": (0.058, 0.06, 0.01),
        "ih": (0.075, 0.024, 0.012),
        "ou": (0.024, 0.036, 0),
        "ee": (0.071, 0.038, 0.015),
        "oh": (0.044, 0.053, 0.006),
    }
    for idx, c in enumerate([INK, "49152b 6a1d35 380f28", PINK, CREAM]):

        def mouth(u, v, state="basis", idx=idx):
            width, h, smile = states[state]
            x = -cos(pi * v)
            depth = sin(pi * v)
            around = sin(tau * u)
            mid = 0.50
            size = 0.5
            if idx == 1:
                x *= 0.917
                size = 0.418
            if idx == 2:
                x *= 0.73
                size = 0.162
                mid = 0.31
            if idx == 3:
                x *= 0.716
                size = 0.058
                mid = 0.835
            y = 1.094 + smile * x * x + h * ((mid + size * around - 0.5) * depth**1.3 - 0.39)
            y += 0.0027 * cos(2 * pi * x)
            px = x * width
            # Keep the lower lip proud through the entire opening arc.
            return (px, y, skin(px, y) + 0.0018 + 0.00105 * idx + 0.0015 * depth * cos(tau * u))

        p.surface(
            14,
            28,
            mouth,
            c,
            flip=True,
            paint=lambda u, v, q: 0.5 + 0.46 * sin(tau * u),
            morph=lambda u, v, q: {name: mouth(u, v, name) for name in states if name != "basis"},
        )
    return p


def lock(p, path, width, col, normal=Z, bone=None, depth=0.55, n=12, turn=0):
    # A swept lock with two ridges and a thin tip. The root is buried in the preceding mass.
    def fur(u, v, pt):
        f = sin(pi * v) ** 0.5
        return pt + normal * (0.075 * width * f * cos(3 * tau * u))

    p.path(
        path,
        [width * 0.42, width, width * 0.69, width * 0.036],
        col,
        bone,
        "fur",
        n=n,
        m=11,
        ref=normal,
        power=0.87,
        depth=depth,
        roll=lambda v: v * turn,
        modify=fur,
        paint=lambda u, v, q: clamp(0.09 + 0.73 * v + 0.18 * cos(tau * u) + 0.044 * cos(3 * tau * u)),
    )


def mane():
    p = Part("Atlas 03 · Collar and Neck", "Head", "fur")
    for s, _ in SIDES:
        # Long side locks curl from the cheekbone to behind the jaw. The silhouette
        # is staggered in depth so that the distal shapes remain readable in profile.
        for i, (h, tip, span, depth, shade, dx) in enumerate(
            [
                (1.27, 1.331, 0.345, 0.011, ORANGE, 0.045),
                (1.224, 1.274, 0.386, -0.023, ORANGE, 0.057),
                (1.176, 1.198, 0.401, 0.008, HONEY, 0.047),
                (1.137, 1.147, 0.393, -0.022, CREAM, 0.068),
                (1.104, 1.028, 0.337, -0.028, CREAM, 0.062),
                (1.076, 1.003, 0.269, -0.062, CREAM, 0.051),
            ]
        ):
            path = [
                (0.162 * s, h + 0.034, 0.063),
                (0.223 * s, h + 0.001, 0.132 - i * 0.005),
                ((span - 0.077) * s, h - 0.014, 0.122 - i * 0.007),
                (span * s, tip, depth),
            ]
            lock(p, path, dx, shade, normal=V((s * 0.55, 0, 0.84)), turn=0.26 * s, depth=1.25)
        for j, (t, y, length, high, color) in enumerate(
            [
                (0.145, 1.226, 0.086, -0.011, ORANGE),
                (0.163, 1.194, 0.077, 0.026, HONEY),
                (0.176, 1.141, 0.094, 0.008, CREAM),
                (0.164, 1.113, 0.082, -0.023, CREAM),
                (0.137, 1.087, 0.071, -0.036, CREAM),
            ]
        ):
            lock(
                p,
                [
                    (s * 0.151, y + 0.014, t - 0.052),
                    (s * 0.218, y - 0.003, t),
                    (s * (0.206 + length), y - 0.026, t - 0.029),
                    (s * (0.26 + length), y + high, t - 0.081),
                ],
                0.027 if j != 2 else 0.034,
                color,
                normal=V((0.56 * s, 0, 0.82)),
                depth=0.48,
                turn=-0.18 * s,
            )
        for j in range(10):
            # Lead the eye around the skull, descending in a chevron behind the ears.
            t = 1.43 + j * 0.178
            out = V((s * sin(t), 0, cos(t)))
            along = V((s * cos(t), 0, -sin(t)))
            shift = 0.02 * cos(j * 4.6)
            y = 1.365 + shift - 0.078 * (j % 2)
            r = 0.048 + 0.009 * cos(j * 11)
            foot = V((0, y, -0.023))
            end = foot + out * (0.273 + 0.046 * sin(t)) - 0.198 * Y + along * (0.092 + 0.045 * sin(t))
            lock(
                p,
                [
                    foot + 0.207 * out,
                    foot + 0.252 * out - 0.071 * Y,
                    foot + 0.293 * out - 0.138 * Y + 0.054 * along,
                    end,
                ],
                r * 1.51,
                "aa3e23 cc4a1b f36d1d f49130",
                normal=out,
                depth=0.54,
                turn=s * 0.26,
            )
            foot -= Y * (0.114 - 0.03 * (j % 2))
            lock(
                p,
                [
                    foot + 0.223 * out,
                    foot + 0.249 * out - 0.056 * Y,
                    foot + 0.265 * out - 0.119 * Y + along * 0.035,
                    foot + 0.21 * out - 0.192 * Y + 0.097 * along,
                ],
                r * 1.42,
                CREAM if j < 4 else HONEY,
                normal=out,
                depth=0.61,
                turn=-s * 0.39,
            )
        for j in range(5):
            t = 1.946 + j * 0.263
            out = V((s * sin(t), 0, cos(t)))
            root = V((0.009 * s, 1.476 + 0.013 * cos(j * 5), -0.034))
            lock(
                p,
                [
                    root + 0.112 * out,
                    root + 0.225 * out - 0.063 * Y,
                    root + 0.255 * out - 0.117 * Y,
                    root + 0.281 * out - 0.184 * Y + 0.027 * X * s,
                ],
                0.076,
                ORANGE,
                normal=out,
                depth=0.55,
            )
    lock(
        p,
        [(0, 1.287, -0.23), (0.008, 1.204, -0.285), (0.005, 1.138, -0.315), (-0.027, 1.036, -0.309)],
        0.08,
        HONEY,
        -Z,
    )
    # Windswept forelock with a broken silhouette.
    for i, (x, y, z, w) in enumerate(
        [
            (-0.156, 1.555, 0.086, 0.069),
            (-0.127, 1.606, 0.068, 0.074),
            (-0.042, 1.633, 0.014, 0.063),
            (0.07, 1.565, -0.03, 0.075),
            (0.139, 1.582, -0.099, 0.042),
        ]
    ):
        lock(
            p,
            [
                (x - 0.056, 1.402, z - 0.023),
                (x - 0.037, 1.494, z + 0.017),
                (x + 0.001, y - 0.044, z + 0.022),
                (x + 0.138, y, z - 0.084),
            ],
            w,
            HONEY if i in (1, 4) else ORANGE,
            depth=1.1,
            n=16,
            turn=0.37,
        )
    for j in range(3):
        lock(
            p,
            [
                (-0.068, 1.475, 0.147),
                (-0.043 + j * 0.024, 1.442, 0.185),
                (-0.009 + j * 0.023, 1.411, 0.216),
                (0.023 + j * 0.019, 1.363 + 0.017 * j, 0.27),
            ],
            0.033,
            ORANGE if j != 1 else HONEY,
            depth=0.62,
        )
    return p


def ears():
    p = Part("Atlas 04 · Ears", "Head", "fur")
    for s, side in SIDES:
        # Single uninterrupted cup: back, turned rim, recessed concha.
        base = V((s * 0.194, 1.345, -0.047))
        axis = V((s * (0.161 if s == 1 else 0.201), 0.468 if s == 1 else 0.43, -0.09 if s == 1 else -0.114))

        def ear(t, a, s=s, base=base, axis=axis):
            w = curve([0.088, 0.137, 0.139, 0.117, 0.093, 0.067, 0.044, 0.021, 0.003], t)
            x = sin(a)
            z = cos(a)
            d = w * 0.595 * z
            # Front rim bulges on both sides while the center sinks.
            if z > 0:
                d -= 0.085 * sin(pi * t) ** 0.69 * exp(-((x / 0.61) ** 4))
                d += 0.016 * exp(-(((abs(x) - 0.76) / 0.153) ** 2)) * sin(t * pi) ** 0.45
            return (
                base + axis * t + V((w * x + s * 0.021 * sin(t * pi), s * x * w * 0.22, d - 0.26 * s * x * w))
            )

        def color(u, v, q):
            t = (v * 42 - 1) / 40
            a = tau * u
            f = 0.26 + 0.49 * t + 0.24 * cos(a)
            main = pigment(ORANGE, f)
            inner = pigment("622235 9f3348 ed7662 f7b570", 1 - t)
            if cos(a) > 0:
                main = main.lerp(inner, clamp((0.682 - abs(sin(a))) * 23) * smoothstep(t))
            boundary = 0.70 + 0.045 * cos(a * 3)
            return main.lerp(pigment("5e2634 442137 211629", t), clamp((t - boundary) * 21))

        def shape(u, v, base=base, axis=axis):
            if v == 0 or v == 1:
                return base + axis * v
            return ear((v * 42 - 1) / 40, tau * u)

        p.surface(
            42,
            42,
            shape,
            WHITE,
            lambda u, v, q, side=side: weights(side + "Ear", side + "Tip", v * 2.48 - 0.954),
            paint=color,
        )
        for j in range(5):
            k = (j - 2) * 0.029
            x = s * (0.231 + k)
            y = 1.425 + (0.031 if j == 2 else 0)
            l = [0.105, 0.137, 0.129, 0.119, 0.082][j]
            z = -0.013 - k * 0.08
            lock(
                p,
                [
                    (x, y - 0.041, z - 0.013),
                    (x + 0.006 * s, y + 0.021, z + 0.024),
                    (x + s * 0.024, y + 0.069, z + 0.025),
                    (x + s * (0.07 + k * 0.34), y + l, z + 0.012),
                ],
                0.034 if j != 2 else 0.04,
                CREAM,
                depth=0.78,
                bone=side + "Ear",
                turn=0.54 * s,
            )
        if s == -1:
            for j in range(2):
                k = ear(0.478 + 0.079 * j, -pi / 2)
                p.hoop(k, (0.027, 0.041), 0.006, BRASS, side + "Tip", ax=(X, -Z, Y), n=26)
            k = ear(0.478, -pi / 2)
            p.path(
                [k - X * 0.021, k - X * 0.033 - Y * 0.027, k - X * 0.028 - Y * 0.058],
                0.003,
                GILT,
                side + "Tip",
                "metal",
                n=8,
            )
            p.rose(k - X * 0.028 - Y * 0.066, (0.020, 0.03, 0.009), GILT, side + "Tip")
    return p


def smoothstep(t):
    return min(1, max(0, (t - 0.045) * 19)) * min(1, max(0, (0.778 - t) * 24))
