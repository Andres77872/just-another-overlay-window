"""Equipment, astral companion, courier's dispatch and wind-swept secondary masses."""

from math import cos, pi, sin, tau

from .atelier import (
    SIDES,
    Part,
    V,
    X,
    Y,
    Z,
    clamp,
    curve,
    pigment,
    rgb,
    sp,
    weights,
)
from .flight import wing
from .habits import corset, disc, stitched
from .pigments import (
    BOOT,
    BRASS,
    BRONZE,
    CORAL,
    CREAM,
    GILT,
    GLOW,
    HONEY,
    ICE,
    MARINE,
    ORANGE,
    PATINA,
    RUSSET,
    SADDLE,
    TEAL,
)
from .portrait import lock
from .rig import BRUSH, MAIL, SCARF, STAR

BACK = (-X, Y, -Z)


def pack():
    p = Part("Atlas 09 · Navigator’s backpack", "Chest", "hide")
    p.pebble((0, 0.72, -0.18), (0.174, 0.15, 0.083), BOOT, power=0.39, detail=(28, 16))
    p.pebble((0, 0.729, -0.209), (0.163, 0.145, 0.078), SADDLE, power=0.41, detail=(28, 16))
    p.hoop((0, 0.73, -0.267), (0.153, 0.129), 0.006, BRONZE, ax=BACK, n=38, power=0.36)
    p.pebble((0, 0.769, -0.252), (0.166, 0.089, 0.05), RUSSET, power=0.38, detail=(28, 12))
    p.hoop((0, 0.767, -0.288), (0.152, 0.075), 0.0046, SADDLE, mat="hide", ax=BACK, n=36, power=0.38)
    for s, _ in SIDES:
        # Leather yokes pass over each shoulder and disappear into the waist belt.
        straps = [
            (0.136 * s, 0.56, 0.112),
            (0.116 * s, 0.692, 0.116),
            (0.118 * s, 0.79, 0.129),
            (0.121 * s, 0.877, 0.081),
            (0.123 * s, 0.911, -0.01),
            (0.127 * s, 0.876, -0.121),
            (0.12 * s, 0.817, -0.235),
        ]
        p.path(straps, 0.026, SADDLE, corset, n=12, m=30, depth=0.42, ref=X, power=0.53, roll=lambda v: pi / 2)
        p.hoop((s * 0.12, 0.732, 0.128), (0.031, 0.022), 0.004, GILT, corset, power=0.42, n=18, m=6)
        p.pin((s * 0.12, 0.707, 0.13), 0.007, BRASS, corset)
        p.path(
            [(s * 0.124, 0.78, 0.14), (s * 0.12, 0.766, 0.151), (s * 0.116, 0.753, 0.14)],
            0.0054,
            BRASS,
            corset,
            "metal",
        )
        # External tool pouches with little clasps.
        p.pebble((s * 0.169, 0.677, -0.207), (0.035, 0.083, 0.059), RUSSET, power=0.44)
        p.pebble((s * 0.174, 0.724, -0.212), (0.038, 0.037, 0.062), SADDLE, power=0.38)
        sideax = (Z * (-s), Y, X * s)
        p.hoop((s * 0.21, 0.703, -0.216), (0.024, 0.014), 0.004, GILT, ax=sideax, power=0.34, n=22, m=6)
        p.pebble((s * 0.112, 0.721, -0.3), (0.019, 0.092, 0.012), BOOT, power=0.43)
        p.hoop((s * 0.112, 0.694, -0.315), (0.022, 0.025), 0.005, BRASS, ax=BACK, power=0.32, n=22, m=6)
        p.pin((s * 0.112, 0.665, -0.315), 0.006, GILT, ax=BACK)
        stitched(p, [(s * 0.011, 0.70, -0.299), (s * 0.089, 0.70, -0.299)], "Chest", 6)
        wing(p, (s * 0.056, 0.74, -0.305), -s, 0.7, "Chest", BACK)
    disc(p, (0, 0.744, -0.302), 0.062, "Chest", BACK)
    # Rolled sky chart, ferrules, wrapped retaining bands and exposed spiral ends.
    c = V((0, 0.858, -0.239))
    p.path(
        [c - X * 0.207, c + X * 0.207],
        0.053,
        CREAM,
        ref=Y,
        n=34,
        m=5,
        paint=lambda u, v, q: 0.56 + 0.23 * cos(tau * u),
    )
    for s, _ in SIDES:
        ax = (-s * Z, Y, s * X)
        for dx, w, r, col, mat in [
            (0.184, 0.009, 0.052, BRASS, "metal"),
            (0.204, 0.004, 0.053, BRONZE, "metal"),
            (0.102, 0.006, 0.058, BRASS, "metal"),
            (0.128, 0.006, 0.058, BRASS, "metal"),
        ]:
            p.hoop(c + s * X * dx, (r, r), w, col, mat=mat, ax=ax, n=24, m=6)
        p.pebble(c + s * X * 0.115, (0.018, 0.063, 0.063), BOOT, power=0.34, detail=(20, 12))
        p.hoop(c + s * X * 0.115 - Z * 0.065, (0.02, 0.018), 0.004, GILT, ax=BACK, power=0.45, n=16, m=6)
        p.pebble(c + s * 0.209 * X, (0.048, 0.048, 0.006), HONEY, ax=ax)
        curl = []
        for j in range(39):
            t = j * 3 * tau / 38
            curl.append(c + s * 0.215 * X + (0.045 - 0.001 * j) * (Y * sin(t) + Z * cos(t)))
        p.path(curl, 0.0023, "b0652b", ref=X, n=5, m=44)
    # A small mountain chart printed across the exposed roll.
    for j in range(3):
        pts = [
            c + 0.087 * (i / 5 - 1) * X + (0.012 * sin(i * 1.57 + 0.8 * j) + 0.011 * j - 0.013) * Y - Z * 0.052
            for i in range(11)
        ]
        p.path(pts, 0.0013, PATINA, n=5, m=24)
    # Raised side seams on the flap and two hanging buckles.
    for sign in (-1, 1):
        stitched(
            p,
            [V((sign * 0.14, 0.704, -0.294)), V((sign * 0.143, 0.768, -0.31)), V((sign * 0.14, 0.81, -0.294))],
            "Chest",
            9,
        )
        p.pin((sign * 0.112, 0.758, -0.313), 0.009, GILT, "Chest", ax=BACK)
        p.rose((sign * 0.111, 0.762, -0.317), (0.008, 0.012, 0.004), BRASS, "Chest", ax=BACK)
    return p


