"""Flight coat, leatherwork, articulated gloves, riding breeches and hobnailed boots."""

from math import cos, pi, sin, tau

from .atelier import (
    FRONT,
    SIDES,
    TOP,
    Part,
    V,
    X,
    Y,
    Z,
    clamp,
    curve,
    facing,
    sp,
    weights,
)
from .pigments import (
    BOOT,
    BRASS,
    BRONZE,
    CREAM,
    GILT,
    ICE,
    MARINE,
    NIGHT,
    PATINA,
    PLUM,
    RUSSET,
    SADDLE,
    TEAL,
)
from .rig import SH, digit


def corset(u, v, p):
    if p.y < 0.665:
        return weights("Hips", "Spine", (p.y - 0.55) / 0.115)
    if p.y < 0.788:
        return weights("Spine", "Chest", (p.y - 0.665) / 0.123)
    return weights("Chest", "UpperChest", (p.y - 0.788) / 0.09)


def stitched(part, path, bone, spacing, col="e9b372", r=0.0017):
    pts = list(map(V, path))
    for i in range(spacing):
        a = curve(pts, (i + 0.15) / spacing)
        b = curve(pts, (i + 0.76) / spacing)
        if (b - a).length > 1e-5:
            part.path(
                [a, b], r, col, bone, "satin", n=5, m=1, ref=Y if abs((b - a).normalized().y) < 0.9 else Z
            )


def disc(part, pos, rad, bone, ax=FRONT):
    c = V(pos)
    a, b, d = ax
    part.pebble(
        c, (rad * 1.08, rad * 1.08, rad * 0.29), BRONZE, bone, "metal", ax=ax, power=0.58, detail=(26, 10)
    )
    part.pebble(c + d * 0.23 * rad, (rad, rad, rad * 0.1), NIGHT, bone, "satin", ax=ax, detail=(26, 8))
    for r, tint in [(0.97, BRASS), (0.88, GILT), (0.62, PATINA)]:
        part.hoop(
            c + d * 0.31 * rad,
            (rad * r, rad * r),
            rad * (0.066 if r > 0.89 else 0.035),
            tint,
            bone,
            ax=ax,
            n=28,
            m=6,
        )
    center = c + d * 0.376 * rad
    for i in range(12):
        turn = i * tau / 12
        line = a * cos(turn) + b * sin(turn)
        part.path(
            [center + line * (0.70 * rad), center + line * (0.84 * rad)],
            rad * 0.023,
            GILT,
            bone,
            "metal",
            n=5,
            m=1,
            ref=d,
        )
    part.rose(center, (rad * 0.71, rad * 0.71, rad * 0.065), BRASS, bone, ax=ax, phase=pi / 4, notch=0.25)
    part.rose(center + d * rad * 0.06, (rad * 0.76, rad * 0.9, rad * 0.108), GILT, bone, ax=ax, notch=0.23)
    part.pin(center + d * rad * 0.14, rad * 0.17, ICE, bone, ax=ax)


