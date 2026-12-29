"""Optical barrels, gasket, enamelled wing pins and adjustable leather headband."""

from math import cos, pi, sin, tau

from .atelier import FRONT, SIDES, Part, V, X, Y, Z, facing, sp
from .pigments import (
    BOOT,
    BRASS,
    BRONZE,
    GILT,
    ICE,
    NIGHT,
    PATINA,
    RUSSET,
    SADDLE,
    WHITE,
)


def wing(m, center, s, scale, bone, ax=FRONT):
    a, b, d = ax
    for i in range(3):
        base = V(center) + b * (0.012 - i * 0.012) * scale
        tip = base + (s * (0.072 - i * 0.013) * a + (0.036 - i * 0.015) * b) * scale
        m.path(
            [base, base.lerp(tip, 0.34) - b * 0.008 * scale, base.lerp(tip, 0.72) - b * 0.008 * scale, tip],
            [x * scale for x in [0.008, 0.012, 0.008, 0.0005]],
            BRASS,
            bone,
            "metal",
            ref=d,
            n=8,
            m=7,
            depth=0.48,
        )
    m.pin(center, 0.013 * scale, GILT, bone, ax=ax)


def goggles():
    g = Part("Atlas 05 · Goggles and chin strap", "Head", "hide")

    # Cinch around the skull at the roots of the nape.
    def belt(t, h=0, d=0):
        y = 1.324 + 0.098 * max(0.0, cos(t)) + 0.016 * cos(t) + h
        x = 0.319 + d - 0.086 * max(0.0, cos(t)) ** 2 - 0.096 * h
        z = 0.258 if cos(t) > 0 else 0.318
        return V((x * sp(sin(t), 0.94), y, -0.024 + (z + d) * sp(cos(t), 0.899)))

    def strap(u, v):
        return belt(tau * v, 0.039 * sp(sin(tau * u), 0.39), 0.014 * sp(cos(tau * u), 0.39))

    g.surface(
        16,
        104,
        strap,
        SADDLE,
        loop=True,
        flip=True,
        paint=lambda u, v, q: 0.33 + 0.25 * cos(tau * u) + 0.17 * sin(tau * u),
    )
    for sign, _ in SIDES:
        g.surface(
            7,
            104,
            lambda u, v, sign=sign: belt(
                tau * v, 0.034 * sign + 0.005 * sin(tau * u), 0.013 + 0.005 * cos(tau * u)
            ),
            RUSSET,
            mat="hide",
            loop=True,
            flip=True,
        )
        for i in range(58):
            a = tau * i / 58
            if cos(a) < 0.61:
                g.path(
                    [belt(a, 0.023 * sign, 0.0145), belt(a + 0.056, 0.023 * sign, 0.0145)],
                    0.00155,
                    "e0a358",
                    mat="tweed",
                    n=5,
                    m=1,
                )
    # Tail of the strap feeds through a double loop behind the skull.
    ax = (-X, Y, -Z)
    c = V((0, 1.307, -0.359))
    g.pebble(c, (0.065, 0.047, 0.009), BOOT, ax=ax, power=0.46)
    g.hoop(c - Z * 0.008, (0.059, 0.044), 0.007, GILT, ax=ax, n=36, power=0.36)
    g.hoop(c - Z * 0.014, (0.042, 0.029), 0.004, BRONZE, ax=ax, n=28, power=0.33)
    g.rose(c - Z * 0.021, (0.029, 0.034, 0.009), GILT, ax=ax)
    g.pin(c - Z * 0.026, 0.012, ICE, ax=ax)
    for s, _ in SIDES:
        for j in range(3):
            angle = pi + s * (0.293 + j * 0.155)
            center = belt(angle, 0, 0.016)
            right = facing((sin(angle), 0, cos(angle)))
            if j == 0:
                g.pebble(center, (0.014, 0.047, 0.018), RUSSET, ax=right, power=0.49)
            else:
                g.hoop(center, (0.007, 0.007), 0.003, BRASS, ax=right, n=12, m=5)
                g.pin(center, 0.006, BOOT, ax=right)
    # Twin brass rims and off-axis reflections.
    for s, _ in SIDES:
        ax = facing((s * 0.346, 0.592, 0.779))
        a, b, d = ax
        c = V((s * 0.145, 1.482, 0.155))

        def local(x, y, z, a=a, b=b, d=d, c=c):
            return c + a * x + b * y + d * z

        g.pebble(c, (0.144, 0.14, 0.076), BOOT, ax=ax, power=0.63, detail=(36, 16))
        for radius, depth, tube, col, mat in [
            (0.143, 0.012, 0.011, SADDLE, "hide"),
            (0.134, 0.039, 0.014, RUSSET, "hide"),
            (0.125, 0.059, 0.013, BRONZE, "metal"),
            (0.126, 0.069, 0.008, GILT, "metal"),
            (0.116, 0.077, 0.008, BRASS, "metal"),
            (0.109, 0.078, 0.004, PATINA, "metal"),
            (0.102, 0.078, 0.008, NIGHT, "satin"),
            (0.098, 0.085, 0.003, GILT, "metal"),
        ]:
            g.hoop(local(0, 0, depth), (radius, radius), tube, col, mat=mat, ax=ax, n=44, m=8)

        def face(u, v):
            return cos(tau * u) * (1 - abs(2 * v - 1)), sin(tau * u) * (1 - abs(2 * v - 1))

        g.surface(
            56,
            18,
            lambda u, v: local(
                *(k * 0.099 for k in face(u, v)),
                0.082 + 0.026 * (1 - (1 - abs(2 * v - 1)) ** 2) * (1 if v >= 0.5 else -1),
            ),
            WHITE,
            mat="glass",
            uv=lambda u, v: tuple(0.5 + k * 0.499 for k in face(u, v)),
        )
        for i in range(36):
            t = tau * i / 36
            if i % 3 == 0:
                at = local(0.118 * cos(t), 0.118 * sin(t), 0.085)
                g.pin(at, 0.0055, BRONZE, ax=ax)
                g.pin(at + d * 0.003, 0.0037, GILT, ax=ax)
            else:
                g.path(
                    [local(0.132 * cos(t + v), 0.132 * sin(t + v), 0.047) for v in [-0.03, 0.035]],
                    0.0017,
                    "edb86e",
                    mat="tweed",
                    n=5,
                    m=1,
                    ref=d,
                )
        # Temple mounts with a hinge, bronze pin and wing-shaped badges.
        hinge = V((s * 0.289, 1.372, 0.124))
        basis = facing((s * 0.83, 0.128, 0.54))
        g.pebble(hinge, (0.064, 0.044, 0.033), RUSSET, ax=basis, power=0.45)
        for off in (-1, 1):
            g.hoop(hinge + Y * 0.032 * off, (0.029, 0.032), 0.006, BRASS, ax=(X, -Z, Y), n=20)
        g.pebble(hinge + basis[2] * 0.028, (0.037, 0.037, 0.012), BRASS, mat="metal", ax=basis)
        g.pin(hinge + basis[2] * 0.04, 0.019, PATINA, ax=basis)
        g.rose(hinge + basis[2] * 0.052, (0.016, 0.019, 0.006), GILT, ax=basis)
        wing(g, hinge + basis[2] * 0.021 + basis[0] * s * 0.043, s, 1.08, "Head", basis)
    bridge = [
        (-0.055, 1.453, 0.266),
        (-0.029, 1.468, 0.281),
        (0, 1.473, 0.288),
        (0.029, 1.468, 0.281),
        (0.055, 1.453, 0.266),
    ]
    g.path(bridge, 0.014, SADDLE, n=14)
    g.path([V(p) + Z * 0.011 for p in bridge], 0.005, GILT, mat="metal")
    g.pebble((0, 1.474, 0.298), (0.016, 0.013, 0.005), BRASS, mat="metal", power=0.35)
    return g