def satchel():
    p = Part("Atlas 10 · Satchel and harness", "Hips", "hide")
    # Arcing shoulder strap and double frame.
    path = [
        (-0.131, 0.85, 0.096),
        (-0.119, 0.796, 0.147),
        (-0.071, 0.726, 0.163),
        (0.009, 0.65, 0.161),
        (0.092, 0.6, 0.153),
        (0.151, 0.565, 0.137),
        (0.17, 0.514, 0.133),
    ]
    p.path(path, 0.022, RUSSET, corset, depth=0.355, power=0.44, n=12, m=28)
    for z in [-1, 1]:
        seam = [V(v) + V((0.011 * z, 0.010 * z, 0.009)) for v in path]
        stitched(p, seam, corset, 24)
    ax = (V((0.748, 0.664, 0)), V((-0.664, 0.748, 0)), Z)
    p.hoop((-0.043, 0.696, 0.176), (0.027, 0.022), 0.004, BRASS, corset, power=0.35, ax=ax, n=28, m=6)
    p.path([(-0.064, 0.678, 0.18), (-0.027, 0.713, 0.18)], 0.0027, GILT, corset, "metal")
    center = V(MAIL)
    p.pebble(center, (0.088, 0.088, 0.044), BOOT, power=0.35, detail=(24, 12))
    p.pebble(center + Z * 0.019, (0.086, 0.081, 0.039), SADDLE, power=0.39, detail=(24, 14))
    p.hoop(center + Z * 0.053, (0.078, 0.07), 0.0048, BRONZE, power=0.27, n=30, m=7)
    p.pebble(center + Y * 0.036 + Z * 0.044, (0.089, 0.046, 0.025), RUSSET, power=0.31, detail=(24, 12))
    for s, _ in SIDES:
        line = [
            center + V((s * 0.079, 0.055, 0.068)),
            center + V((s * 0.034, 0.023, 0.071)),
            center + V((0, 0.008, 0.071)),
        ]
        p.path(line, 0.003, GILT, mat="metal", n=6, m=5)
        p.pin(center + V((0.065 * s, -0.052, 0.059)), 0.005, BRASS)
        stitched(
            p,
            [center + V((s * 0.007, -0.062, 0.059)), center + V((s * 0.057, -0.062, 0.059))],
            "Hips",
            5,
            r=0.0013,
        )
    p.pebble(center + V((0, 0.009, 0.073)), (0.023, 0.023, 0.007), CORAL)
    p.rose(center + V((0, 0.009, 0.082)), (0.012, 0.016, 0.004), GILT)
    # Laced belt pouch on the other side of the body.
    p.pebble((-0.15, 0.539, 0.113), (0.048, 0.061, 0.039), BOOT, power=0.41)
    p.pebble((-0.15, 0.564, 0.131), (0.048, 0.03, 0.033), SADDLE, power=0.4)
    p.pin((-0.15, 0.545, 0.164), 0.013, GILT)
    return p