def coat():
    p = Part("Atlas 06 · Flight coat", "Chest", "tweed")
    p.pebble((0, 0.467, -0.004), (0.182, 0.107, 0.124), NIGHT, "Hips", power=0.81, detail=(24, 14))

    def folds(u, v, q):
        a = tau * u
        fall = max(0, 1 - v * 3)
        offset = (0.016 * sin(a * 10 + v * 4) + 0.006 * cos(a * 13)) * fall
        q.x += offset * sin(a)
        q.z += offset * cos(a)
        q.y -= (0.053 - 0.054 * cos(a) + 0.012 * cos(4 * a) - 0.046 * max(0, cos(2 * a)) ** 6) * fall
        q.y += 0.005 * sin(a * 5 + v * 14) * sin(pi * v)
        return q

    p.lathe(
        [
            (0.455, 0.20, 0.136, 0.003),
            (0.458, 0.213, 0.148, 0),
            (0.49, 0.204, 0.15, 0.002),
            (0.554, 0.17, 0.125, 0),
            (0.601, 0.162, 0.127, 0),
            (0.636, 0.161, 0.13, 0),
            (0.685, 0.169, 0.129, 0.002),
            (0.78, 0.179, 0.142, 0.005),
            (0.827, 0.186, 0.14, 0),
            (0.868, 0.157, 0.116, 0),
            (0.917, 0.094, 0.087, 0),
        ],
        "101933 1e3055 1d365d 245377 32778b",
        corset,
        n=72,
        power=0.89,
        warp=folds,
        paint=lambda u, v, q: clamp(v * 0.77 + 0.11 + 0.065 * sin(tau * u * 12 + v * 13)),
    )
    for s, _ in SIDES:
        # Shaped lapel with a bevel and narrow edge woven into the surface.
        path = [
            (0.014 * s, 0.592, 0.133),
            (0.024 * s, 0.671, 0.138),
            (0.049 * s, 0.744, 0.142),
            (0.093 * s, 0.798, 0.132),
            (0.13 * s, 0.856, 0.086),
        ]
        p.path(path, [0.008, 0.012, 0.031, 0.046, 0.025], NIGHT, corset, depth=0.306, n=12, power=0.67)
        edge = [
            (0.009 * s, 0.607, 0.143),
            (0.014 * s, 0.674, 0.151),
            (0.027 * s, 0.74, 0.156),
            (0.062 * s, 0.798, 0.152),
            (0.101 * s, 0.847, 0.112),
        ]
        p.path(edge, 0.0044, BRASS, corset, "metal", n=7)
        # Double rows of toggles and their cord loops.
        for i in range(3):
            y = 0.628 + 0.049 * i
            x = 0.033 + i * 0.008
            z = 0.139 + 0.006 * i
            p.path(
                [(0, y - 0.006, z), (0.025 * s, y, z + 0.004), (s * x, y, z + 0.005)],
                0.0033,
                RUSSET,
                corset,
                "hide",
                n=7,
            )
            p.pin((s * x, y, z + 0.006), 0.0105, GILT, corset)
            p.pin((s * x, y, z + 0.013), 0.004, BRONZE, corset)
        for i in range(3):
            p.rose(
                (s * (0.062 + i * 0.044), 0.505 - i * 0.006, 0.15 - 0.015 * i),
                (0.009, 0.017, 0.004),
                GILT if i == 0 else TEAL,
                "Hips",
                ax=facing((s * i * 0.25, 0, 1)),
            )
        # A slightly convex storm pocket.
        a = facing((s * 0.71, 0, 0.71))
        p.pebble((s * 0.135, 0.641, 0.092), (0.048, 0.059, 0.01), MARINE, corset, ax=a, power=0.43)
        p.path(
            [(s * 0.097, 0.66, 0.132), (s * 0.126, 0.65, 0.113), (s * 0.161, 0.67, 0.08)],
            0.006,
            BOOT,
            corset,
            "hide",
        )
        p.pin((s * 0.139, 0.65, 0.106), 0.009, GILT, corset, ax=a)
    for j, (v, w, col) in enumerate([(0.02, 0.005, GILT), (0.046, 0.013, TEAL), (0.085, 0.003, BRASS)]):

        def hem(u, t, v=v, w=w):
            a = tau * t
            q = V((0.216 * sp(sin(a), 0.89), 0.448 + v * 0.415 + w * sin(tau * u), 0.154 * sp(cos(a), 0.89)))
            return folds(t, v, q) + V((sin(a), 0, cos(a))) * (0.004 * cos(tau * u))

        p.surface(
            7,
            88,
            hem,
            col,
            "Hips",
            "metal" if j != 1 else "tweed",
            flip=True,
            loop=True,
            paint=lambda u, v, q: 0.44 + 0.33 * cos(tau * u) + 0.19 * sin(tau * u),
        )
    # Wide harness belt and a pierced double frame buckle.
    p.pebble((0, 0.563, 0), (0.188, 0.035, 0.15), SADDLE, corset, "hide", detail=(44, 12), power=0.38)
    for y in [0.535, 0.59]:
        p.hoop((0, y, 0), (0.183, 0.146), 0.006, BRONZE, corset, ax=TOP, n=48, power=0.51)
    p.pebble((0, 0.562, 0.152), (0.064, 0.04, 0.012), BOOT, corset, "hide", power=0.36)
    p.hoop((0, 0.563, 0.164), (0.057, 0.033), 0.006, GILT, corset, power=0.33)
    p.hoop((0, 0.563, 0.171), (0.044, 0.022), 0.0026, BRASS, corset, power=0.45, m=6)
    p.path([(-0.056, 0.562, 0.17), (-0.004, 0.562, 0.177)], 0.0038, GILT, corset, "metal")
    p.rose((0, 0.563, 0.176), (0.019, 0.023, 0.005), GILT, corset)
    for s, _ in SIDES:
        p.pebble((s * 0.093, 0.562, 0.142), (0.011, 0.041, 0.012), RUSSET, corset, "hide", power=0.52)
    return p