def collar():
    p = Part("Atlas 11 · Scarf and trim", "UpperChest", "tweed")
    p.pebble((0, 0.972, -0.018), (0.118, 0.162, 0.122), CREAM, "Neck", "fur", power=0.78)
    # Diagonal folds alternate their slopes along the neck.
    for i, (h, w, d, height, col) in enumerate(
        [
            (0.893, 0.192, 0.176, 0.059, TEAL),
            (0.946, 0.208, 0.171, 0.049, TEAL),
            (0.985, 0.191, 0.153, 0.04, ICE),
        ]
    ):

        def roll(u, v, h=h, w=w, d=d, height=height, i=i):
            a = tau * u
            r = sin(pi * v) ** 0.52
            cy = h - 0.025 * r * cos(a) + (0.033 if i == 1 else -0.027) * sin(a) * r + 0.008 * cos(3 * a) * r
            return (r * w * sin(a), cy - height * sp(cos(pi * v), 0.72), d * cos(a) * r - 0.006)

        p.surface(52, 16, roll, col, paint=lambda u, v, q: 0.075 + 0.802 * v + 0.098 * cos(tau * u * 5 + v))
    # Bright piping along the overlapping collar folds.
    for j in range(2):

        def fillet(u, v, j=j):
            t = tau * v
            a = 0.0034 * cos(tau * u)
            k = 0.0034 * sin(tau * u)
            return (
                (0.194 + 0.012 * j + a) * sin(t),
                0.886 + j * 0.05 - 0.026 * cos(t) + (0.033 if j else -0.027) * sin(t) + 0.008 * cos(t * 3) + k,
                (0.177 - 0.004 * j + a) * cos(t) - 0.006,
            )

        p.surface(6, 56, fillet, GILT if not j else ICE, loop=True, flip=True)
    for s, _ in SIDES:
        wing(p, (s * 0.066, 0.83, 0.194), s, 1.13, "UpperChest")
        p.path(
            [(s * 0.055, 0.821, 0.19), (s * 0.079, 0.782, 0.188), (s * 0.115, 0.801, 0.158)],
            0.0027,
            BRASS,
            mat="metal",
            n=6,
            m=11,
        )
    for i in range(7):
        t = (i - 3) * 0.235
        pos = V(
            (0.21 * sin(t), 0.94 - 0.025 * cos(t) + 0.033 * sin(t) + 0.008 * cos(t * 3), 0.172 * cos(t) - 0.004)
        )
        p.rose(pos, (0.008, 0.013, 0.003), GILT if i % 2 else ICE)
    p.pebble((0, 0.832, 0.149), (0.079, 0.083, 0.047), TEAL)
    disc(p, (0, 0.834, 0.186), 0.067, "UpperChest")
    p.pebble((0, 0.835, 0.223), (0.014, 0.017, 0.006), GLOW, mat="amber", detail=(12, 7))
    return p


def chain(tag, length, t):
    x = clamp(t) * (length - 1)
    i = min(int(x), length - 2)
    return weights(tag + str(i), tag + str(i + 1), x - i)


def scarf():
    p = Part("Atlas 12 · Ribbons", "Foulard0", "tweed")
    for i in range(2):
        coords = [
            V((x + i * 0.087 * t / 4, y - i * 0.165 * (t / 4) ** 1.6, z - i * 0.019))
            for t, (x, y, z) in enumerate(SCARF)
        ]

        # Closed cross section. The central notch is folded in the end cap.
        def panel(u, v, i=i, coords=coords):
            t = clamp((v * 54 - 1) / 52)
            a = tau * u
            x = sp(sin(a), 0.81)
            end = 0.083 * t**15 * (1 - abs(x))
            if v == 1:
                end = 0.04
            c = curve(coords, t)
            along = (curve(coords, t + 0.001) - curve(coords, t - 0.001)).normalized()
            direction = along.cross(Z).normalized()
            rot = 0.38 * sin(t * 7 + i)
            normal = Z * cos(rot) + direction * sin(rot)
            breadth = direction * cos(rot) - Z * sin(rot)
            size = 0.028 + 0.035 * t + 0.012 * sin(5 * t) ** 2
            if v in (0, 1):
                return c - along * end
            return (
                c
                + (size * x) * breadth
                + 0.009 * (sp(cos(a), 0.41) + 0.46 * cos(3 * x + t * 5)) * normal
                - along * end
            )

        def dye(u, v, q, i=i):
            x = abs(sin(tau * u))
            if x > 0.96 or 0.858 < v < 0.886:
                return pigment(GILT, 0.65)
            if 0.914 < v < 0.943:
                return rgb("ccffe4")
            return pigment(MARINE if i else TEAL, 0.475 + 0.261 * cos(tau * u) + 0.16 * cos(11 * v))

        p.surface(24, 54, panel, TEAL, lambda u, v, q: chain("Foulard", len(SCARF), v), paint=dye)
    return p


def tail():
    p = Part("Atlas 13 · Tail", "Feather0", "fur")
    line = list(map(V, BRUSH))
    widths = [0.062, 0.085, 0.133, 0.175, 0.181, 0.14, 0.079, 0.0002]

    def frame(t):
        tangent = (curve(line, t + 0.001) - curve(line, t - 0.001)).normalized()
        right = tangent.cross(Z).normalized()
        return right, right.cross(tangent)

    def hull(a, v):
        center = curve(line, v)
        radius = curve(widths, v)
        a1, b1 = frame(v)
        cross = a1 * sin(a) + b1 * cos(a) * 0.88
        flutes = 0.028 * cos(12 * a - v * 12) + 0.014 * cos(21 * a - v * 12)
        return center + radius * (1 + flutes) * cross

    def paint(u, v, q):
        col = CREAM if v >= 0.696 else (HONEY if v > 0.654 else ORANGE)
        bright = 0.16 + 0.62 * v + 0.12 * cos(tau * u) + 0.074 * cos(13 * tau * u + v * 7)
        return pigment(col, bright)

    def plume(u, v):
        if v in (0, 1):
            return line[0] if v == 0 else line[-1]
        t = (v * 73 - 1) / 71
        a = tau * u
        t += (0.036 * cos(a * 7) + 0.014 * sin(14 * a)) * (max(0, 1 - abs(t - 0.68) * 5) ** 1.5)
        return hull(a, t)

    p.surface(72, 73, plume, ORANGE, lambda u, v, q: chain("Feather", len(line), v), paint=paint)
    # Swept outer guard locks. Use the same arc-length parameter as the skin beneath.
    for j in range(9):
        a = tau * j / 9
        for layer, t in enumerate([0.496 + 0.079 * sin(3 * a + 0.7), 0.76 + 0.042 * cos(a * 4)]):
            a1, b1 = frame(t)
            normal = (a1 * sin(a) + b1 * cos(a)).normalized()
            start = t - 0.222
            end = t + 0.163 - 0.049 * sin(2 * a)
            path = [
                hull(a - 0.235, start) - normal * 0.052,
                hull(a - 0.145, t - 0.06) - normal * 0.034,
                hull(a + 0.025, t + 0.046) - normal * 0.013,
                hull(a + 0.31, end) + normal * (0.034 + 0.012 * sin(3 * a)),
            ]
            coat = CREAM if layer else (ORANGE if j % 2 else "b53b16 dd4716 fe771a ffb241")
            lock(
                p,
                path,
                0.044 if layer else 0.067,
                coat,
                normal,
                lambda u, v, q, start=start, end=end: chain("Feather", len(line), start + (end - start) * v),
                0.44,
                n=14,
            )
    return p