def sleeves():
    p = Part("Atlas 07 · Sleeves, watch, and mittens", "UpperChest", "tweed")
    for s, side in SIDES:
        arm, fore, hand = [side + key for key in ["UpperArm", "LowerArm", "Hand"]]
        pts = [
            (s * dx, SH, 0)
            for dx in [0.114, 0.159, 0.206, 0.24, 0.297, 0.329, 0.364, 0.392, 0.436, 0.489, 0.51, 0.53]
        ]

        def elbow(u, v, q, arm=arm, fore=fore):
            return weights(arm, fore, (abs(q.x) - 0.317) / 0.093)

        def crease(u, v, q):
            w = 0.004 * sin(6 * pi * u + 3 * v) + 0.003 * sin(9 * v * pi) * sin(2 * tau * u)
            return q + V((0, w * sin(tau * u), w * cos(tau * u)))

        p.path(
            pts,
            [0.051, 0.078, 0.087, 0.085, 0.07, 0.076, 0.065, 0.08, 0.078, 0.07, 0.067, 0.052],
            MARINE,
            elbow,
            n=24,
            m=34,
            modify=crease,
            paint=lambda u, v, q: 0.31 + 0.41 * sin(v * pi) + 0.09 * sin(u * tau * 6 + v),
        )
        pa = (Y, Z, X)
        for dx, r, t, col, mt, bone in [
            (0.238, 0.084, 0.008, TEAL, "tweed", arm),
            (0.253, 0.083, 0.004, BRASS, "metal", arm),
            (0.321, 0.075, 0.004, NIGHT, "tweed", arm),
            (0.399, 0.08, 0.005, NIGHT, "tweed", fore),
            (0.47, 0.077, 0.008, TEAL, "tweed", fore),
            (0.518, 0.07, 0.006, BRASS, "metal", fore),
            (0.548, 0.068, 0.012, CREAM, "fur", fore),
        ]:
            p.hoop((s * dx, SH, 0), (r, r), t, col, bone, mt, ax=pa, n=24, m=6)
        p.pebble(
            (s * 0.509, SH, 0), (0.039, 0.075, 0.075), BOOT, fore, "hide", ax=FRONT, power=0.43, detail=(20, 12)
        )
        p.pebble((s * 0.196, SH + 0.058, 0), (0.075, 0.041, 0.094), NIGHT, arm, power=0.77, detail=(20, 12))
        p.hoop((s * 0.192, SH + 0.054, 0), (0.075, 0.096), 0.005, BRASS, arm, ax=TOP, n=26)
        p.rose((s * 0.202, SH + 0.099, 0), (0.036, 0.05, 0.009), GILT, arm, ax=TOP)
        # Insignia at the outer cuff, watch on the left glove.
        if s == 1:
            disc(p, (s * 0.505, SH + 0.073, 0), 0.043, fore, TOP)
        else:
            p.pebble((s * 0.505, SH + 0.074, 0), (0.028, 0.011, 0.053), RUSSET, fore, "hide", power=0.4)
            p.hoop((s * 0.505, SH + 0.086, 0), (0.023, 0.036), 0.005, BRASS, fore, ax=TOP, power=0.4, n=22)
        p.pebble((s * 0.597, SH, 0), (0.072, 0.042, 0.061), BOOT, hand, "hide", power=0.77, detail=(20, 12))
        p.pebble((s * 0.601, SH + 0.033, 0), (0.041, 0.013, 0.048), SADDLE, hand, "hide", power=0.61)
        p.pebble((s * 0.608, SH - 0.036, 0), (0.027, 0.007, 0.029), PLUM, hand, "hide")
        p.rose((s * 0.604, SH + 0.048, 0), (0.023, 0.029, 0.005), BRASS, hand, ax=TOP)
        for j, finger in enumerate(("Index", "Middle", "Ring", "Little", "Thumb")):
            points = list(map(V, digit(s, j)))
            pieces = ("Metacarpal", "Proximal", "Distal") if j == 4 else ("Proximal", "Intermediate", "Distal")
            names = [side + finger + k for k in pieces]

            def flex(u, v, q, names=names):
                if v < 0.54:
                    return weights(names[0], names[1], (v - 0.221) * 5)
                return weights(names[1], names[2], (v - 0.55) * 5)

            w = 0.021 if j == 4 else (0.0152 if j == 3 else 0.0178)
            p.path(
                points,
                [w, w * 0.95, w * 0.86, w * 0.289],
                "251727 622f31 a7502d cf7442",
                flex,
                "hide",
                n=11,
                m=12,
                depth=1.03,
            )
            p.pebble(
                points[-1].lerp(points[-2], 0.36),
                (w * 0.81, w * 0.76, w * 0.83),
                "9a462c fda451 ffda87",
                names[-1],
                "fur",
                detail=(10, 6),
            )
            if j != 4:
                p.hoop(points[1], (w * 0.97, w * 0.97), 0.0017, BRONZE, names[1], ax=pa, n=12, m=5)
        # Split gauntlet side panel and diagonal stitches.
        for sign in (-1, 1):
            k = V((s * 0.503, SH, sign * 0.073))
            ax = (X * sign, Y, Z * sign)
            p.hoop(k, (0.018, 0.027), 0.0027, BRASS, fore, ax=ax, n=16, m=5, power=0.54)
            p.rose(k + Z * 0.006 * sign, (0.012, 0.019, 0.003), GILT, fore, ax=ax)
        for j in range(2):
            p.hoop(
                (s * (0.268 + 0.013 * j), SH, 0),
                (0.077 - 0.001 * j, 0.077 - 0.001 * j),
                0.0033,
                BRASS,
                arm,
                ax=pa,
                n=24,
                m=6,
            )
    return p