def letter():
    p = Part("Atlas 14 · Dispatch", "Letter")
    c = V(MAIL)
    # Stows in the satchel. At hand-off the width scales to 0.324 m.
    p.pebble(c, (0.071, 0.043, 0.0035), SADDLE, power=0.21, detail=(28, 12))
    p.pebble(c + Z * 0.001, (0.070, 0.042, 0.0036), CREAM, power=0.16, detail=(28, 14))
    for s, _ in SIDES:
        for sign in (-1, 1):
            p.path(
                [c + V((s * 0.066, sign * 0.039, 0.0045)), c + V((0, -0.006, 0.0048))],
                0.0009,
                BRONZE if sign == 1 else HONEY,
                n=5,
                m=2,
            )
            for j in range(6):
                k = V((s * (0.008 + j * 0.0097), sign * 0.035, 0.005))
                p.path(
                    [c + k + V((-0.0016, -0.002, 0.0)), c + k + V((0.0016, 0.002, 0.0))],
                    0.0013,
                    CORAL if j % 2 else PATINA,
                    n=5,
                    m=1,
                )
    p.pebble(c + V((0, -0.005, 0.006)), (0.016, 0.016, 0.004), CORAL, power=0.75)
    p.hoop(c + V((0, -0.005, 0.01)), (0.013, 0.013), 0.0012, RUSSET, n=16, m=5)
    p.rose(c + V((0, -0.005, 0.011)), (0.009, 0.011, 0.003), GILT)
    return p


def star():
    p = Part("Atlas 15 · Lucero", "Lucero", "metal")
    c = V(STAR)
    for s, _ in SIDES:
        ax = (s * X, Y, s * Z)
        p.rose(c + Z * 0.003 * s, (0.073, 0.116, 0.033), BRASS, ax=ax)
        p.rose(c + Z * 0.025 * s, (0.045, 0.074, 0.022), GLOW, mat="amber", ax=ax, notch=0.42)
        p.pin(c + Z * 0.046 * s, 0.017, ICE, ax=ax)
    for i in range(2):
        t = 0.485 if i == 0 else -0.887
        a = V((cos(t), sin(t), 0))
        b = V((-sin(t) * 0.36, cos(t) * 0.36, 0.933))
        p.hoop(c, (0.126, 0.078), 0.0033, GILT, "Meridian", ax=(a, b, a.cross(b)), n=40, m=6)
        p.pin(c + a * 0.126, 0.012, TEAL, "Meridian", mat="satin")
    for which in (-1, 1):
        wing(p, c + X * 0.071 * which, which, 0.72, "Lucero")
    for dx, dy, r in [(-0.092, 0.088, 0.012), (0.078, -0.098, 0.016), (-0.045, -0.136, 0.008)]:
        p.rose(c + V((dx, dy, 0)), (r, 1.44 * r, 0.006), GLOW, "Meridian", "amber")
    return p