def boots():
    p = Part("Atlas 08 · Gaiters and boots", "Hips", "hide")
    for s, side in SIDES:
        x = 0.102 * s
        thigh, knee, foot, toe = [side + k for k in ("UpperLeg", "LowerLeg", "Foot", "Toes")]
        p.path(
            [
                (x, y, z)
                for y, z in [
                    (0.139, 0),
                    (0.24, 0),
                    (0.286, 0.01),
                    (0.313, 0.005),
                    (0.348, 0),
                    (0.383, 0),
                    (0.438, 0),
                    (0.518, 0),
                ]
            ],
            [0.063, 0.069, 0.073, 0.07, 0.082, 0.081, 0.091, 0.086],
            NIGHT,
            lambda u, v, q, knee=knee, thigh=thigh: weights(knee, thigh, (q.y - 0.277) / 0.071),
            "tweed",
            n=24,
            depth=1.12,
        )
        p.pebble((x, 0.319, 0.077), (0.058, 0.048, 0.015), SADDLE, knee, power=0.61)
        p.hoop((x, 0.319, 0.089), (0.045, 0.037), 0.0026, BRONZE, knee, n=22, m=5, power=0.71)
        p.rose((x, 0.319, 0.093), (0.014, 0.02, 0.003), BRASS, knee)
        for sign in (-1, 1):
            p.pin((x + sign * 0.035, 0.319, 0.092), 0.005, GILT, knee)
        p.path(
            [(x, y, -0.004) for y in (0.061, 0.118, 0.171, 0.2, 0.229, 0.267)],
            [0.086, 0.088, 0.076, 0.08, 0.085, 0.087],
            SADDLE,
            knee,
            n=24,
        )
        for y, r, sz, col, mat in [
            (0.218, 0.084, 0.012, BOOT, "hide"),
            (0.246, 0.09, 0.006, BRASS, "metal"),
            (0.263, 0.086, 0.017, CREAM, "fur"),
        ]:
            p.hoop((x, y, -0.004), (r, r), sz, col, knee, mat, ax=TOP, n=26)

        # Toe flex affects the upper, welt and outsole together.
        def shift(u, v, q, foot=foot, toe=toe):
            return weights(foot, toe, (q.z - 0.096) / 0.061)

        for y, z, r, width, length, col in [
            (0.021, 0.047, 0.021, 0.094, 0.155, PLUM),
            (0.046, 0.047, 0.011, 0.096, 0.156, BRONZE),
            (0.075, 0.05, 0.042, 0.092, 0.146, BOOT),
            (0.093, 0.016, 0.057, 0.089, 0.118, SADDLE),
        ]:
            p.pebble((x, y, z), (width, r, length), col, shift, power=0.642, detail=(28, 12))
        p.pebble((x, 0.098, 0.124), (0.09, 0.044, 0.076), BOOT, shift, power=0.76)
        p.hoop((x, 0.05, 0.047), (0.094, 0.152), 0.0048, RUSSET, shift, "hide", ax=TOP, power=0.67)
        for j in range(7):
            p.pebble(
                (x, 0.011, -0.071 + 0.039 * j),
                (0.071 if j not in (0, 6) else 0.057, 0.011, 0.012),
                "1b1423",
                shift,
                power=0.48,
                detail=(10, 6),
            )
        p.pebble((x, 0.188, 0.081), (0.047, 0.062, 0.017), RUSSET, knee, power=0.49)
        for j in range(4):
            y = 0.145 + j * 0.022
            for k in [-1, 1]:
                p.pin((x + 0.04 * k, y, 0.099), 0.007, BRASS, knee)
                if j < 3:
                    p.path(
                        [
                            (x + 0.039 * k, y, 0.102),
                            (x, y + 0.012, 0.113 + 0.003 * k),
                            (x - 0.039 * k, y + 0.022, 0.102),
                        ],
                        0.0038,
                        CREAM,
                        knee,
                        "tweed",
                        n=6,
                        m=4,
                    )
        ax = (Z * (-s), Y, X * s)
        c = V((x + s * 0.085, 0.209, -0.006))
        p.pebble(c, (0.039, 0.038, 0.013), BOOT, knee, ax=ax)
        p.hoop(c + ax[2] * 0.012, (0.03, 0.03), 0.005, BRASS, knee, ax=ax, n=22, m=6)
        p.rose(c + ax[2] * 0.019, (0.022, 0.025, 0.006), GILT, knee, ax=ax)
        for j in [-1, 1]:
            stitched(
                p,
                [
                    (x + j * 0.045, 0.092, -0.091),
                    (x + j * 0.083, 0.079, -0.025),
                    (x + j * 0.082, 0.081, 0.092),
                    (x + j * 0.076, 0.09, 0.146),
                    (x + j * 0.031, 0.1, 0.19),
                ],
                foot,
                17,
                r=0.0015,
            )
        p.pebble((x, 0.174, -0.091), (0.025, 0.049, 0.008), SADDLE, knee, power=0.48)
        p.hoop((x, 0.184, -0.102), (0.018, 0.025), 0.003, BRASS, knee, ax=(-X, Y, -Z), n=20, m=6, power=0.58)
        p.pin((x, 0.181, -0.103), 0.008, GILT, knee, ax=(-X, Y, -Z))
        p.path([(x, 0.116, -0.1), (x, 0.178, -0.085), (x, 0.242, -0.093)], 0.008, RUSSET, knee, "hide", n=8)
    return p
